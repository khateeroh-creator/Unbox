import SwiftUI
import UniformTypeIdentifiers

enum PatchError: LocalizedError {
    case unknown, corrupt, wrongBase, tooBig
    var errorDescription: String? {
        switch self {
        case .unknown: return "Unknown patch format. Supported: IPS, BPS and UPS."
        case .corrupt: return "The patch file looks damaged."
        case .wrongBase: return "This patch is for a different base file (checksum doesn't match)."
        case .tooBig: return "That file is too large to patch on a phone (limit is 512 MB)."
        }
    }
}

enum Patcher {
    static func apply(base: [UInt8], patch p: [UInt8]) throws -> ([UInt8], String) {
        if p.count >= 5, Array(p[0..<5]) == Array("PATCH".utf8) { return (try ips(base, p), "IPS") }
        if p.count >= 4, Array(p[0..<4]) == Array("BPS1".utf8) { return (try bps(base, p), "BPS") }
        if p.count >= 4, Array(p[0..<4]) == Array("UPS1".utf8) { return (try ups(base, p), "UPS") }
        throw PatchError.unknown
    }

    private static func crc(_ bytes: [UInt8]) -> UInt32 {
        var c = CRC32()
        c.update(bytes)
        return c.result
    }

    private static func le32(_ p: [UInt8], _ o: Int) -> UInt32 {
        UInt32(p[o]) | (UInt32(p[o + 1]) << 8) | (UInt32(p[o + 2]) << 16) | (UInt32(p[o + 3]) << 24)
    }

    // MARK: IPS

    private static func ips(_ src: [UInt8], _ p: [UInt8]) throws -> [UInt8] {
        var out = src
        var i = 5
        while i + 3 <= p.count {
            let o = (Int(p[i]) << 16) | (Int(p[i + 1]) << 8) | Int(p[i + 2])
            i += 3
            if o == 0x454F46 {                       // "EOF"
                if i + 3 <= p.count {
                    let t = (Int(p[i]) << 16) | (Int(p[i + 1]) << 8) | Int(p[i + 2])
                    if t < out.count { out.removeLast(out.count - t) }
                }
                break
            }
            guard i + 2 <= p.count else { throw PatchError.corrupt }
            let size = (Int(p[i]) << 8) | Int(p[i + 1])
            i += 2
            if size == 0 {
                guard i + 3 <= p.count else { throw PatchError.corrupt }
                let run = (Int(p[i]) << 8) | Int(p[i + 1])
                let value = p[i + 2]
                i += 3
                if o + run > out.count { out.append(contentsOf: [UInt8](repeating: 0, count: o + run - out.count)) }
                for k in 0..<run { out[o + k] = value }
            } else {
                guard i + size <= p.count else { throw PatchError.corrupt }
                if o + size > out.count { out.append(contentsOf: [UInt8](repeating: 0, count: o + size - out.count)) }
                for k in 0..<size { out[o + k] = p[i + k] }
                i += size
            }
        }
        return out
    }

    // MARK: BPS

    private static func bps(_ src: [UInt8], _ p: [UInt8]) throws -> [UInt8] {
        guard p.count >= 19 else { throw PatchError.corrupt }
        var i = 4
        func varint() throws -> Int {
            var data = 0
            var shift = 1
            while true {
                guard i < p.count else { throw PatchError.corrupt }
                let x = Int(p[i])
                i += 1
                data += (x & 0x7F) * shift
                if x & 0x80 != 0 { break }
                shift <<= 7
                data += shift
            }
            return data
        }
        let sourceSize = try varint()
        let targetSize = try varint()
        let metaSize = try varint()
        i += metaSize
        guard sourceSize == src.count else { throw PatchError.wrongBase }
        guard targetSize < 512 * 1024 * 1024 else { throw PatchError.tooBig }

        let end = p.count - 12
        var out = [UInt8](repeating: 0, count: targetSize)
        var outPos = 0, srcRel = 0, tgtRel = 0
        while i < end {
            let cmd = try varint()
            var len = (cmd >> 2) + 1
            switch cmd & 3 {
            case 0:
                guard outPos + len <= out.count, outPos + len <= src.count else { throw PatchError.corrupt }
                while len > 0 { out[outPos] = src[outPos]; outPos += 1; len -= 1 }
            case 1:
                guard outPos + len <= out.count, i + len <= end else { throw PatchError.corrupt }
                while len > 0 { out[outPos] = p[i]; outPos += 1; i += 1; len -= 1 }
            case 2:
                let d = try varint()
                srcRel += (d & 1 != 0 ? -1 : 1) * (d >> 1)
                guard srcRel >= 0, srcRel + len <= src.count, outPos + len <= out.count else { throw PatchError.corrupt }
                while len > 0 { out[outPos] = src[srcRel]; outPos += 1; srcRel += 1; len -= 1 }
            default:
                let d = try varint()
                tgtRel += (d & 1 != 0 ? -1 : 1) * (d >> 1)
                guard tgtRel >= 0, outPos + len <= out.count else { throw PatchError.corrupt }
                while len > 0 {
                    guard tgtRel < outPos else { throw PatchError.corrupt }
                    out[outPos] = out[tgtRel]; outPos += 1; tgtRel += 1; len -= 1
                }
            }
        }
        guard crc(src) == le32(p, p.count - 12) else { throw PatchError.wrongBase }
        guard crc(out) == le32(p, p.count - 8) else { throw PatchError.corrupt }
        return out
    }

    // MARK: UPS

    private static func ups(_ src: [UInt8], _ p: [UInt8]) throws -> [UInt8] {
        guard p.count >= 18 else { throw PatchError.corrupt }
        var i = 4
        func varint() throws -> Int {
            var data = 0
            var shift = 1
            while true {
                guard i < p.count else { throw PatchError.corrupt }
                let x = Int(p[i])
                i += 1
                data += (x & 0x7F) * shift
                if x & 0x80 != 0 { break }
                shift <<= 7
                data += shift
            }
            return data
        }
        let inSize = try varint()
        let outSize = try varint()
        guard inSize == src.count else { throw PatchError.wrongBase }
        guard outSize < 512 * 1024 * 1024 else { throw PatchError.tooBig }
        var out = src
        if out.count > outSize { out.removeLast(out.count - outSize) }
        else if out.count < outSize { out.append(contentsOf: [UInt8](repeating: 0, count: outSize - out.count)) }

        let end = p.count - 12
        var pos = 0
        while i < end {
            pos += try varint()
            while i < end {
                let x = p[i]
                i += 1
                if pos < out.count { out[pos] ^= x }
                pos += 1
                if x == 0 { break }
            }
        }
        guard crc(src) == le32(p, p.count - 12) else { throw PatchError.wrongBase }
        return out
    }
}

struct PatchView: View {
    @Environment(\.accent) private var accent
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var pickingFor = 0            // 0 = base, 1 = patch
    @State private var baseURL: URL?
    @State private var patchURL: URL?
    @State private var outPath = ""

    var body: some View {
        ToolPage(title: "Patch Applier", subtitle: "Apply IPS, BPS and UPS patches to a file", icon: "bandage") {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    pickRow("Base file (ROM)", baseURL) { pickingFor = 0; picking = true }
                    pickRow("Patch file", patchURL) { pickingFor = 1; picking = true }
                }
            }
            ActionButton(title: "Apply patch", icon: "wand.and.stars",
                         disabled: task.busy || baseURL == nil || patchURL == nil) { apply() }
            TaskStatus(task: task)
            if !outPath.isEmpty && task.result != nil {
                ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(outPath) }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            if pickingFor == 0 { baseURL = u } else { patchURL = u }
        }
    }

    private func pickRow(_ title: String, _ url: URL?, _ action: @escaping () -> Void) -> some View {
        Button(action: { Haptics.soft(); action() }) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundColor(.gray)
                    Text(url?.lastPathComponent ?? "Tap to choose")
                        .font(.system(size: 15, design: .rounded))
                        .foregroundColor(url == nil ? accent : .white)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.gray)
            }
        }
    }

    private func apply() {
        guard let b = baseURL, let p = patchURL else { return }
        task.run { t in
            let ab = b.startAccessingSecurityScopedResource()
            let ap = p.startAccessingSecurityScopedResource()
            defer {
                if ab { b.stopAccessingSecurityScopedResource() }
                if ap { p.stopAccessingSecurityScopedResource() }
            }
            let size = ((try? FileManager.default.attributesOfItem(atPath: b.path))?[.size] as? NSNumber)?.intValue ?? 0
            guard size < 512 * 1024 * 1024 else { throw PatchError.tooBig }
            t.report(0.2, "Reading files…")
            let base = [UInt8](try Data(contentsOf: b))
            let patch = [UInt8](try Data(contentsOf: p))
            t.report(0.5, "Applying patch…")
            let (out, kind) = try Patcher.apply(base: base, patch: patch)

            let name = b.deletingPathExtension().lastPathComponent
            let ext = b.pathExtension
            let outName = safeName(name) + "_patched" + (ext.isEmpty ? "" : "." + ext)
            let dest = AppInfo.documents.appendingPathComponent(outName)
            try? FileManager.default.removeItem(at: dest)
            t.report(0.9, "Saving…")
            try Data(out).write(to: dest)
            DispatchQueue.main.async { outPath = AppInfo.documents.path }
            return "Applied \(kind) patch. Saved \(outName)"
        }
    }
}
