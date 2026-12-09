import SwiftUI
import UniformTypeIdentifiers

enum STFSError: LocalizedError {
    case notSTFS, corrupt
    var errorDescription: String? {
        switch self {
        case .notSTFS: return "That isn't an STFS package (CON, LIVE or PIRS)."
        case .corrupt: return "The package looks damaged."
        }
    }
}

struct STFSEntry {
    let path: String
    let size: UInt64
    let start: Int
    let blocks: Int
    let consecutive: Bool
    let isDir: Bool
}

final class STFSReader {
    private let fh: FileHandle
    let fileSize: UInt64
    let magic: String
    private(set) var contentType: UInt32 = 0
    private(set) var titleID: UInt32 = 0
    private(set) var displayName = ""
    private var firstBlock: UInt64 = 0
    private var sep = 1
    private var ftBlocks = 1
    private var ftStart = 0

    init(url: URL) throws {
        fh = try FileHandle(forReadingFrom: url)
        fileSize = try fh.seekToEnd()
        try fh.seek(toOffset: 0)
        guard let head = try fh.read(upToCount: 0x2000), head.count >= 0x400 else { throw STFSError.notSTFS }
        let m = String(decoding: head.prefix(4), as: UTF8.self)
        guard ["CON ", "LIVE", "PIRS"].contains(m) else { throw STFSError.notSTFS }
        magic = m

        let headerSize = Int(head.b32(0x340))
        contentType = head.b32(0x344)
        titleID = head.b32(0x360)
        firstBlock = UInt64((headerSize + 0xFFF) & ~0xFFF)

        let vd = [UInt8](head[0x379..<0x39D])
        sep = (vd[2] & 1) == 1 ? 1 : 2
        ftBlocks = max(Int(vd[3]) | (Int(vd[4]) << 8), 1)
        ftStart = Int(vd[5]) | (Int(vd[6]) << 8) | (Int(vd[7]) << 16)

        if head.count >= 0x491,
           let s = String(data: head.subdata(in: 0x411..<0x491), encoding: .utf16BigEndian) {
            displayName = s.replacingOccurrences(of: "\0", with: "").trimmingCharacters(in: .whitespaces)
        }
    }

    deinit { try? fh.close() }

    var typeName: String {
        switch contentType {
        case 0x1: return "Saved game"
        case 0x2: return "Marketplace content (DLC)"
        case 0x3: return "Publisher"
        case 0x1000: return "Xbox 360 title"
        case 0x4000: return "Installed game"
        case 0x5000: return "Original Xbox game"
        case 0x7000: return "Game on Demand"
        case 0x9000: return "Avatar item"
        case 0x10000: return "Profile"
        case 0x20000: return "Gamer picture"
        case 0x30000: return "Theme"
        case 0x40000: return "Cache file"
        case 0x80000: return "Game demo"
        case 0x90000: return "Video"
        case 0xB0000: return "Installer (title update)"
        case 0xD0000: return "Arcade title"
        default: return "Type 0x" + String(contentType, radix: 16, uppercase: true)
        }
    }

    // MARK: - Block math

    private func physical(_ n: Int) -> Int {
        var adj = (n / 0xAA + 1) * sep
        if n >= 0xAA { adj += (n / 0x70E4 + 1) * sep }
        if n >= 0x70E4 { adj += (n / 0x4AF768 + 1) * sep }
        return n + adj
    }

    private func readBlock(_ n: Int) throws -> Data {
        try fh.seek(toOffset: firstBlock + UInt64(physical(n)) * 0x1000)
        guard var d = try fh.read(upToCount: 0x1000), !d.isEmpty else { throw STFSError.corrupt }
        if d.count < 0x1000 { d.append(Data(count: 0x1000 - d.count)) }
        return d
    }

    private func nextBlock(_ n: Int) throws -> Int {
        let table = physical((n / 0xAA) * 0xAA) - sep
        let off = firstBlock + UInt64(table) * 0x1000 + UInt64(n % 0xAA) * 0x18
        try fh.seek(toOffset: off)
        guard let e = try fh.read(upToCount: 0x18), e.count == 0x18 else { throw STFSError.corrupt }
        return (Int(e[0x15]) << 16) | (Int(e[0x16]) << 8) | Int(e[0x17])
    }

    // MARK: - Files

    func listFiles() throws -> [STFSEntry] {
        struct Raw {
            var name: String
            var isDir: Bool
            var consecutive: Bool
            var blocks: Int
            var start: Int
            var parent: Int
            var size: UInt64
        }
        var raw = [Raw]()
        outer: for b in 0..<ftBlocks {
            let blk = try readBlock(ftStart + b)
            for i in 0..<64 {
                let o = i * 0x40
                let flags = blk[o + 0x28]
                let nameLen = Int(flags & 0x3F)
                if nameLen == 0 { break outer }
                let name = String(decoding: blk[o..<(o + nameLen)], as: UTF8.self)
                let blocks = Int(blk[o + 0x29]) | (Int(blk[o + 0x2A]) << 8) | (Int(blk[o + 0x2B]) << 16)
                let start = Int(blk[o + 0x2F]) | (Int(blk[o + 0x30]) << 8) | (Int(blk[o + 0x31]) << 16)
                let parent = (Int(blk[o + 0x32]) << 8) | Int(blk[o + 0x33])
                let size = (UInt64(blk[o + 0x34]) << 24) | (UInt64(blk[o + 0x35]) << 16)
                         | (UInt64(blk[o + 0x36]) << 8) | UInt64(blk[o + 0x37])
                raw.append(Raw(name: name, isDir: flags & 0x80 != 0, consecutive: flags & 0x40 != 0,
                               blocks: blocks, start: start, parent: parent, size: size))
            }
        }

        func path(_ i: Int, _ depth: Int) -> String {
            let e = raw[i]
            guard e.parent != 0xFFFF, e.parent < raw.count, depth < 64 else { return e.name }
            return path(e.parent, depth + 1) + "/" + e.name
        }

        var out = [STFSEntry]()
        for (i, e) in raw.enumerated() {
            out.append(STFSEntry(path: path(i, 0), size: e.size, start: e.start, blocks: e.blocks,
                                 consecutive: e.consecutive, isDir: e.isDir))
        }
        return out
    }

    func extract(_ e: STFSEntry, to dest: URL, progress: (UInt64) -> Void) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        var remaining = e.size
        var block = e.start
        var i = 0
        while i < e.blocks && remaining > 0 {
            let data = try readBlock(block)
            let n = Int(min(remaining, 0x1000))
            try out.write(contentsOf: data.prefix(n))
            remaining -= UInt64(n)
            progress(UInt64(n))
            if e.consecutive {
                block += 1
            } else if i < e.blocks - 1 {
                block = try nextBlock(block)
            }
            i += 1
        }
    }
}

struct STFSToolView: View {
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var url: URL?
    @State private var rows: [InfoRow] = []
    @State private var files: [String] = []
    @State private var outPath = ""

    var body: some View {
        ToolPage(title: "STFS Browser", subtitle: "Open Xbox 360 packages: title updates, DLC, saves", icon: "shippingbox") {
            ActionButton(title: "Choose package", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if !rows.isEmpty { InfoList(rows: rows) }
            if !files.isEmpty {
                ActionButton(title: "Extract all files", icon: "square.and.arrow.down", disabled: task.busy) { extractAll() }
                if !outPath.isEmpty && task.result != nil {
                    ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(outPath) }
                }
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FILES").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.gray)
                        ForEach(0..<min(files.count, 200), id: \.self) { i in
                            Text(files[i])
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.white)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        if files.count > 200 {
                            Text("…and \(files.count - 200) more").font(.caption).foregroundColor(.gray)
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            url = u
            rows = []; files = []; outPath = ""
            task.run { _ in
                let access = u.startAccessingSecurityScopedResource()
                defer { if access { u.stopAccessingSecurityScopedResource() } }
                let r = try STFSReader(url: u)
                let list = try r.listFiles()
                let real = list.filter { !$0.isDir }
                let total = real.reduce(UInt64(0)) { $0 + $1.size }
                var info = [InfoRow]()
                info.append(InfoRow(key: "Package", value: r.magic.trimmingCharacters(in: .whitespaces)))
                if !r.displayName.isEmpty { info.append(InfoRow(key: "Name", value: r.displayName)) }
                info.append(InfoRow(key: "Type", value: r.typeName))
                info.append(InfoRow(key: "Title ID", value: String(format: "%08X", r.titleID)))
                info.append(InfoRow(key: "Contents", value: "\(real.count) files, \(formatBytes(total))"))
                let names = real.map { "\($0.path)  (\(formatBytes($0.size)))" }
                DispatchQueue.main.async { rows = info; files = names }
                return "Opened \(u.lastPathComponent)"
            }
        }
    }

    private func extractAll() {
        guard let u = url else { return }
        let folder = AppInfo.documents.appendingPathComponent(safeName(u.deletingPathExtension().lastPathComponent) + "_stfs")
        task.run { t in
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let r = try STFSReader(url: u)
            let list = try r.listFiles()
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let total = Double(max(list.filter { !$0.isDir }.reduce(UInt64(0)) { $0 + $1.size }, 1))
            var done: UInt64 = 0
            var count = 0
            for e in list {
                let parts = e.path.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." }
                guard !parts.isEmpty else { continue }
                var target = folder
                for p in parts { target.appendPathComponent(p) }
                if e.isDir {
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                    continue
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                t.report(Double(done) / total, parts.last)
                try r.extract(e, to: target) { n in done += n }
                count += 1
            }
            DispatchQueue.main.async { outPath = folder.path }
            return "Extracted \(count) files to \(folder.lastPathComponent)"
        }
    }
}
