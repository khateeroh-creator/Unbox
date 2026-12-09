import Foundation

struct XEntry {
    let path: String
    let sector: UInt32
    let size: UInt32
    let isDir: Bool
}

enum XisoError: LocalizedError {
    case notXiso, corrupt
    var errorDescription: String? {
        switch self {
        case .notXiso: return "Not a valid Xbox ISO (XDVDFS) image."
        case .corrupt: return "The ISO's directory structure looks damaged."
        }
    }
}

extension Data {
    func u16(_ o: Int) -> Int {
        Int(self[startIndex + o]) | Int(self[startIndex + o + 1]) << 8
    }
    func u32(_ o: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(self[startIndex + o + i]) << (8 * UInt32(i)) }
        return v
    }
}

final class XisoReader {
    private let fh: FileHandle
    private(set) var base: UInt64 = 0
    private var rootSector: UInt32 = 0
    private var rootSize: UInt32 = 0
    private static let sectorSize: UInt64 = 2048
    // Raw XISO, XGD1, XGD2, XGD3 game-partition offsets
    private static let offsets: [UInt64] = [0, 0x18300000, 0xFD90000, 0x2090000, 0x2080000]

    init(url: URL) throws {
        fh = try FileHandle(forReadingFrom: url)
        let magic = Array("MICROSOFT*XBOX*MEDIA".utf8)
        for off in Self.offsets {
            guard let d = try? read(at: off + 0x10000, count: 28), d.count == 28 else { continue }
            if Array(d.prefix(20)) == magic {
                base = off
                rootSector = d.u32(20)
                rootSize = d.u32(24)
                return
            }
        }
        throw XisoError.notXiso
    }

    deinit { try? fh.close() }

    private func read(at offset: UInt64, count: Int) throws -> Data? {
        try fh.seek(toOffset: offset)
        return try fh.read(upToCount: count)
    }

    var layoutName: String {
        switch base {
        case 0: return "Raw XISO (data only)"
        case 0x18300000: return "XGD1 (original Xbox) full dump"
        case 0xFD90000: return "XGD2 (Xbox 360) full dump"
        case 0x2090000, 0x2080000: return "XGD3 (Xbox 360) full dump"
        default: return "Game partition at 0x" + String(base, radix: 16, uppercase: true)
        }
    }

    /// Reads up to `count` bytes from the start of a file inside the ISO.
    func readBytes(_ e: XEntry, count: Int) -> Data? {
        let n = Int(min(UInt64(count), UInt64(e.size)))
        guard n > 0 else { return nil }
        do {
            try fh.seek(toOffset: base + UInt64(e.sector) * Self.sectorSize)
            return try fh.read(upToCount: n)
        } catch {
            return nil
        }
    }

    func listAll() throws -> [XEntry] {
        var out = [XEntry]()
        try walk(sector: rootSector, size: rootSize, prefix: "", into: &out, depth: 0)
        return out
    }

    private func clean(_ name: String) -> String? {
        if name.isEmpty || name == "." || name == ".." { return nil }
        return name.replacingOccurrences(of: "/", with: "_")
                   .replacingOccurrences(of: "\\", with: "_")
                   .replacingOccurrences(of: "\0", with: "")
    }

    private func walk(sector: UInt32, size: UInt32, prefix: String,
                      into out: inout [XEntry], depth: Int) throws {
        guard size > 0, depth < 32 else { return }
        guard let table = try read(at: base + UInt64(sector) * Self.sectorSize, count: Int(size)),
              table.count == Int(size) else { throw XisoError.corrupt }

        var visited = Set<Int>()
        var stack = [0]
        var found = [(name: String, sector: UInt32, size: UInt32, isDir: Bool)]()

        while let off = stack.popLast() {
            guard off + 14 <= table.count, !visited.contains(off) else { continue }
            visited.insert(off)
            let l = table.u16(off), r = table.u16(off + 2)
            if l == 0xFFFF { continue }              // empty / padding
            let s = table.u32(off + 4), sz = table.u32(off + 8)
            let attr = table[table.startIndex + off + 12]
            let nlen = Int(table[table.startIndex + off + 13])
            guard off + 14 + nlen <= table.count else { throw XisoError.corrupt }
            let nameBytes = table[(table.startIndex + off + 14)..<(table.startIndex + off + 14 + nlen)]
            let name = String(decoding: nameBytes, as: UTF8.self)
            if let n = clean(name) {
                found.append((n, s, sz, attr & 0x10 != 0))
            }
            if l != 0 { stack.append(l * 4) }
            if r != 0 { stack.append(r * 4) }
        }

        for f in found.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
            let path = prefix.isEmpty ? f.name : prefix + "/" + f.name
            out.append(XEntry(path: path, sector: f.sector, size: f.size, isDir: f.isDir))
            if f.isDir {
                try walk(sector: f.sector, size: f.size, prefix: path, into: &out, depth: depth + 1)
            }
        }
    }

    /// Streams a file's bytes in 1 MB chunks (used by the ZAR converter).
    func forEachChunk(_ e: XEntry, body: (Data) throws -> Void) throws {
        try fh.seek(toOffset: base + UInt64(e.sector) * Self.sectorSize)
        var remaining = UInt64(e.size)
        while remaining > 0 {
            try autoreleasepool {
                let n = Int(min(remaining, 1 << 20))
                guard let chunk = try fh.read(upToCount: n), !chunk.isEmpty else { throw XisoError.corrupt }
                remaining -= UInt64(chunk.count)
                try body(chunk)
            }
        }
    }

    func copyFile(_ e: XEntry, to dest: URL, progress: (UInt64) -> Void) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        try fh.seek(toOffset: base + UInt64(e.sector) * Self.sectorSize)
        var remaining = UInt64(e.size)
        while remaining > 0 {
            try autoreleasepool {
                let n = Int(min(remaining, 1 << 20))
                guard let chunk = try fh.read(upToCount: n), !chunk.isEmpty else {
                    throw XisoError.corrupt
                }
                try out.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
                progress(UInt64(chunk.count))
            }
        }
    }
}
