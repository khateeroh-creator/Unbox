import SwiftUI
import UniformTypeIdentifiers

enum ISOInfo {
    static func analyze(url: URL, task: ToolTask) throws -> [InfoRow] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        task.report(0.1, "Reading directory…")
        let reader = try XisoReader(url: url)
        let entries = try reader.listAll()
        let files = entries.filter { !$0.isDir }
        let folders = entries.filter { $0.isDir }
        let bytes = files.reduce(UInt64(0)) { $0 + UInt64($1.size) }
        let fileSize = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.uint64Value ?? 0

        var rows = [InfoRow]()
        rows.append(InfoRow(key: "File", value: url.lastPathComponent))
        rows.append(InfoRow(key: "Disc image size", value: formatBytes(fileSize)))
        rows.append(InfoRow(key: "Layout", value: reader.layoutName))
        rows.append(InfoRow(key: "Files", value: "\(files.count) files in \(folders.count) folders"))
        rows.append(InfoRow(key: "Game data", value: formatBytes(bytes)))
        if fileSize > bytes {
            rows.append(InfoRow(key: "Padding and extras", value: formatBytes(fileSize - bytes)))
        }

        let top = entries.filter { !$0.path.contains("/") }.map { $0.path }
        if !top.isEmpty {
            rows.append(InfoRow(key: "Top level", value: top.prefix(12).joined(separator: ", ")
                                + (top.count > 12 ? " …" : "")))
        }

        task.report(0.6, "Reading executable…")
        if let xex = files.first(where: { $0.path.lowercased() == "default.xex" }),
           let data = reader.readBytes(xex, count: 0x4000) {
            rows.append(InfoRow(key: "Executable", value: "default.xex (Xbox 360)"))
            rows.append(contentsOf: parseXEX(data))
        } else if let xbe = files.first(where: { $0.path.lowercased() == "default.xbe" }),
                  let data = reader.readBytes(xbe, count: 0x2000) {
            rows.append(InfoRow(key: "Executable", value: "default.xbe (original Xbox)"))
            rows.append(contentsOf: parseXBE(data))
        } else {
            rows.append(InfoRow(key: "Executable", value: "No default.xex or default.xbe at the top level"))
        }

        if files.contains(where: { $0.path.lowercased().hasPrefix("$systemupdate/") }) {
            let su = files.filter { $0.path.lowercased().hasPrefix("$systemupdate/") }
                .reduce(UInt64(0)) { $0 + UInt64($1.size) }
            rows.append(InfoRow(key: "$SystemUpdate", value: "\(formatBytes(su)) (can be skipped in ZAR)"))
        }
        return rows
    }

    private static func hex8(_ v: UInt32) -> String {
        String(format: "%08X", v)
    }

    private static func parseXEX(_ d: Data) -> [InfoRow] {
        var rows = [InfoRow]()
        guard d.count > 0x20, d.b32(0) == 0x58455832 else {      // "XEX2"
            rows.append(InfoRow(key: "XEX header", value: "Not a standard XEX2 file"))
            return rows
        }
        let count = Int(d.b32(0x14))
        var execOffset = -1
        var i = 0
        while i < count, 0x18 + i * 8 + 8 <= d.count {
            let key = d.b32(0x18 + i * 8)
            let value = d.b32(0x18 + i * 8 + 4)
            if key == 0x0004_0006 { execOffset = Int(value) }
            i += 1
        }
        guard execOffset >= 0, execOffset + 0x18 <= d.count else {
            rows.append(InfoRow(key: "Execution info", value: "Not found"))
            return rows
        }
        let media = d.b32(execOffset)
        let version = d.b32(execOffset + 4)
        let baseVersion = d.b32(execOffset + 8)
        let titleID = d.b32(execOffset + 12)
        let discNumber = Int(d[d.startIndex + execOffset + 0x12])
        let discCount = Int(d[d.startIndex + execOffset + 0x13])

        rows.append(InfoRow(key: "Title ID", value: hex8(titleID)))
        let b1 = UInt8((titleID >> 24) & 0xFF), b2 = UInt8((titleID >> 16) & 0xFF)
        if b1 >= 0x30, b1 < 0x7F, b2 >= 0x30, b2 < 0x7F {
            rows.append(InfoRow(key: "Publisher code",
                                value: String(UnicodeScalar(b1)) + String(UnicodeScalar(b2))))
        }
        rows.append(InfoRow(key: "Media ID", value: hex8(media)))
        rows.append(InfoRow(key: "Version", value: "\(version >> 28).\((version >> 24) & 0xF).\((version >> 8) & 0xFFFF) build \(version & 0xFF)"))
        if baseVersion != version {
            rows.append(InfoRow(key: "Base version", value: hex8(baseVersion)))
        }
        if discCount > 0 {
            rows.append(InfoRow(key: "Disc", value: "\(discNumber) of \(discCount)"))
        }
        return rows
    }

    private static func parseXBE(_ d: Data) -> [InfoRow] {
        var rows = [InfoRow]()
        guard d.count > 0x120, d.b32(0) == 0x58424548 else {      // "XBEH"
            rows.append(InfoRow(key: "XBE header", value: "Not a standard XBE file"))
            return rows
        }
        func le32(_ o: Int) -> UInt32 {
            UInt32(d[d.startIndex + o]) | UInt32(d[d.startIndex + o + 1]) << 8
                | UInt32(d[d.startIndex + o + 2]) << 16 | UInt32(d[d.startIndex + o + 3]) << 24
        }
        let base = le32(0x104)
        let certAddr = le32(0x118)
        guard certAddr >= base else { return rows }
        let cert = Int(certAddr - base)
        guard cert + 0x5C <= d.count else { return rows }
        let titleID = le32(cert + 8)
        let raw = d.subdata(in: (d.startIndex + cert + 12)..<(d.startIndex + cert + 12 + 80))
        let name = (String(data: raw, encoding: .utf16LittleEndian) ?? "")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { rows.append(InfoRow(key: "Title", value: name)) }
        rows.append(InfoRow(key: "Title ID", value: hex8(titleID)))
        return rows
    }
}

struct ISOInfoView: View {
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var rows: [InfoRow] = []

    var body: some View {
        ToolPage(title: "ISO Info", subtitle: "Inspect an Xbox or Xbox 360 ISO without extracting it", icon: "info.circle") {
            ActionButton(title: "Choose ISO", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if !rows.isEmpty { InfoList(rows: rows) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            rows = []
            task.run { t in
                let r = try ISOInfo.analyze(url: url, task: t)
                DispatchQueue.main.async { rows = r }
                return "Read \(url.lastPathComponent)"
            }
        }
    }
}
