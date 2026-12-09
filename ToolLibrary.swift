import SwiftUI

struct LibraryItem: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let isDir: Bool
    var size: UInt64
    let date: Date
}

struct LibraryView: View {
    @Environment(\.accent) private var accent
    @State private var items: [LibraryItem] = []
    @State private var freeSpace: UInt64 = 0
    @State private var usedSpace: UInt64 = 0
    @State private var loading = false
    @State private var shareURL: URL?
    @State private var deleting: LibraryItem?

    var body: some View {
        ToolPage(title: "Library", subtitle: "Everything Unbox has saved on this device", icon: "tray.full") {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Used by Unbox").font(.caption).foregroundColor(.gray)
                        Spacer()
                        Text(formatBytes(usedSpace)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(.white)
                    }
                    HStack {
                        Text("Free on device").font(.caption).foregroundColor(.gray)
                        Spacer()
                        Text(formatBytes(freeSpace)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(accent)
                    }
                }
            }
            ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(AppInfo.documents.path) }
            if loading && items.isEmpty {
                Card { Text("Loading…").font(.footnote).foregroundColor(.gray) }
            } else if items.isEmpty {
                Card { Text("Nothing here yet. Extract or convert something and it will show up.").font(.footnote).foregroundColor(.gray) }
            }
            ForEach(items) { item in
                Card {
                    HStack(spacing: 12) {
                        Image(systemName: item.isDir ? "folder.fill" : "doc.fill")
                            .foregroundColor(accent)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                                .lineLimit(1).truncationMode(.middle)
                            Text(formatBytes(item.size) + "  ·  " + item.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundColor(.gray)
                        }
                        Spacer()
                        Menu {
                            if !item.isDir {
                                Button { shareURL = item.url } label: { Label("Share", systemImage: "square.and.arrow.up") }
                            }
                            Button { openInFiles(item.url.path) } label: { Label("Show in Files", systemImage: "folder") }
                            Button(role: .destructive) { deleting = item } label: { Label("Delete", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 22)).foregroundColor(accent)
                        }
                    }
                }
            }
        }
        .onAppear { reload() }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let u = shareURL { ShareSheet(items: [u]) }
        }
        .alert("Delete this item?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let d = deleting { try? FileManager.default.removeItem(at: d.url) }
                deleting = nil
                Haptics.success()
                reload()
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text(deleting?.name ?? "")
        }
    }

    private func reload() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let root = AppInfo.documents
            let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
            var found = [LibraryItem]()
            if let list = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keys,
                                                      options: [.skipsHiddenFiles]) {
                for u in list {
                    let v = try? u.resourceValues(forKeys: Set(keys))
                    let isDir = v?.isDirectory ?? false
                    var size = UInt64(v?.fileSize ?? 0)
                    if isDir { size = LibraryView.folderSize(u) }
                    found.append(LibraryItem(url: u, name: u.lastPathComponent, isDir: isDir,
                                             size: size, date: v?.contentModificationDate ?? Date()))
                }
            }
            found.sort { $0.date > $1.date }
            let used = found.reduce(UInt64(0)) { $0 + $1.size }
            let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage ?? 0
            DispatchQueue.main.async {
                items = found
                usedSpace = used
                freeSpace = UInt64(max(free, 0))
                loading = false
            }
        }
    }

    private static func folderSize(_ url: URL) -> UInt64 {
        var total: UInt64 = 0
        if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey],
                                                  options: [], errorHandler: nil) {
            for case let f as URL in e {
                total += UInt64((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
        }
        return total
    }
}
