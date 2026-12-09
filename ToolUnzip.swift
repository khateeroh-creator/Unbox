import SwiftUI
import UniformTypeIdentifiers

struct UnzipView: View {
    @StateObject private var task = ToolTask()
    @State private var picking = false
    @State private var outPath = ""

    var body: some View {
        ToolPage(title: "Unzip", subtitle: "Extract every file from a .zip", icon: "doc.zipper") {
            ActionButton(title: "Choose .zip file", icon: "doc.badge.plus", disabled: task.busy) { picking = true }
            TaskStatus(task: task)
            if !outPath.isEmpty && task.result != nil {
                ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(outPath) }
            }
            Card {
                Text("Works with normal and store-only zips, including files over 4 GB. Password-protected zips aren't supported.")
                    .font(.caption).foregroundColor(.gray)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            outPath = ""
            task.run { t in
                let access = u.startAccessingSecurityScopedResource()
                defer { if access { u.stopAccessingSecurityScopedResource() } }
                let zip = try ZipReader(url: u)
                let folder = AppInfo.documents.appendingPathComponent(safeName(u.deletingPathExtension().lastPathComponent))
                try? FileManager.default.removeItem(at: folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let n = try zip.extractAll(to: folder) { p, name in t.report(p, name) }
                DispatchQueue.main.async { outPath = folder.path }
                return "Extracted \(n) files to \(folder.lastPathComponent)"
            }
        }
    }
}
