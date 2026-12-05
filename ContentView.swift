import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var picking = false
    @State private var busy = false
    @State private var progress = 0.0
    @State private var status = "Pick an Xbox / Xbox 360 ISO to extract. Files are saved to On My iPhone → Xiso Extract."

    var body: some View {
        VStack(spacing: 20) {
            Text("Xiso Extract").font(.largeTitle.bold())
            Text(status)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            if busy { ProgressView(value: progress) }
            Button("Choose ISO") { picking = true }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
        }
        .padding()
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { run(url) }
        }
    }

    private func run(_ url: URL) {
        busy = true; progress = 0; status = "Reading ISO…"
        DispatchQueue.global(qos: .userInitiated).async {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let reader = try XisoReader(url: url)
                let entries = try reader.listAll()
                let files = entries.filter { !$0.isDir }
                let total = max(files.reduce(UInt64(0)) { $0 + UInt64($1.size) }, 1)
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let dest = docs.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                var done: UInt64 = 0
                for e in entries {
                    let target = dest.appendingPathComponent(e.path)
                    if e.isDir {
                        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                    } else {
                        try reader.copyFile(e, to: target) { n in
                            done += n
                            let p = Double(done) / Double(total)
                            DispatchQueue.main.async { progress = p }
                        }
                    }
                }
                DispatchQueue.main.async {
                    busy = false
                    status = "Done: \(files.count) files extracted to Xiso Extract/\(dest.lastPathComponent) in the Files app."
                }
            } catch {
                DispatchQueue.main.async {
                    busy = false
                    status = "Failed: \(error.localizedDescription)"
                }
            }
        }
    }
}
