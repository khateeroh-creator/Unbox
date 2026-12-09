import SwiftUI
import CryptoKit
import UniformTypeIdentifiers
#if canImport(libzstd)
import libzstd
#endif

enum ZarReadError: LocalizedError {
    case notZar, corrupt, needsZstd
    var errorDescription: String? {
        switch self {
        case .notZar: return "That isn't a valid .zar archive."
        case .corrupt: return "The .zar archive looks damaged."
        case .needsZstd: return "This archive is compressed, and this build of Unbox doesn't include zstd."
        }
    }
}

struct ZarEntry {
    let path: String
    let offset: UInt64
    let size: UInt64
}

final class ZarReader {
    private let fh: FileHandle
    let fileSize: UInt64
    private var dataSize: UInt64 = 0
    private var records = Data()
    private var names = Data()
    private var tree = Data()
    private var cacheIndex = -1
    private var cache = Data()
    private var footerHash = Data()

    init(url: URL) throws {
        fh = try FileHandle(forReadingFrom: url)
        fileSize = try fh.seekToEnd()
        guard fileSize >= 144 else { throw ZarReadError.notZar }
        try fh.seek(toOffset: fileSize - 144)
        guard let f = try fh.read(upToCount: 144), f.count == 144 else { throw ZarReadError.notZar }
        guard f.b32(140) == 0x169F_52D6, f.b32(136) == 0x61BF_3A01, f.b64(128) == fileSize else {
            throw ZarReadError.notZar
        }
        footerHash = f.subdata(in: 96..<128)
        let limit = fileSize - 144
        func section(_ i: Int) -> (UInt64, UInt64) { (f.b64(i * 16), f.b64(i * 16 + 8)) }
        let (dataOff, dsz) = section(0)
        guard dataOff == 0, dsz <= limit else { throw ZarReadError.corrupt }
        dataSize = dsz
        records = try ZarReader.read(fh, section(1), limit)
        names = try ZarReader.read(fh, section(2), limit)
        tree = try ZarReader.read(fh, section(3), limit)
        guard records.count % 40 == 0, tree.count >= 16, tree.count % 16 == 0 else { throw ZarReadError.corrupt }
    }

    deinit { try? fh.close() }

    private static func read(_ fh: FileHandle, _ s: (UInt64, UInt64), _ limit: UInt64) throws -> Data {
        guard s.0 + s.1 <= limit, s.1 < 512 * 1024 * 1024 else { throw ZarReadError.corrupt }
        if s.1 == 0 { return Data() }
        try fh.seek(toOffset: s.0)
        guard let d = try fh.read(upToCount: Int(s.1)), d.count == Int(s.1) else { throw ZarReadError.corrupt }
        return d
    }

    var compressedSize: UInt64 { dataSize }

    private func name(at o: Int) throws -> String {
        guard o >= 0, o < names.count else { throw ZarReadError.corrupt }
        let first = Int(names[o])
        var len = first
        var header = 1
        if first & 0x80 != 0 {
            guard o + 1 < names.count else { throw ZarReadError.corrupt }
            len = (first & 0x7F) | (Int(names[o + 1]) << 7)
            header = 2
        }
        guard len > 0, o + header + len <= names.count else { throw ZarReadError.corrupt }
        let bytes = names.subdata(in: (o + header)..<(o + header + len))
        return String(data: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    func listFiles() throws -> [ZarEntry] {
        let count = tree.count / 16
        var out = [ZarEntry]()
        var seen = [Bool](repeating: false, count: count)
        seen[0] = true
        var stack: [(Int, String)] = [(0, "")]
        while let (i, path) = stack.popLast() {
            let a = tree.b32(i * 16 + 4), b = tree.b32(i * 16 + 8)
            let start = Int(a), n = Int(b)
            guard start + n <= count else { throw ZarReadError.corrupt }
            for c in start..<(start + n) {
                guard !seen[c] else { throw ZarReadError.corrupt }
                seen[c] = true
                let tag = tree.b32(c * 16)
                let nm = try name(at: Int(tag & 0x7FFF_FFFF))
                let full = path.isEmpty ? nm : path + "/" + nm
                if tag & 0x8000_0000 != 0 {
                    let lo = UInt64(tree.b32(c * 16 + 4)), sizeLo = UInt64(tree.b32(c * 16 + 8))
                    let high = tree.b32(c * 16 + 12)
                    let offset = lo | (UInt64(high & 0xFFFF) << 32)
                    let size = sizeLo | (UInt64(high >> 16) << 32)
                    out.append(ZarEntry(path: full, offset: offset, size: size))
                } else {
                    stack.append((c, full))
                }
            }
        }
        return out.sorted { $0.path.lowercased() < $1.path.lowercased() }
    }

    private func block(_ bi: Int) throws -> Data {
        if bi == cacheIndex { return cache }
        let rec = bi / 16, sub = bi % 16
        let ro = rec * 40
        guard ro + 40 <= records.count else { throw ZarReadError.corrupt }
        var off = records.b64(ro)
        for s in 0..<sub { off += UInt64(records.b16(ro + 8 + s * 2)) + 1 }
        let cs = records.b16(ro + 8 + sub * 2) + 1
        guard off + UInt64(cs) <= dataSize else { throw ZarReadError.corrupt }
        try fh.seek(toOffset: off)
        guard let comp = try fh.read(upToCount: cs), comp.count == cs else { throw ZarReadError.corrupt }

        var out: Data
        if cs == 65536 {
            out = comp
        } else {
            #if canImport(libzstd)
            var dst = [UInt8](repeating: 0, count: 65536)
            let n: Int = comp.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                dst.withUnsafeMutableBytes { (d: UnsafeMutableRawBufferPointer) -> Int in
                    ZSTD_decompress(d.baseAddress, d.count, src.baseAddress, src.count)
                }
            }
            if ZSTD_isError(n) != 0 || n != 65536 { throw ZarReadError.corrupt }
            out = Data(dst)
            #else
            throw ZarReadError.needsZstd
            #endif
        }
        cacheIndex = bi
        cache = out
        return out
    }

    func extract(_ e: ZarEntry, to dest: URL, progress: (UInt64) -> Void) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        var pos = e.offset
        var left = e.size
        while left > 0 {
            let bi = Int(pos / 65536), bo = Int(pos % 65536)
            let blk = try block(bi)
            let step = Int(min(left, UInt64(65536 - bo)))
            guard bo + step <= blk.count else { throw ZarReadError.corrupt }
            try out.write(contentsOf: blk.subdata(in: bo..<(bo + step)))
            pos += UInt64(step)
            left -= UInt64(step)
            progress(UInt64(step))
        }
    }

    /// Recomputes the SHA-256 of the file (with the hash field zeroed) and compares it to the footer.
    func verify(progress: (Double) -> Void) throws -> Bool {
        let f = fileSize - 144
        var hasher = SHA256()
        try fh.seek(toOffset: 0)
        var remaining = f + 96
        var done: UInt64 = 0
        while remaining > 0 {
            let n = Int(min(remaining, 4 << 20))
            guard let chunk = try fh.read(upToCount: n), !chunk.isEmpty else { throw ZarReadError.corrupt }
            hasher.update(data: chunk)
            remaining -= UInt64(chunk.count)
            done += UInt64(chunk.count)
            progress(Double(done) / Double(max(fileSize, 1)))
        }
        hasher.update(data: Data(count: 32))
        try fh.seek(toOffset: f + 128)
        guard let tail = try fh.read(upToCount: 16), tail.count == 16 else { throw ZarReadError.corrupt }
        hasher.update(data: tail)
        return Data(hasher.finalize()) == footerHash
    }
}

struct ZarToolView: View {
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var url: URL?
    @State private var rows: [InfoRow] = []
    @State private var outPath = ""

    var body: some View {
        ToolPage(title: "ZAR Extractor", subtitle: "Unpack or verify a .zar archive", icon: "archivebox") {
            ActionButton(title: "Choose .zar file", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if !rows.isEmpty { InfoList(rows: rows) }
            if url != nil && !rows.isEmpty {
                ActionButton(title: "Extract all files", icon: "square.and.arrow.down", disabled: task.busy) { extractAll() }
                ActionButton(title: "Verify integrity", icon: "checkmark.seal", filled: false, disabled: task.busy) { verify() }
                if !outPath.isEmpty && task.result != nil {
                    ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(outPath) }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            url = u
            rows = []; outPath = ""
            task.run { _ in
                let access = u.startAccessingSecurityScopedResource()
                defer { if access { u.stopAccessingSecurityScopedResource() } }
                let r = try ZarReader(url: u)
                let list = try r.listFiles()
                let total = list.reduce(UInt64(0)) { $0 + $1.size }
                var info = [InfoRow]()
                info.append(InfoRow(key: "Archive", value: u.lastPathComponent))
                info.append(InfoRow(key: "Archive size", value: formatBytes(r.fileSize)))
                info.append(InfoRow(key: "Files", value: "\(list.count) files"))
                info.append(InfoRow(key: "Game data", value: formatBytes(total)))
                if total > 0 {
                    let pct = Int((Double(r.fileSize) / Double(total)) * 100)
                    info.append(InfoRow(key: "Size vs. original", value: "\(pct)%"))
                }
                DispatchQueue.main.async { rows = info }
                return "Read \(u.lastPathComponent)"
            }
        }
    }

    private func extractAll() {
        guard let u = url else { return }
        let folder = AppInfo.documents.appendingPathComponent(safeName(u.deletingPathExtension().lastPathComponent))
        task.run { t in
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let r = try ZarReader(url: u)
            let list = try r.listFiles()
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let total = Double(max(list.reduce(UInt64(0)) { $0 + $1.size }, 1))
            var done: UInt64 = 0
            for e in list {
                let parts = e.path.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." }
                guard !parts.isEmpty else { continue }
                var target = folder
                for p in parts { target.appendPathComponent(p) }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                t.report(Double(done) / total, parts.last)
                try r.extract(e, to: target) { n in done += n }
            }
            DispatchQueue.main.async { outPath = folder.path }
            return "Extracted \(list.count) files to \(folder.lastPathComponent)"
        }
    }

    private func verify() {
        guard let u = url else { return }
        task.run { t in
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let r = try ZarReader(url: u)
            t.report(0, "Checking SHA-256…")
            let ok = try r.verify { p in t.report(p, "Checking SHA-256…") }
            if !ok { throw ZarReadError.corrupt }
            return "Archive is intact. The hash matches."
        }
    }
}
