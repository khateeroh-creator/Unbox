import Foundation
import CryptoKit
#if canImport(libzstd)
import libzstd
#endif

enum ZarError: LocalizedError {
    case tooLarge
    var errorDescription: String? { "This is too large for the ZAR format." }
}

final class ZNode {
    let name: String
    let isDir: Bool
    var children: [ZNode] = []
    var offset: UInt64 = 0
    var size: UInt64 = 0
    var start: UInt32 = 0
    init(name: String, isDir: Bool) { self.name = name; self.isDir = isDir }
}

private func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
private func be32(_ v: UInt32) -> [UInt8] {
    [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
}
private func be64(_ v: UInt64) -> [UInt8] { be32(UInt32(v >> 32)) + be32(UInt32(v & 0xFFFF_FFFF)) }

/// Writes a ZArchive (.zar) file: 64 KiB blocks, each a standalone zstd frame
/// (or stored raw when compression doesn't help), followed by the offset
/// records, name table, file tree and a 144-byte footer with a SHA-256 hash.
final class ZarWriter {
    static let blockSize = 64 * 1024

    static var compressionAvailable: Bool {
        #if canImport(libzstd)
        return true
        #else
        return false
        #endif
    }

    static var level: Int32 = 6

    private let out: FileHandle
    private var hasher = SHA256()
    private var block = [UInt8](repeating: 0, count: ZarWriter.blockSize)
    private var scratch = [UInt8](repeating: 0, count: 70_000)
    private var fill = 0
    private var compressedTotal: UInt64 = 0
    private var blockSizes = [UInt16]()
    private var recordBases = [UInt64]()
    private(set) var streamPos: UInt64 = 0

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        out = try FileHandle(forWritingTo: url)
    }

    deinit { try? out.close() }

    // MARK: - Data

    /// Appends bytes to the continuous data stream (all files are concatenated).
    func append(_ data: Data) throws {
        var idx = 0
        let total = data.count
        while idx < total {
            let n = min(Self.blockSize - fill, total - idx)
            let at = fill
            let from = idx
            data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                block.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                    dst.baseAddress!.advanced(by: at)
                        .copyMemory(from: src.baseAddress!.advanced(by: from), byteCount: n)
                }
            }
            fill += n
            idx += n
            streamPos += UInt64(n)
            if fill == Self.blockSize { try flushBlock() }
        }
    }

    private func emit(_ data: Data) throws {
        try out.write(contentsOf: data)
        hasher.update(data: data)
    }

    private func compressCurrentBlock() -> Int? {
        #if canImport(libzstd)
        let lvl = Self.level
        let n: Int = block.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            scratch.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                ZSTD_compress(dst.baseAddress, dst.count, src.baseAddress, Self.blockSize, lvl)
            }
        }
        if ZSTD_isError(n) != 0 || n >= Self.blockSize { return nil }
        return n
        #else
        return nil
        #endif
    }

    private func flushBlock() throws {
        try autoreleasepool {
            if blockSizes.count % 16 == 0 { recordBases.append(compressedTotal) }
            if let n = compressCurrentBlock() {
                try emit(Data(scratch[0..<n]))
                compressedTotal += UInt64(n)
                blockSizes.append(UInt16(n - 1))
            } else {
                try emit(Data(block))
                compressedTotal += UInt64(Self.blockSize)
                blockSizes.append(0xFFFF)          // stored raw
            }
            fill = 0
        }
    }

    // MARK: - Names

    static func cp1252(_ s: String) -> Data {
        if let d = s.data(using: .windowsCP1252, allowLossyConversion: true), !d.isEmpty {
            return Data(d.prefix(0x7FFF))
        }
        return Data(s.utf8.prefix(0x7FFF))
    }

    private static func sortKey(_ s: String) -> [UInt8] {
        cp1252(s).map { ($0 >= 65 && $0 <= 90) ? $0 + 32 : $0 }
    }

    // MARK: - Finish

    /// Writes the tables and footer. Returns the final archive size in bytes.
    @discardableResult
    func finish(root: ZNode) throws -> UInt64 {
        if fill > 0 {
            for i in fill..<Self.blockSize { block[i] = 0 }     // pad last block
            try flushBlock()
        }
        let dataEnd = compressedTotal

        // Offset records: 16 blocks per record
        var rec = Data()
        let records = (blockSizes.count + 15) / 16
        for r in 0..<records {
            rec.append(contentsOf: be64(recordBases[r]))
            for i in 0..<16 {
                let idx = r * 16 + i
                rec.append(contentsOf: be16(idx < blockSizes.count ? blockSizes[idx] : 0))
            }
        }
        try emit(rec)
        let namesStart = dataEnd + UInt64(rec.count)

        // Name table (deduplicated, 1 or 2 byte length header)
        var nameData = Data()
        var nameOffsets = [Data: UInt32]()
        func nameOffset(_ s: String) -> UInt32 {
            let bytes = Self.cp1252(s)
            if let o = nameOffsets[bytes] { return o }
            let o = UInt32(nameData.count)
            if bytes.count < 0x80 {
                nameData.append(UInt8(bytes.count))
            } else {
                nameData.append(UInt8(0x80 | (bytes.count & 0x7F)))
                nameData.append(UInt8(bytes.count >> 7))
            }
            nameData.append(bytes)
            nameOffsets[bytes] = o
            return o
        }

        // File tree, breadth-first so each directory's children sit side by side
        var nodes = [root]
        var i = 0
        while i < nodes.count {
            let n = nodes[i]
            if n.isDir {
                n.children.sort { Self.sortKey($0.name).lexicographicallyPrecedes(Self.sortKey($1.name)) }
                n.start = UInt32(nodes.count)
                nodes.append(contentsOf: n.children)
            }
            i += 1
        }

        var tree = Data()
        for n in nodes {
            if n === root {
                tree.append(contentsOf: be32(0x7FFF_FFFF))
                tree.append(contentsOf: be32(n.start))
                tree.append(contentsOf: be32(UInt32(n.children.count)))
                tree.append(contentsOf: be32(0))
            } else if n.isDir {
                tree.append(contentsOf: be32(nameOffset(n.name)))
                tree.append(contentsOf: be32(n.start))
                tree.append(contentsOf: be32(UInt32(n.children.count)))
                tree.append(contentsOf: be32(0))
            } else {
                guard n.offset < (1 << 48), n.size < (1 << 48) else { throw ZarError.tooLarge }
                tree.append(contentsOf: be32(nameOffset(n.name) | 0x8000_0000))
                tree.append(contentsOf: be32(UInt32(truncatingIfNeeded: n.offset)))
                tree.append(contentsOf: be32(UInt32(truncatingIfNeeded: n.size)))
                let high = UInt32(truncatingIfNeeded: (n.offset >> 32) & 0xFFFF)
                         | (UInt32(truncatingIfNeeded: (n.size >> 32) & 0xFFFF) << 16)
                tree.append(contentsOf: be32(high))
            }
        }

        try emit(nameData)
        try emit(tree)

        let treeStart = namesStart + UInt64(nameData.count)
        let footerStart = treeStart + UInt64(tree.count)

        func footer(hash: [UInt8]) -> Data {
            var f = Data()
            let sections: [(UInt64, UInt64)] = [
                (0, dataEnd),
                (dataEnd, UInt64(rec.count)),
                (namesStart, UInt64(nameData.count)),
                (treeStart, UInt64(tree.count)),
                (footerStart, 0),
                (footerStart, 0),
            ]
            for (o, s) in sections { f.append(contentsOf: be64(o)); f.append(contentsOf: be64(s)) }
            f.append(contentsOf: hash)
            f.append(contentsOf: be64(footerStart + 144))
            f.append(contentsOf: be32(0x61BF_3A01))
            f.append(contentsOf: be32(0x169F_52D6))
            return f
        }

        hasher.update(data: footer(hash: [UInt8](repeating: 0, count: 32)))
        let digest = Array(hasher.finalize())
        try out.write(contentsOf: footer(hash: digest))
        return footerStart + 144
    }

    // MARK: - Tree from an ISO listing

    static func buildTree(_ entries: [XEntry]) -> (root: ZNode, files: [(ZNode, XEntry)]) {
        let root = ZNode(name: "", isDir: true)
        var byPath: [String: ZNode] = ["": root]
        var files = [(ZNode, XEntry)]()
        for e in entries {
            let ns = e.path as NSString
            let parentPath = ns.deletingLastPathComponent
            let parent = byPath[parentPath] ?? root
            let node = ZNode(name: ns.lastPathComponent, isDir: e.isDir)
            parent.children.append(node)
            if e.isDir { byPath[e.path] = node } else { files.append((node, e)) }
        }
        return (root, files)
    }
}

/// Streams every file of an ISO into a new .zar. Returns the archive size.
func convertISOToZar(reader: XisoReader, entries: [XEntry], dest: URL,
                     onFile: (String) -> Void, onProgress: (Double) -> Void) throws -> UInt64 {
    let writer = try ZarWriter(url: dest)
    let (root, files) = ZarWriter.buildTree(entries)
    let total = max(files.reduce(UInt64(0)) { $0 + UInt64($1.1.size) }, 1)
    var done: UInt64 = 0
    for (node, e) in files {
        onFile((e.path as NSString).lastPathComponent)
        node.offset = writer.streamPos
        node.size = UInt64(e.size)
        if e.size > 0 {
            try reader.forEachChunk(e) { chunk in
                try writer.append(chunk)
                done += UInt64(chunk.count)
                onProgress(Double(done) / Double(total))
            }
        }
    }
    return try writer.finish(root: root)
}
