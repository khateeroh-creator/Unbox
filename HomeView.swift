import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var engine: JobEngine
    @EnvironmentObject var music: MusicPlayer
    @Environment(\.accent) private var accent
    @State private var picking = false
    @State private var mode: Mode = .extract
    @State private var glow = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                statusCard
                buttons
                recent
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                engine.run(urls: urls, mode: mode)
            }
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.22))
                    .frame(width: 140, height: 140)
                    .blur(radius: glow ? 28 : 16)
                Image(systemName: "opticaldisc")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundColor(accent)
            }
            .frame(height: 130)
            .onAppear {
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { glow = true }
            }
            Text("Unbox")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("Extract or convert Xbox & Xbox 360 ISOs")
                .font(.subheadline)
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button {
                Haptics.soft()
                music.isOn.toggle()
            } label: {
                Image(systemName: music.isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
        }
    }

    @ViewBuilder
    private var statusCard: some View {
        Card {
            switch engine.phase {
            case .idle:
                VStack(spacing: 8) {
                    Text("Pick an ISO to get started")
                        .font(.headline).foregroundColor(.white)
                    Text("Zips with an ISO inside work too, and you can pick several files at once. Everything is saved in the Files app under On My iPhone → Unbox.")
                        .font(.footnote).foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            case .working:
                VStack(spacing: 12) {
                    ProgressRing(progress: engine.progress)
                    if !engine.queueText.isEmpty {
                        Text(engine.queueText)
                            .font(.footnote.weight(.semibold)).foregroundColor(accent)
                    }
                    Text(engine.stage.isEmpty ? engine.currentFile : "\(engine.stage): \(engine.currentFile)")
                        .font(.footnote).foregroundColor(.gray)
                        .lineLimit(1).truncationMode(.middle)
                    if engine.filesTotal > 0 {
                        Text("\(engine.filesDone) / \(engine.filesTotal) files")
                            .font(.subheadline.weight(.semibold)).foregroundColor(accent)
                    }
                }
                .frame(maxWidth: .infinity)
            case .done:
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 44)).foregroundColor(accent)
                    Text(engine.doneTitle)
                        .font(.headline).foregroundColor(.white)
                    Text(engine.doneDetail)
                        .font(.footnote).foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                    Button("Open in Files") { openInFiles(engine.outputPath) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accent)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            case .failed(let message):
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40)).foregroundColor(.orange)
                    Text("Something went wrong")
                        .font(.headline).foregroundColor(.white)
                    Text(message)
                        .font(.footnote).foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            ActionButton(title: engine.busy ? "Working…" : "Extract ISO",
                         icon: "square.and.arrow.down",
                         disabled: engine.busy) {
                mode = .extract
                picking = true
            }
            ActionButton(title: "Convert to ZAR",
                         icon: "archivebox",
                         filled: false,
                         disabled: engine.busy) {
                mode = .zar
                picking = true
            }
        }
    }

    @ViewBuilder
    private var recent: some View {
        if !engine.history.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Recent")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Spacer()
                    Button("Clear") { engine.clearHistory() }
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(accent)
                }
                ForEach(engine.history.prefix(5)) { item in
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: item.kind == "zar" ? "archivebox.fill" : "folder.fill")
                                .foregroundColor(accent)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(item.detail)
                                    .font(.caption).foregroundColor(.gray)
                                    .lineLimit(2)
                                Text(item.date, style: .relative)
                                    .font(.caption2).foregroundColor(.gray.opacity(0.7))
                            }
                        }
                    }
                }
            }
        }
    }
}
