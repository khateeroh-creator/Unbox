import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var music: MusicPlayer
    @EnvironmentObject var engine: JobEngine
    @Environment(\.accent) private var accent

    @AppStorage("accentIndex") private var accentIndex = 0
    @AppStorage("skipSysUpdate") private var skipSysUpdate = true
    @AppStorage("zstdLevel") private var zstdLevel = 6
    @AppStorage("haptics") private var haptics = true
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("introSound") private var introSound = true
    @AppStorage("introOnLaunch") private var introOnLaunch = true
    @AppStorage("saveHistory") private var saveHistory = true

    @State private var cacheText = ""
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Settings")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)

                section("Appearance") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Accent color").font(.subheadline).foregroundColor(.white)
                        HStack(spacing: 12) {
                            ForEach(0..<Theme.choices.count, id: \.self) { i in
                                Button {
                                    Haptics.soft()
                                    withAnimation { accentIndex = i }
                                } label: {
                                    Circle()
                                        .fill(Theme.choices[i].color)
                                        .frame(width: 36, height: 36)
                                        .overlay(
                                            Circle().stroke(Color.white, lineWidth: accentIndex == i ? 3 : 0)
                                        )
                                }
                            }
                        }
                        Text(Theme.choices[min(max(accentIndex, 0), Theme.choices.count - 1)].name)
                            .font(.caption).foregroundColor(.gray)
                    }
                }

                section("Sound") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Background music", isOn: $music.isOn)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Music volume").font(.footnote).foregroundColor(.gray)
                            Slider(value: $music.volume, in: 0...1)
                        }
                        Toggle("Intro sound", isOn: $introSound)
                        Toggle("Play intro on launch", isOn: $introOnLaunch)
                        Button {
                            Haptics.tap()
                            NotificationCenter.default.post(name: .replayIntro, object: nil)
                        } label: {
                            Label("Replay intro", systemImage: "play.circle.fill")
                                .foregroundColor(accent)
                        }
                    }
                }

                section("Conversion") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Skip $SystemUpdate in ZAR files", isOn: $skipSysUpdate)
                        Stepper(value: $zstdLevel, in: 1...19) {
                            Text("ZAR compression level: \(zstdLevel)")
                        }
                        Text("6 is the recommended level. Higher levels are much slower on a phone for only a few percent smaller files.")
                            .font(.caption).foregroundColor(.gray)
                    }
                }

                section("General") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Haptic feedback", isOn: $haptics)
                        Toggle("Keep screen awake while working", isOn: $keepAwake)
                        Toggle("Save recent activity", isOn: $saveHistory)
                        Button {
                            engine.clearHistory()
                            Haptics.tap()
                        } label: {
                            Label("Clear recent activity", systemImage: "trash")
                                .foregroundColor(accent)
                        }
                    }
                }

                section("Storage") {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            openInFiles(AppInfo.documents.path)
                        } label: {
                            Label("Open Unbox folder in Files", systemImage: "folder")
                                .foregroundColor(accent)
                        }
                        Button {
                            clearCache()
                        } label: {
                            Label("Clear temporary files" + (cacheText.isEmpty ? "" : " (\(cacheText))"),
                                  systemImage: "wind")
                                .foregroundColor(accent)
                        }
                    }
                }

                section("Reset") {
                    Button {
                        confirmReset = true
                    } label: {
                        Label("Reset all settings", systemImage: "arrow.counterclockwise")
                            .foregroundColor(.orange)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .onAppear { refreshCache() }
        .alert("Reset all settings?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { resetSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your files are not touched.")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(.gray)
                .padding(.leading, 6)
            Card {
                content()
                    .tint(accent)
                    .foregroundColor(.white)
            }
        }
    }

    private func cacheSize() -> UInt64 {
        let tmp = FileManager.default.temporaryDirectory
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: tmp, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: UInt64 = 0
        for u in items {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey])
            total += UInt64(v?.fileSize ?? 0)
        }
        return total
    }

    private func refreshCache() {
        DispatchQueue.global(qos: .utility).async {
            let size = cacheSize()
            DispatchQueue.main.async { cacheText = formatBytes(size) }
        }
    }

    private func clearCache() {
        let tmp = FileManager.default.temporaryDirectory
        if let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for u in items { try? FileManager.default.removeItem(at: u) }
        }
        Haptics.success()
        refreshCache()
    }

    private func resetSettings() {
        let keys = ["accentIndex", "skipSysUpdate", "zstdLevel", "haptics", "keepAwake",
                    "introSound", "introOnLaunch", "saveHistory", "musicOn", "musicVolume"]
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        accentIndex = 0; skipSysUpdate = true; zstdLevel = 6; haptics = true
        keepAwake = true; introSound = true; introOnLaunch = true; saveHistory = true
        music.isOn = true; music.volume = 0.35
        Haptics.success()
    }
}
