import SwiftUI

struct AboutView: View {
    @Environment(\.accent) private var accent
    @State private var showShare = false
    @State private var glow = false

    private let features: [(String, String)] = [
        ("square.and.arrow.down", "Extract Xbox & Xbox 360 ISOs, even straight from a zip"),
        ("archivebox", "Convert ISOs to compressed ZAR archives for Xenia Canary"),
        ("shippingbox", "Open STFS packages: title updates, DLC and saves"),
        ("number", "Hash, hex-view, identify and patch your files"),
        ("scissors", "Split, join and unzip big files"),
        ("tray.full", "Manage everything in a built-in library"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.25))
                            .frame(width: 130, height: 130)
                            .blur(radius: glow ? 26 : 14)
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 60, weight: .semibold))
                            .foregroundColor(accent)
                    }
                    .frame(height: 120)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { glow = true }
                    }
                    Text("Unbox")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text("Version \(AppInfo.version)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accent)
                }
                .padding(.top, 8)

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What is Unbox?")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("Unbox is a small toolbox for Xbox and Xbox 360 game files that runs entirely on your iPhone. It unpacks ISOs, converts them to ZAR archives, and ships a set of handy tools for everything around them. No PC, no cables, no accounts. Everything happens on your device.")
                            .font(.subheadline).foregroundColor(.gray)
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What it does")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        ForEach(0..<features.count, id: \.self) { i in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: features[i].0)
                                    .foregroundColor(accent)
                                    .frame(width: 26)
                                Text(features[i].1)
                                    .font(.subheadline).foregroundColor(.white)
                            }
                        }
                    }
                }

                VStack(spacing: 12) {
                    Link(destination: AppInfo.githubURL) {
                        linkRow(icon: "chevron.left.forwardslash.chevron.right",
                                title: "Unbox on GitHub",
                                subtitle: "Source code, releases and updates")
                    }
                    Link(destination: AppInfo.releasesURL) {
                        linkRow(icon: "arrow.down.circle", title: "Check for updates",
                                subtitle: "Download the latest release")
                    }
                    Link(destination: AppInfo.issuesURL) {
                        linkRow(icon: "ladybug", title: "Report a bug",
                                subtitle: "Tell me what broke")
                    }
                    Button {
                        Haptics.tap()
                        showShare = true
                    } label: {
                        linkRow(icon: "square.and.arrow.up", title: "Share Unbox",
                                subtitle: "Send the GitHub page to a friend")
                    }
                }

                Card {
                    Text("Unbox is meant for backups of games you own. It is not affiliated with or endorsed by Microsoft. Xbox and Xbox 360 are trademarks of Microsoft.")
                        .font(.caption).foregroundColor(.gray)
                }

                Text("Made with care")
                    .font(.caption)
                    .foregroundColor(.gray.opacity(0.7))
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [AppInfo.githubURL])
        }
    }

    private func linkRow(icon: String, title: String, subtitle: String) -> some View {
        Card {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                    Text(subtitle).font(.caption).foregroundColor(.gray)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.gray)
            }
        }
    }
}
