import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

private let accent = Color(red: 0.42, green: 0.93, blue: 0.58)

final class MusicPlayer: ObservableObject {
    @Published var isOn: Bool {
        didSet { UserDefaults.standard.set(isOn, forKey: "musicOn"); apply() }
    }
    private var player: AVAudioPlayer?

    init() {
        isOn = UserDefaults.standard.object(forKey: "musicOn") as? Bool ?? true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if let url = Bundle.main.url(forResource: "music", withExtension: "wav") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1
            player?.volume = 0.35
            player?.prepareToPlay()
        }
        apply()
    }

    private func apply() {
        if isOn { player?.play() } else { player?.pause() }
    }
}

enum Phase {
    case idle, working, done
    case failed(String)
}

struct ContentView: View {
    @State private var picking = false
    @State private var phase: Phase = .idle
    @State private var progress = 0.0
    @State private var currentFile = ""
    @State private var filesDone = 0
    @State private var filesTotal = 0
    @State private var isoName = ""
    @State private var outputPath = ""
    @State private var totalBytes: UInt64 = 0
    @State private var glow = false
    @StateObject private var music = MusicPlayer()

    private var busy: Bool {
        if case .working = phase { return true }
        return false
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.08, blue: 0.04), .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 26) {
                Spacer(minLength: 8)
                header
                card
                Spacer(minLength: 8)
                chooseButton
            }
            .padding(24)
        }
        .overlay(alignment: .topTrailing) { musicButton }
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { run(url) }
        }
    }

    // MARK: - Pieces

    private var musicButton: some View {
        Button {
            music.isOn.toggle()
        } label: {
            Image(systemName: music.isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.white.opacity(0.08)))
        }
        .padding(.top, 8)
        .padding(.trailing, 16)
    }

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.22))
                    .frame(width: 150, height: 150)
                    .blur(radius: glow ? 30 : 16)
                Image(systemName: "opticaldisc")
                    .font(.system(size: 70, weight: .semibold))
                    .foregroundColor(accent)
            }
            .frame(height: 150)
            .onAppear {
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { glow = true }
            }
            Text("Unbox")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("Xbox & Xbox 360 ISO extractor")
                .font(.subheadline)
                .foregroundColor(.gray)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch phase {
        case .idle:
            VStack(spacing: 8) {
                Text("Pick an ISO or a .zip to unpack")
                    .font(.headline).foregroundColor(.white)
                Text("Zips with an ISO inside work too. Extracted files are saved in the Files app under On My iPhone → Unbox.")
                    .font(.footnote).foregroundColor(.gray)
                    .multilineTextAlignment(.center)
            }
        case .working:
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(accent.opacity(0.15), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: CGFloat(progress))
                        .stroke(accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.2), value: progress)
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .frame(width: 120, height: 120)
                Text(currentFile)
                    .font(.footnote).foregroundColor(.gray)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(filesDone) / \(filesTotal) files")
                    .font(.subheadline.weight(.semibold)).foregroundColor(accent)
            }
        case .done:
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44)).foregroundColor(accent)
                Text("Extracted \(filesTotal) files")
                    .font(.headline).foregroundColor(.white)
                Text("\(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)) saved to Unbox/\(isoName)")
                    .font(.footnote).foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                Button("Open in Files") { openInFiles() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(accent)
                    .padding(.top, 4)
            }
        case .failed(let message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40)).foregroundColor(.orange)
                Text("Couldn't extract")
                    .font(.headline).foregroundColor(.white)
                Text(message)
                    .font(.footnote).foregroundColor(.gray)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var card: some View {
        cardContent
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(accent.opacity(0.25), lineWidth: 1)
            )
    }

    private var chooseButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            picking = true
        } label: {
            Text(busy ? "Extracting…" : "Choose ISO")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(accent.opacity(busy ? 0.4 : 1))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .disabled(busy)
    }

    // MARK: - Actions

    private func openInFiles() {
        guard let encoded = outputPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "shareddocuments://" + encoded) else { return }
        UIApplication.shared.open(url)
    }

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

    private func run(_ url: URL) {
        phase = .working
        progress = 0; filesDone = 0; filesTotal = 0; currentFile = "Reading…"
        isoName = url.deletingPathExtension().lastPathComponent

        DispatchQueue.global(qos: .userInitiated).async {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            var tempISO: URL?
            defer { if let t = tempISO { try? FileManager.default.removeItem(at: t) } }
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
                    let nm = baseName
                    DispatchQueue.main.async {
                        isoName = nm
                        currentFile = "Unzipping \(shown)…"
                        progress = 0
                    }
                    try zip.extract(entry, to: tmp) { f in
                        DispatchQueue.main.async { progress = f }
                    }
                    isoURL = tmp
                    DispatchQueue.main.async { progress = 0; currentFile = "Reading ISO…" }
                }

                let reader = try XisoReader(url: isoURL)
                let entries = try reader.listAll()
                let files = entries.filter { !$0.isDir }
                let bytes = files.reduce(UInt64(0)) { $0 + UInt64($1.size) }
                let total = max(bytes, 1)

                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let dest = docs.appendingPathComponent(baseName)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

                DispatchQueue.main.async {
                    filesTotal = files.count
                    totalBytes = bytes
                }

                var done: UInt64 = 0
                var count = 0
                for e in entries {
                    let target = dest.appendingPathComponent(e.path)
                    if e.isDir {
                        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                        continue
                    }
                    let name = (e.path as NSString).lastPathComponent
                    DispatchQueue.main.async { currentFile = name }
                    try reader.copyFile(e, to: target) { n in
                        done += n
                        let p = Double(done) / Double(total)
                        DispatchQueue.main.async { progress = p }
                    }
                    count += 1
                    let c = count
                    DispatchQueue.main.async { filesDone = c }
                }

                DispatchQueue.main.async {
                    outputPath = dest.path
                    progress = 1
                    phase = .done
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                DispatchQueue.main.async {
                    phase = .failed(error.localizedDescription)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}
