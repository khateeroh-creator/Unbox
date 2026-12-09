import SwiftUI

struct ToolItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
}

struct ToolsView: View {
    @Environment(\.accent) private var accent

    private let tools: [ToolItem] = [
        ToolItem(id: "isoinfo", title: "ISO Info", subtitle: "Title ID, layout, size and contents", icon: "info.circle"),
        ToolItem(id: "zar", title: "ZAR Extractor", subtitle: "Unpack or verify a .zar archive", icon: "archivebox"),
        ToolItem(id: "stfs", title: "STFS Browser", subtitle: "Open title updates, DLC and saves", icon: "shippingbox"),
        ToolItem(id: "identify", title: "File Identifier", subtitle: "Detect ROM and disc image types", icon: "magnifyingglass"),
        ToolItem(id: "hash", title: "Hash Checker", subtitle: "CRC32, MD5, SHA-1 and SHA-256", icon: "number"),
        ToolItem(id: "hex", title: "Hex Viewer", subtitle: "Browse the raw bytes of any file", icon: "chevron.left.forwardslash.chevron.right"),
        ToolItem(id: "patch", title: "Patch Applier", subtitle: "Apply IPS, BPS and UPS patches", icon: "bandage"),
        ToolItem(id: "unzip", title: "Unzip", subtitle: "Extract any .zip file", icon: "doc.zipper"),
        ToolItem(id: "split", title: "Split & Join", subtitle: "Cut big files into parts and back", icon: "scissors"),
        ToolItem(id: "library", title: "Library", subtitle: "Manage, share and delete outputs", icon: "tray.full"),
    ]

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(tools) { tool in
                        NavigationLink(destination: destination(tool.id)) {
                            card(tool)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(UBackground())
            .navigationTitle("Tools")
        }
        .navigationViewStyle(.stack)
    }

    private func card(_ tool: ToolItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: tool.icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: 46, height: 46)
                .background(Circle().fill(accent.opacity(0.16)))
            Text(tool.title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text(tool.subtitle)
                .font(.caption)
                .foregroundColor(.gray)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(accent.opacity(0.22), lineWidth: 1))
    }

    @ViewBuilder
    private func destination(_ id: String) -> some View {
        switch id {
        case "isoinfo": ISOInfoView()
        case "zar": ZarToolView()
        case "stfs": STFSToolView()
        case "identify": IdentifyView()
        case "hash": HashView()
        case "hex": HexView()
        case "patch": PatchView()
        case "unzip": UnzipView()
        case "split": SplitJoinView()
        default: LibraryView()
        }
    }
}
