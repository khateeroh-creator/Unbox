import SwiftUI
import UniformTypeIdentifiers

struct HexView: View {
    @Environment(\.accent) private var accent
    @State private var picking = false
    @State private var url: URL?
    @State private var scoped = false
    @State private var size: UInt64 = 0
    @State private var offset: UInt64 = 0
    @State private var dump = ""
    @State private var jump = ""
    @State private var error: String?

    private let rows = 24
    private var page: UInt64 { UInt64(rows * 16) }

    var body: some View {
        ToolPage(title: "Hex Viewer", subtitle: "Browse the raw bytes of any file", icon: "chevron.left.forwardslash.chevron.right") {
            ActionButton(title: url == nil ? "Choose file" : "Choose another file", icon: "doc.badge.plus") { picking = true }
            if let e = error {
                Card { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange).font(.subheadline) }
            }
            if url != nil {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(url?.lastPathComponent ?? "")  ·  \(formatBytes(size))")
                            .font(.footnote).foregroundColor(.gray).lineLimit(1)
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(dump)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white)
                                .textSelection(.enabled)
                        }
                        HStack(spacing: 10) {
                            Button { move(-1) } label: { Image(systemName: "chevron.left.circle.fill") }
                                .disabled(offset == 0)
                            Text("0x" + String(offset, radix: 16, uppercase: true))
                                .font(.system(size: 13, design: .monospaced)).foregroundColor(accent)
                            Button { move(1) } label: { Image(systemName: "chevron.right.circle.fill") }
                                .disabled(offset + page >= size)
                            Spacer()
                            TextField("Go to (hex)", text: $jump)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundColor(.white)
                                .frame(width: 110)
                                .onSubmit { goTo() }
                        }
                        .font(.system(size: 26))
                        .foregroundColor(accent)
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            open(u)
        }
        .onDisappear { release() }
    }

    private func release() {
        if scoped, let u = url { u.stopAccessingSecurityScopedResource() }
        scoped = false
    }

    private func open(_ u: URL) {
        release()
        scoped = u.startAccessingSecurityScopedResource()
        url = u
        error = nil
        let attrs = try? FileManager.default.attributesOfItem(atPath: u.path)
        size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
        offset = 0
        load()
    }

    private func move(_ dir: Int) {
        Haptics.soft()
        if dir < 0 { offset = offset > page ? offset - page : 0 }
        else if offset + page < size { offset += page }
        load()
    }

    private func goTo() {
        let cleaned = jump.replacingOccurrences(of: "0x", with: "").trimmingCharacters(in: .whitespaces)
        if let v = UInt64(cleaned, radix: 16), v < max(size, 1) {
            offset = (v / 16) * 16
            load()
        }
    }

    private func load() {
        guard let u = url else { return }
        do {
            let h = try FileHandle(forReadingFrom: u)
            defer { try? h.close() }
            try h.seek(toOffset: offset)
            let data = try h.read(upToCount: rows * 16) ?? Data()
            dump = HexView.format(data, base: offset)
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func format(_ data: Data, base: UInt64) -> String {
        var lines = [String]()
        let bytes = [UInt8](data)
        var i = 0
        while i < bytes.count {
            let row = Array(bytes[i..<min(i + 16, bytes.count)])
            let hex = row.map { String(format: "%02X", $0) }.joined(separator: " ")
            let pad = String(repeating: "   ", count: 16 - row.count)
            let ascii = String(row.map { (b: UInt8) -> Character in
                (b >= 32 && b < 127) ? Character(UnicodeScalar(b)) : "."
            })
            lines.append(String(format: "%08llX  ", base + UInt64(i)) + hex + pad + "  " + ascii)
            i += 16
        }
        return lines.joined(separator: "\n")
    }
}
