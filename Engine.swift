import SwiftUI
import UIKit

enum Mode { case extract, zar }

enum Phase {
    case idle, working, done
    case failed(String)
}

struct HistoryItem: Codable, Identifiable {
    var id = UUID()
    var title: String
    var detail: String
    var date: Date
    var kind: String
}

private struct JobResult {
    let title: String
    let detail: String
    let path: String
}

/// Runs ISO extraction and ISO to ZAR conversion (single files or a queue).
final class JobEngine: ObservableObject {
    @Published var phase: Phase = .idle
    @Published var progress = 0.0
    @Published var currentFile = ""
    @Published var stage = ""
    @Published var queueText = ""
    @Published var filesDone = 0
    @Published var filesTotal = 0
    @Published var doneTitle = ""
    @Published var doneDetail = ""
    @Published var history: [HistoryItem] = []
    private(set) var outputPath = ""

    var busy: Bool {
        if case .working = phase { return true }
        return false
    }

    init() { loadHistory() }

    // MARK: - History

    private func loadHistory() {
        if let data = UserDefaults.standard.data(forKey: "history"),
           let items = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            history = items
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: "history")
        }
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    private func record(_ item: HistoryItem) {
        let save = UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true
        guard save else { return }
        history.insert(item, at: 0)
        if history.count > 30 { history.removeLast(history.count - 30) }
        saveHistory()
    }

    // MARK: - Running

    private func ui(_ f: @escaping () -> Void) {
        DispatchQueue.main.async(execute: f)
    }

    func run(urls: [URL], mode: Mode) {
        guard !busy, !urls.isEmpty else { return }
        let d = UserDefaults.standard
        let skipSys = d.object(forKey: "skipSysUpdate") as? Bool ?? true
        let level = d.object(forKey: "zstdLevel") as? Int ?? 6
        let keepAwake = d.object(forKey: "keepAwake") as? Bool ?? true

        phase = .working
        progress = 0; filesDone = 0; filesTotal = 0
        currentFile = "Reading…"; stage = ""
        queueText = urls.count > 1 ? "File 1 of \(urls.count)" : ""
        if keepAwake { UIApplication.shared.isIdleTimerDisabled = true }
        ZarWriter.level = Int32(level)
        Haptics.tap()

        DispatchQueue.global(qos: .userInitiated).async {
            var details = [String]()
            var titles = [String]()
            var lastPath = ""
            var failure: String?

            for (i, url) in urls.enumerated() {
                if urls.count > 1 {
                    let n = i + 1
                    self.ui {
                        self.queueText = "File \(n) of \(urls.count)"
                        self.progress = 0
                        self.filesDone = 0
                    }
                }
                do {
                    let r = try self.process(url, mode: mode, skipSys: skipSys)
                    details.append(r.detail)
                    titles.append(r.title)
                    lastPath = r.path
                    let item = HistoryItem(title: r.title, detail: r.detail, date: Date(),
                                           kind: mode == .zar ? "zar" : "extract")
                    self.ui { self.record(item) }
                } catch {
                    failure = "\(url.lastPathComponent): \(error.localizedDescription)"
                    break
                }
            }

            let count = urls.count
            self.ui {
                UIApplication.shared.isIdleTimerDisabled = false
                self.queueText = ""
                self.stage = ""
                if let f = failure {
                    self.phase = .failed(f)
                    Haptics.error()
                } else {
                    self.outputPath = lastPath
                    self.progress = 1
                    if count == 1 {
                        self.doneTitle = titles.first ?? "Done"
                        self.doneDetail = details.first ?? ""
                    } else {
                        self.doneTitle = "Finished \(count) files"
                        self.doneDetail = details.joined(separator: "\n")
                    }
                    self.phase = .done
                    Haptics.success()
                }
            }
        }
    }

    func reset() {
        if !busy { phase = .idle }
    }

    // MARK: - Work

    private func isZip(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let magic = try? h.read(upToCount: 4)
        return magic == Data([0x50, 0x4B, 0x03, 0x04])
    }

    private static func checkSpace(needed: UInt64) throws {
        let values = try? FileManager.default.temporaryDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage,
           UInt64(max(free, 0)) < needed + needed / 20 {
            throw ZipError.noSpace(needed: needed, free: UInt64(max(free, 0)))
        }
    }

    private static func isSystemUpdate(_ path: String) -> Bool {
        (path.split(separator: "/").first.map { $0.lowercased() }) == "$systemupdate"
    }

    private func process(_ url: URL, mode: Mode, skipSys: Bool) throws -> JobResult {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var tempISO: URL?
        defer { if let t = tempISO { try? FileManager.default.removeItem(at: t) } }
        var partial: URL?

        do {
            var isoURL = url
            var baseName = url.deletingPathExtension().lastPathComponent

            if isZip(url) {
                let zip = try ZipReader(url: url)
                let entry = try zip.findISO()
                let shown = (entry.name as NSString).lastPathComponent
                baseName = (shown as NSString).deletingPathExtension
                try Self.checkSpace(needed: entry.size)
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString + ".iso")
                tempISO = tmp
                ui { self.stage = "Unzipping"; self.currentFile = shown; self.progress = 0 }
                try zip.extract(entry, to: tmp) { f in
                    self.ui { self.progress = f }
                }
                isoURL = tmp
                ui { self.progress = 0; self.currentFile = "Reading ISO…" }
            }

            let reader = try XisoReader(url: isoURL)
            let entries = try reader.listAll()
            let files = entries.filter { !$0.isDir }
            let bytes = files.reduce(UInt64(0)) { $0 + UInt64($1.size) }
            let total = max(bytes, 1)
            let docs = AppInfo.documents
            let safeBase = safeName(baseName)

            switch mode {
            case .extract:
                let dest = docs.appendingPathComponent(safeBase)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                let n = files.count
                ui { self.stage = "Extracting"; self.filesTotal = n; self.filesDone = 0 }

                var done: UInt64 = 0
                var count = 0
                for e in entries {
                    let target = dest.appendingPathComponent(e.path)
                    if e.isDir {
                        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                        continue
                    }
                    let name = (e.path as NSString).lastPathComponent
                    ui { self.currentFile = name }
                    try reader.copyFile(e, to: target) { c in
                        done += c
                        let p = Double(done) / Double(total)
                        self.ui { self.progress = p }
                    }
                    count += 1
                    let c = count
                    ui { self.filesDone = c }
                }
                return JobResult(title: "Extracted \(files.count) files",
                                 detail: "\(formatBytes(bytes)) saved to Unbox/\(safeBase)",
                                 path: dest.path)

            case .zar:
                let dest = docs.appendingPathComponent(safeBase + ".zar")
                try? FileManager.default.removeItem(at: dest)
                partial = dest

                let zEntries = skipSys ? entries.filter { !Self.isSystemUpdate($0.path) } : entries
                let zFiles = zEntries.filter { !$0.isDir }
                let zBytes = zFiles.reduce(UInt64(0)) { $0 + UInt64($1.size) }
                let zn = zFiles.count
                ui { self.stage = "Converting to ZAR"; self.filesTotal = zn; self.filesDone = 0 }

                var count = 0
                let size = try convertISOToZar(reader: reader, entries: zEntries, dest: dest,
                    onFile: { name in
                        count += 1
                        let c = count
                        self.ui { self.currentFile = name; self.filesDone = c }
                    },
                    onProgress: { p in
                        self.ui { self.progress = p }
                    })
                partial = nil

                var detail = "\(formatBytes(size)) from \(formatBytes(zBytes)) of game data"
                if bytes > zBytes {
                    detail += " (skipped \(formatBytes(bytes - zBytes)) of $SystemUpdate)"
                }
                if !ZarWriter.compressionAvailable {
                    detail += ". Not compressed: zstd isn't included in this build."
                }
                return JobResult(title: "Created \(safeBase).zar", detail: detail, path: docs.path)
            }
        } catch {
            if let p = partial { try? FileManager.default.removeItem(at: p) }
            throw error
        }
    }
}
