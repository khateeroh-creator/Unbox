import SwiftUI
import UniformTypeIdentifiers

enum FileIdentifier {
    static func identify(url: URL) throws -> [InfoRow] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let size = try fh.seekToEnd()
        try fh.seek(toOffset: 0)
        let head = try fh.read(upToCount: 0x9400) ?? Data()
        var tail = Data()
        if size >= 144 {
            try fh.seek(toOffset: size - 144)
            tail = try fh.read(upToCount: 144) ?? Data()
        }

        var format = "Unknown"
        var extra = [InfoRow]()

        func add(_ k: String, _ v: String) { extra.append(InfoRow(key: k, value: v)) }
        func at(_ o: Int) -> UInt8 {
            (o >= 0 && o < head.count) ? head[head.startIndex + o] : 0
        }
        func has(_ o: Int, _ b: [UInt8]) -> Bool {
            guard o >= 0, o + b.count <= head.count else { return false }
            return Array(head[(head.startIndex + o)..<(head.startIndex + o + b.count)]) == b
        }
        func text(_ o: Int, _ n: Int) -> String {
            guard o >= 0, o + n <= head.count else { return "" }
            let slice = head[(head.startIndex + o)..<(head.startIndex + o + n)]
            let chars = slice.map { (b: UInt8) -> Character in
                (b >= 32 && b < 127) ? Character(UnicodeScalar(b)) : " "
            }
            return String(chars).trimmingCharacters(in: .whitespaces)
        }
        func ascii(_ bytes: [UInt8]) -> String {
            let chars = bytes.map { (b: UInt8) -> Character in
                (b >= 32 && b < 127) ? Character(UnicodeScalar(b)) : " "
            }
            return String(chars).trimmingCharacters(in: .whitespaces)
        }

        if let reader = try? XisoReader(url: url) {
            format = "Xbox / Xbox 360 disc image (XDVDFS)"
            add("Layout", reader.layoutName)
            add("Tip", "Use ISO Info for the title ID and contents")
        } else if has(0, [0x50, 0x4B, 0x03, 0x04]) {
            format = "ZIP archive"
        } else if has(0, [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) {
            format = "7-Zip archive"
        } else if has(0, [0x52, 0x61, 0x72, 0x21]) {
            format = "RAR archive"
        } else if has(0, [0x1F, 0x8B]) {
            format = "GZip file"
        } else if has(0, Array("CON ".utf8)) || has(0, Array("LIVE".utf8)) || has(0, Array("PIRS".utf8)) {
            format = "Xbox 360 STFS package (\(text(0, 4)))"
            add("Tip", "Open it with the STFS Browser")
        } else if has(0, Array("XEX2".utf8)) {
            format = "Xbox 360 executable (XEX2)"
        } else if has(0, Array("XBEH".utf8)) {
            format = "Original Xbox executable (XBE)"
        } else if tail.count == 144 && tail.b32(140) == 0x169F_52D6 {
            format = "ZAR archive (ZArchive)"
            add("Tip", "Open it with the ZAR Extractor")
        } else if has(0, Array("NES".utf8) + [0x1A]) {
            format = "NES ROM (iNES)"
            let mapper = Int(at(6) >> 4) | Int(at(7) & 0xF0)
            add("PRG ROM", "\(Int(at(4)) * 16) KB")
            add("CHR ROM", at(5) == 0 ? "None (uses CHR RAM)" : "\(Int(at(5)) * 8) KB")
            add("Mapper", "\(mapper)")
            add("Battery save", at(6) & 2 != 0 ? "Yes" : "No")
            if at(7) & 0x0C == 0x08 { add("Header", "NES 2.0") }
        } else if has(0x104, [0xCE, 0xED, 0x66, 0x66]) {
            let flag = at(0x143)
            format = flag == 0xC0 ? "Game Boy Color ROM (color only)"
                   : (flag == 0x80 ? "Game Boy Color ROM (works on Game Boy)" : "Game Boy ROM")
            add("Title", text(0x134, 15))
        } else if has(4, [0x24, 0xFF, 0xAE, 0x51]) && at(0xB2) == 0x96 {
            format = "Game Boy Advance ROM"
            add("Title", text(0xA0, 12))
            add("Game code", text(0xAC, 4))
            add("Maker", text(0xB0, 2))
        } else if at(0x15C) == 0x56 && at(0x15D) == 0xCF {
            format = "Nintendo DS ROM"
            add("Title", text(0, 12))
            add("Game code", text(0xC, 4))
            add("Maker", text(0x10, 2))
            let unit = at(0x12)
            add("Console", unit == 0 ? "Nintendo DS" : (unit == 2 ? "DS with DSi features" : "DSi"))
        } else if head.count >= 0x40 && (has(0, [0x80, 0x37, 0x12, 0x40]) || has(0, [0x37, 0x80, 0x40, 0x12])
                                         || has(0, [0x40, 0x12, 0x37, 0x80])) {
            var h = [UInt8](head.prefix(0x40))
            var order = "Big-endian (.z64)"
            if h[0] == 0x37 {
                order = "Byte-swapped (.v64)"
                for i in stride(from: 0, to: 0x40, by: 2) { h.swapAt(i, i + 1) }
            } else if h[0] == 0x40 {
                order = "Little-endian (.n64)"
                for i in stride(from: 0, to: 0x40, by: 4) { h.swapAt(i, i + 3); h.swapAt(i + 1, i + 2) }
            }
            format = "Nintendo 64 ROM"
            add("Byte order", order)
            add("Title", ascii(Array(h[0x20..<0x34])))
            add("Game code", ascii(Array(h[0x3B..<0x3F])))
        } else if head.count > 0x20, head.b32(0x1C) == 0xC233_9F3D {
            format = "GameCube disc image"
            add("Game ID", text(0, 6))
            add("Title", text(0x20, 64))
        } else if head.count > 0x20, head.b32(0x18) == 0x5D1C_9EA3 {
            format = "Wii disc image"
            add("Game ID", text(0, 6))
            add("Title", text(0x20, 64))
        } else if has(0, Array("WBFS".utf8)) {
            format = "Wii WBFS image"
            add("Game ID", text(0x200, 6))
        } else if has(0, Array("CISO".utf8)) {
            format = "Compact ISO (CISO)"
        } else if has(0, Array("MComprHD".utf8)) {
            format = "CHD compressed disc image"
        } else if has(0, Array("PS-X EXE".utf8)) {
            format = "PlayStation executable"
        } else if has(0x100, Array("SEGA".utf8)) {
            format = "Sega Mega Drive / Genesis ROM"
            add("System", text(0x100, 16))
            add("Title", text(0x150, 48))
            add("Regions", text(0x1F0, 3))
        } else if has(0x7FF0, Array("TMR SEGA".utf8)) {
            let region = at(0x7FFF) >> 4
            let names: [UInt8: String] = [3: "Master System (Japan)", 4: "Master System (Export)",
                                          5: "Game Gear (Japan)", 6: "Game Gear (Export)", 7: "Game Gear (International)"]
            format = "Sega Master System / Game Gear ROM"
            add("System", names[region] ?? "Unknown")
        } else if has(0, Array("SEGA SEGASATURN".utf8)) {
            format = "Sega Saturn disc"
            add("Title", text(0x60, 112))
        } else if has(0, Array("SEGA SEGAKATANA".utf8)) {
            format = "Sega Dreamcast disc"
            add("Title", text(0x80, 128))
        } else if has(0, Array("SEGADISCSYSTEM".utf8)) {
            format = "Sega CD disc"
        } else if has(0x8001, Array("CD001".utf8)) || has(0x9311, Array("CD001".utf8)) || has(0x9319, Array("CD001".utf8)) {
            let pvd = has(0x8001, Array("CD001".utf8)) ? 0x8000 : (has(0x9311, Array("CD001".utf8)) ? 0x9310 : 0x9318)
            let system = text(pvd + 8, 32)
            if system.uppercased().contains("PLAYSTATION") {
                format = "PlayStation 1 / 2 disc image (ISO 9660)"
            } else if system.uppercased().contains("PSP") {
                format = "PSP disc image (ISO 9660)"
            } else {
                format = "Disc image (ISO 9660)"
            }
            if !system.isEmpty { add("System ID", system) }
            let vol = text(pvd + 40, 32)
            if !vol.isEmpty { add("Volume", vol) }
            add("Sector size", pvd == 0x8000 ? "2048 bytes (plain ISO)" : "2352 bytes (raw BIN)")
        } else if has(0, [0x89, 0x50, 0x4E, 0x47]) {
            format = "PNG image"
        } else if has(0, [0xFF, 0xD8, 0xFF]) {
            format = "JPEG image"
        } else if has(0, Array("%PDF".utf8)) {
            format = "PDF document"
        } else if has(0, [0x7F, 0x45, 0x4C, 0x46]) {
            format = "ELF executable"
        } else {
            let first = head.prefix(8).map { String(format: "%02X", $0) }.joined(separator: " ")
            add("First bytes", first)
        }

        var rows = [InfoRow]()
        rows.append(InfoRow(key: "File", value: url.lastPathComponent))
        rows.append(InfoRow(key: "Size", value: formatBytes(size)))
        rows.append(InfoRow(key: "Detected as", value: format))
        rows.append(contentsOf: extra)
        return rows
    }
}

struct IdentifyView: View {
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var rows: [InfoRow] = []

    var body: some View {
        ToolPage(title: "File Identifier", subtitle: "Detect what a file is from its header", icon: "magnifyingglass") {
            ActionButton(title: "Choose file", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if !rows.isEmpty { InfoList(rows: rows) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            rows = []
            task.run { _ in
                let r = try FileIdentifier.identify(url: url)
                DispatchQueue.main.async { rows = r }
                return "Identified \(url.lastPathComponent)"
            }
        }
    }
}
