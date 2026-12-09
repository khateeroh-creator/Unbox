import Foundation
import Compression

enum ZipError: LocalizedError {
    case notZip, noIso, corrupt
    case unsupported(String)
    case noSpace(needed: UInt64, free: UInt64)

    var errorDescription: String? {
        switch self {
        case .notZip: return "That doesn't look like a valid zip file."
        case .noIso: return "No .iso file was found inside this zip."
        case .corrupt: return "The zip looks damaged or incomplete."
        case .unsupported(let what): return "This zip uses something Unbox can't read yet (\(what)). Re-zip it with normal compression or store-only."
        case .noSpace(let needed, let free):
            let f = ByteCountFormatter()
            f.countStyle = .file
            return "Not enough free space. Unzipping needs about \(f.string(fromByteCount: Int64(needed))) and you have \(f.string(fromByteCount: Int64(free))). You'll need roughly double the ISO size to unzip and extract."
        }
    }
}

struct ZipEntry {
    let name: String
    let method: UInt16
    let compressedSize: UInt64
    let size: UInt64
    let localOffset: UInt64
    let encrypted: Bool
}

extension Data {
    func u64(_ o: Int) -> UInt64 { UInt64(u32(o)) | (UInt64(u32(o + 4)) << 32) }
}

final class ZipReader {
    private let fh: FileHandle
    private let fileSize: UInt64

    init(url: URL) throws {
        fh = try FileHandle(forReadingFrom: url)
        fileSize = try fh.seekToEnd()
    }

    deinit { try? fh.close() }

    // MARK: - Directory

    func entries() throws -> [ZipEntry] {
        let tailLen = min(fileSize, 66_000)
        guard tailLen >= 22 else { throw ZipError.notZip }
        try fh.seek(toOffset: fileSize - tailLen)
        guard let tail = try fh.read(upToCount: Int(tailLen)), tail.count >= 22 else { throw ZipError.notZip }

        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if tail.u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }

        var cdCount = UInt64(tail.u16(eocd + 10))
        var cdSize = UInt64(tail.u32(eocd + 12))
        var cdOffset = UInt64(tail.u32(eocd + 16))

        if cdOffset == 0xFFFF_FFFF || cdSize == 0xFFFF_FFFF || cdCount == 0xFFFF {
            let loc = eocd - 20
            guard loc >= 0, tail.u32(loc) == 0x07064b50 else { throw ZipError.corrupt }
            try fh.seek(toOffset: tail.u64(loc + 8))
            guard let r = try fh.read(upToCount: 56), r.count == 56, r.u32(0) == 0x06064b50 else {
                throw ZipError.corrupt
            }
            cdCount = r.u64(32); cdSize = r.u64(40); cdOffset = r.u64(48)
        }

        guard cdSize < 256 * 1024 * 1024 else { throw ZipError.corrupt }
        try fh.seek(toOffset: cdOffset)
        guard let c = try fh.read(upToCount: Int(cdSize)), c.count == Int(cdSize) else { throw ZipError.corrupt }

        var result = [ZipEntry]()
        var pos = 0
        var n: UInt64 = 0
        while n < cdCount {
            guard pos + 46 <= c.count, c.u32(pos) == 0x02014b50 else { throw ZipError.corrupt }
            let flags = c.u16(pos + 8)
            let method = UInt16(c.u16(pos + 10))
            var comp = UInt64(c.u32(pos + 20))
            var size = UInt64(c.u32(pos + 24))
            let nameLen = c.u16(pos + 28), extraLen = c.u16(pos + 30), commentLen = c.u16(pos + 32)
            var off = UInt64(c.u32(pos + 42))
            guard pos + 46 + nameLen + extraLen + commentLen <= c.count else { throw ZipError.corrupt }

            let nameStart = c.startIndex + pos + 46
            let name = String(decoding: c[nameStart..<(nameStart + nameLen)], as: UTF8.self)

            // Zip64 extra field
            let extraStart = pos + 46 + nameLen
            var ep = extraStart
            while ep + 4 <= extraStart + extraLen {
                let id = c.u16(ep), sz = c.u16(ep + 2)
                if id == 1 {
                    var q = ep + 4
                    if size == 0xFFFF_FFFF, q + 8 <= c.count { size = c.u64(q); q += 8 }
                    if comp == 0xFFFF_FFFF, q + 8 <= c.count { comp = c.u64(q); q += 8 }
                    if off == 0xFFFF_FFFF, q + 8 <= c.count { off = c.u64(q); q += 8 }
                }
                ep += 4 + sz
            }

            result.append(ZipEntry(name: name, method: method, compressedSize: comp, size: size,
                                   localOffset: off, encrypted: flags & 1 != 0))
            pos += 46 + nameLen + extraLen + commentLen
            n += 1
        }
        return result
    }

    /// Picks the biggest .iso inside the zip.
    func findISO() throws -> ZipEntry {
        let isos = try entries().filter { $0.name.lowercased().hasSuffix(".iso") && !$0.name.hasSuffix("/") }
        guard let best = isos.max(by: { $0.size < $1.size }) else { throw ZipError.noIso }
        if best.encrypted { throw ZipError.unsupported("password protection") }
        return best
    }

    // MARK: - Extract everything

    /// Extracts every file in the zip into `dir`. Returns how many files were written.
    func extractAll(to dir: URL, progress: (Double, String) -> Void) throws -> Int {
        let list = try entries().filter { !$0.name.hasSuffix("/") }
        let total = Double(max(list.reduce(UInt64(0)) { $0 + $1.size }, 1))
        var done: UInt64 = 0
        var count = 0
        for e in list {
            if e.encrypted { throw ZipError.unsupported("password protection") }
            let parts = e.name.split(separator: "/").map(String.init)
                .filter { $0 != ".." && $0 != "." && !$0.isEmpty }
            guard let last = parts.last else { continue }
            var folder = dir
            for p in parts.dropLast() { folder.appendPathComponent(p) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let base = done
            try extract(e, to: folder.appendingPathComponent(last)) { f in
                progress((Double(base) + f * Double(e.size)) / total, last)
            }
            done += e.size
            count += 1
        }
        return count
    }

    // MARK: - Extraction

    func extract(_ e: ZipEntry, to dest: URL, progress: (Double) -> Void) throws {
        try fh.seek(toOffset: e.localOffset)
        guard let lh = try fh.read(upToCount: 30), lh.count == 30, lh.u32(0) == 0x04034b50 else {
            throw ZipError.corrupt
        }
        let dataStart = e.localOffset + 30 + UInt64(lh.u16(26)) + UInt64(lh.u16(28))

        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        try fh.seek(toOffset: dataStart)

        var remaining = e.compressedSize
        var written: UInt64 = 0
        let total = Double(max(e.size, 1))

        switch e.method {
        case 0:
            while remaining > 0 {
                try autoreleasepool {
                    let n = Int(min(remaining, 1 << 20))
                    guard let chunk = try fh.read(upToCount: n), !chunk.isEmpty else { throw ZipError.corrupt }
                    try out.write(contentsOf: chunk)
                    remaining -= UInt64(chunk.count)
                    written += UInt64(chunk.count)
                    progress(Double(written) / total)
                }
            }

        case 8:
            let dstSize = 1 << 20
            let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: dstSize)
            let dummy = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
            defer { dst.deallocate(); dummy.deallocate() }

            var stream = compression_stream(dst_ptr: dst, dst_size: 0,
                                            src_ptr: UnsafePointer(dummy), src_size: 0, state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                    != COMPRESSION_STATUS_ERROR else { throw ZipError.corrupt }
            defer { compression_stream_destroy(&stream) }

            var ended = false
            while !ended {
                let n = Int(min(remaining, 1 << 20))
                let chunk: Data = n > 0 ? (try fh.read(upToCount: n) ?? Data()) : Data()
                if n > 0 && chunk.isEmpty { throw ZipError.corrupt }
                remaining -= UInt64(chunk.count)
                let isLast = remaining == 0
                let flags: Int32 = isLast ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0

                try chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws in
                    stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(dummy)
                    stream.src_size = raw.count
                    var status: compression_status
                    repeat {
                        stream.dst_ptr = dst
                        stream.dst_size = dstSize
                        status = compression_stream_process(&stream, flags)
                        if status == COMPRESSION_STATUS_ERROR { throw ZipError.corrupt }
                        let produced = dstSize - stream.dst_size
                        if produced > 0 {
                            try out.write(contentsOf: Data(bytes: dst, count: produced))
                            written += UInt64(produced)
                            progress(min(Double(written) / total, 1))
                        }
                        if status == COMPRESSION_STATUS_END { ended = true }
                    } while status == COMPRESSION_STATUS_OK && (stream.src_size > 0 || stream.dst_size == 0)
                }
                if isLast { ended = true }
            }

        default:
            throw ZipError.unsupported("compression type \(e.method)")
        }

        guard written == e.size else { throw ZipError.corrupt }
    }
}
