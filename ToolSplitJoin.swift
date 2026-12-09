import SwiftUI
import UniformTypeIdentifiers

struct SplitJoinView: View {
    @Environment(\.accent) private var accent
    @StateObject private var task = ToolTask()
    @State private var pickingSplit = false
    @State private var pickingJoin = false
    @State private var partChoice = 1
    @State private var outPath = ""

    private let sizes: [(String, UInt64)] = [("1 GB", 1_000_000_000), ("2 GB", 2_000_000_000), ("4 GB", 4_000_000_000)]

    var body: some View {
        ToolPage(title: "Split & Join", subtitle: "Cut big files into parts and put them back", icon: "scissors") {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("SPLIT").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.gray)
                    Picker("Part size", selection: $partChoice) {
                        ForEach(0..<sizes.count, id: \.self) { i in Text(sizes[i].0).tag(i) }
                    }
                    .pickerStyle(.segmented)
                    Text("4 GB parts fit on FAT32 drives.").font(.caption).foregroundColor(.gray)
                    ActionButton(title: "Choose file to split", icon: "scissors", disabled: task.busy) { pickingSplit = true }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("JOIN").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.gray)
                    Text("Pick all the parts (.001, .002 …) together.").font(.caption).foregroundColor(.gray)
                    ActionButton(title: "Choose parts to join", icon: "link", filled: false, disabled: task.busy) { pickingJoin = true }
                }
            }
            TaskStatus(task: task)
            if !outPath.isEmpty && task.result != nil {
                ActionButton(title: "Open in Files", icon: "folder", filled: false) { openInFiles(outPath) }
            }
        }
        .fileImporter(isPresented: $pickingSplit, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            split(u)
        }
        .fileImporter(isPresented: $pickingJoin, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, urls.count > 1 else { return }
            join(urls)
        }
    }

    private func split(_ u: URL) {
        let partSize = sizes[min(max(partChoice, 0), sizes.count - 1)].1
        outPath = ""
        task.run { t in
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let input = try FileHandle(forReadingFrom: u)
            defer { try? input.close() }
            let total = try input.seekToEnd()
            try input.seek(toOffset: 0)
            let folder = AppInfo.documents.appendingPathComponent(safeName(u.lastPathComponent) + "_split")
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

            var done: UInt64 = 0
            var part = 1
            while done < total {
                let name = String(format: "%@.%03d", safeName(u.lastPathComponent), part)
                let dest = folder.appendingPathComponent(name)
                FileManager.default.createFile(atPath: dest.path, contents: nil)
                let out = try FileHandle(forWritingTo: dest)
                var written: UInt64 = 0
                while written < partSize && done < total {
                    let n = Int(min(UInt64(4 << 20), min(partSize - written, total - done)))
                    try autoreleasepool {
                        guard let chunk = try input.read(upToCount: n), !chunk.isEmpty else { throw ZipError.corrupt }
                        try out.write(contentsOf: chunk)
                        written += UInt64(chunk.count)
                        done += UInt64(chunk.count)
                    }
                    t.report(Double(done) / Double(max(total, 1)), name)
                }
                try? out.close()
                part += 1
            }
            DispatchQueue.main.async { outPath = folder.path }
            return "Split into \(part - 1) parts"
        }
    }

    private func join(_ urls: [URL]) {
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        outPath = ""
        task.run { t in
            var scoped = [URL]()
            for u in sorted where u.startAccessingSecurityScopedResource() { scoped.append(u) }
            defer { for u in scoped { u.stopAccessingSecurityScopedResource() } }

            var outName = sorted[0].lastPathComponent
            if let dot = outName.lastIndex(of: "."), outName[outName.index(after: dot)...].allSatisfy({ $0.isNumber }) {
                outName = String(outName[..<dot])
            } else {
                outName += "_joined"
            }
            let dest = AppInfo.documents.appendingPathComponent(safeName(outName))
            try? FileManager.default.removeItem(at: dest)
            FileManager.default.createFile(atPath: dest.path, contents: nil)
            let out = try FileHandle(forWritingTo: dest)
            defer { try? out.close() }

            var totalSize: UInt64 = 0
            for u in sorted {
                totalSize += ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? NSNumber)?.uint64Value ?? 0
            }
            var done: UInt64 = 0
            for u in sorted {
                let input = try FileHandle(forReadingFrom: u)
                defer { try? input.close() }
                var eof = false
                while !eof {
                    try autoreleasepool {
                        guard let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty else {
                            eof = true
                            return
                        }
                        try out.write(contentsOf: chunk)
                        done += UInt64(chunk.count)
                        t.report(Double(done) / Double(max(totalSize, 1)), u.lastPathComponent)
                    }
                }
            }
            DispatchQueue.main.async { outPath = AppInfo.documents.path }
            return "Joined \(sorted.count) parts into \(dest.lastPathComponent)"
        }
    }
}
