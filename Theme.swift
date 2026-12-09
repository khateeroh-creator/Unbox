import SwiftUI
import UIKit

struct AccentChoice {
    let name: String
    let color: Color
}

enum Theme {
    static let choices: [AccentChoice] = [
        AccentChoice(name: "Mint", color: Color(red: 0.42, green: 0.93, blue: 0.58)),
        AccentChoice(name: "Sky", color: Color(red: 0.36, green: 0.68, blue: 1.0)),
        AccentChoice(name: "Violet", color: Color(red: 0.70, green: 0.52, blue: 1.0)),
        AccentChoice(name: "Sunset", color: Color(red: 1.0, green: 0.62, blue: 0.30)),
        AccentChoice(name: "Rose", color: Color(red: 1.0, green: 0.44, blue: 0.62)),
        AccentChoice(name: "Ice", color: Color(red: 0.55, green: 0.93, blue: 0.95)),
    ]
    static func color(_ i: Int) -> Color {
        choices[min(max(i, 0), choices.count - 1)].color
    }
}

private struct AccentKey: EnvironmentKey {
    static let defaultValue = Theme.choices[0].color
}

extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

// MARK: - Background

struct UBackground: View {
    @Environment(\.accent) private var accent
    @State private var drift = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.06, blue: 0.04), .black],
                           startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(accent.opacity(0.16))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: drift ? -90 : 80, y: drift ? -240 : -170)
            Circle()
                .fill(accent.opacity(0.10))
                .frame(width: 260, height: 260)
                .blur(radius: 80)
                .offset(x: drift ? 120 : -60, y: drift ? 260 : 200)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

// MARK: - Components

struct Card<Content: View>: View {
    @Environment(\.accent) private var accent
    let content: Content

    init(@ViewBuilder _ content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(accent.opacity(0.22), lineWidth: 1))
    }
}

struct ActionButton: View {
    @Environment(\.accent) private var accent
    let title: String
    var icon: String? = nil
    var filled: Bool = true
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            HStack(spacing: 8) {
                if let icon = icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundColor(filled ? Color.black : accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(filled ? accent : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(accent.opacity(0.8), lineWidth: filled ? 0 : 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(disabled ? 0.4 : 1)
        }
        .disabled(disabled)
    }
}

struct ProgressRing: View {
    @Environment(\.accent) private var accent
    let progress: Double
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            Circle().stroke(accent.opacity(0.15), lineWidth: 10)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0), 1)))
                .stroke(accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: progress)
            Text("\(Int(min(max(progress, 0), 1) * 100))%")
                .font(.system(size: size * 0.23, weight: .bold, design: .rounded))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

struct InfoList: View {
    let rows: [InfoRow]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.key.uppercased())
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(.gray)
                        Text(row.value)
                            .font(.system(size: 15, design: .rounded))
                            .foregroundColor(.white)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }
}

struct TaskStatus: View {
    @ObservedObject var task: ToolTask

    var body: some View {
        if task.busy {
            Card {
                VStack(spacing: 12) {
                    HStack { Spacer(); ProgressRing(progress: task.progress, size: 96); Spacer() }
                    if !task.message.isEmpty {
                        Text(task.message)
                            .font(.footnote).foregroundColor(.gray)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
        } else if let r = task.result {
            Card {
                Label(r, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
            }
        } else if let e = task.error {
            Card {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 15, design: .rounded))
                    .foregroundColor(.orange)
            }
        }
    }
}

struct ToolPage<Content: View>: View {
    @Environment(\.accent) private var accent
    let title: String
    let subtitle: String
    let icon: String
    let content: Content

    init(title: String, subtitle: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Card {
                    HStack(spacing: 14) {
                        Image(systemName: icon)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundColor(accent)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(accent.opacity(0.16)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).font(.headline).foregroundColor(.white)
                            Text(subtitle).font(.footnote).foregroundColor(.gray)
                        }
                    }
                }
                content
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(UBackground())
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(title)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
