import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

struct HashResult {
    var crc32 = ""
    var md5 = ""
    var sha1 = ""
    var sha256 = ""
}

struct HashView: View {
    @Environment(\.accent) private var accent
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var hashes: HashResult?
    @State private var expected = ""

    var body: some View {
        ToolPage(title: "Hash Checker", subtitle: "Verify a file against a known checksum", icon: "number") {
            ActionButton(title: "Choose file", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if let h = hashes {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        hashRow("CRC32", h.crc32)
                        hashRow("MD5", h.md5)
                        hashRow("SHA-1", h.sha1)
                        hashRow("SHA-256", h.sha256)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("COMPARE").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.gray)
                        TextField("Paste the expected hash", text: $expected)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(.white)
                        if let m = match(h) {
                            Label(m, systemImage: "checkmark.seal.fill")
                                .font(.subheadline.weight(.semibold)).foregroundColor(accent)
                        } else if !expected.trimmingCharacters(in: .whitespaces).isEmpty {
                            Label("No match", systemImage: "xmark.seal.fill")
                                .font(.subheadline.weight(.semibold)).foregroundColor(.orange)
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            hashes = nil
            task.run { t in
                let r = try HashView.compute(url: url, task: t)
                DispatchQueue.main.async { hashes = r }
                return "Hashed \(url.lastPathComponent)"
            }
        }
    }

    private func hashRow(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.gray)
            Text(value)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(.white)
                .textSelection(.enabled)
        }
    }

    private func match(_ h: HashResult) -> String? {
        let e = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !e.isEmpty else { return nil }
        if e == h.crc32 { return "Matches CRC32" }
        if e == h.md5 { return "Matches MD5" }
        if e == h.sha1 { return "Matches SHA-1" }
        if e == h.sha256 { return "Matches SHA-256" }
        return nil
    }

    static func compute(url: URL, task: ToolTask) throws -> HashResult {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let size = try h.seekToEnd()
        try h.seek(toOffset: 0)

        var crc = CRC32()
        var md5 = Insecure.MD5()
        var sha1 = Insecure.SHA1()
        var sha256 = SHA256()
        var done: UInt64 = 0
        var eof = false
        while !eof {
            try autoreleasepool {
                guard let chunk = try h.read(upToCount: 4 << 20), !chunk.isEmpty else {
                    eof = true
                    return
                }
                crc.update(chunk)
                md5.update(data: chunk)
                sha1.update(data: chunk)
                sha256.update(data: chunk)
                done += UInt64(chunk.count)
                task.report(Double(done) / Double(max(size, 1)), url.lastPathComponent)
            }
        }
        let toHex = { (bytes: [UInt8]) -> String in bytes.map { String(format: "%02x", $0) }.joined() }
        var out = HashResult()
        out.crc32 = String(format: "%08x", crc.result)
        out.md5 = toHex(Array(md5.finalize()))
        out.sha1 = toHex(Array(sha1.finalize()))
        out.sha256 = toHex(Array(sha256.finalize()))
        return out
    }
}
