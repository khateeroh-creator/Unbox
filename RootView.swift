import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home, tools, settings, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Unbox"
        case .tools: return "Tools"
        case .settings: return "Settings"
        case .about: return "About"
        }
    }
    var icon: String {
        switch self {
        case .home: return "opticaldisc"
        case .tools: return "wrench.and.screwdriver.fill"
        case .settings: return "gearshape.fill"
        case .about: return "info.circle.fill"
        }
    }
}

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    Haptics.soft()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { selection = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(selection == tab ? accent : Color.gray)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(selection == tab ? accent.opacity(0.18) : Color.clear))
                }
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.4), radius: 16, x: 0, y: 6)
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }
}

struct RootView: View {
    @EnvironmentObject var music: MusicPlayer
    @AppStorage("accentIndex") private var accentIndex = 0
    @State private var tab: AppTab = .home
    @State private var showIntro: Bool

    init() {
        let on = UserDefaults.standard.object(forKey: "introOnLaunch") as? Bool ?? true
        _showIntro = State(initialValue: on)
    }

    var body: some View {
        ZStack {
            ZStack {
                UBackground()
                Group {
                    switch tab {
                    case .home: HomeView()
                    case .tools: ToolsView()
                    case .settings: SettingsView()
                    case .about: AboutView()
                    }
                }
                .transition(.opacity)
            }
            .safeAreaInset(edge: .bottom) {
                FloatingTabBar(selection: $tab)
            }

            if showIntro {
                IntroView(music: music) {
                    showIntro = false
                    music.begin()
                }
                .zIndex(1)
            }
        }
        .environment(\.accent, Theme.color(accentIndex))
        .preferredColorScheme(.dark)
        .onAppear {
            if !showIntro { music.begin() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .replayIntro)) { _ in
            showIntro = true
        }
    }
}
