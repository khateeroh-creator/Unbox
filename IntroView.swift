import SwiftUI

private let introGreen = Color(red: 0.42, green: 0.93, blue: 0.58)

/// Splash screen: spinning disc, expanding rings, letters popping in, with a short sound.
struct IntroView: View {
    let music: MusicPlayer
    let onFinish: () -> Void

    @State private var go = false
    @State private var spin = 0.0
    @State private var discScale: CGFloat = 0.3
    @State private var discOpacity = 0.0
    @State private var ringPhase = [0, 0, 0]
    @State private var fade = 1.0
    @State private var finished = false
    private let letters = Array("UNBOX")

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.01, green: 0.07, blue: 0.03), .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 30) {
                ZStack {
                    Circle()
                        .fill(introGreen.opacity(0.28))
                        .frame(width: 170, height: 170)
                        .blur(radius: 32)
                        .scaleEffect(go ? 1.25 : 0.2)
                        .opacity(go ? 1 : 0)
                        .animation(.easeOut(duration: 1.3).delay(0.5), value: go)

                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .stroke(introGreen, lineWidth: 2)
                            .frame(width: 120, height: 120)
                            .scaleEffect(ringPhase[i] == 2 ? 2.8 : 0.5)
                            .opacity(ringPhase[i] == 1 ? 0.8 : 0)
                    }

                    Image(systemName: "opticaldisc")
                        .font(.system(size: 96, weight: .semibold))
                        .foregroundColor(introGreen)
                        .rotationEffect(.degrees(spin))
                        .scaleEffect(discScale)
                        .opacity(discOpacity)
                        .shadow(color: introGreen.opacity(0.8), radius: 18)
                }
                .frame(height: 230)

                HStack(spacing: 6) {
                    ForEach(letters.indices, id: \.self) { i in
                        Text(String(letters[i]))
                            .font(.system(size: 46, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .opacity(go ? 1 : 0)
                            .offset(y: go ? 0 : 16)
                            .scaleEffect(go ? 1 : 0.7)
                            .animation(.spring(response: 0.5, dampingFraction: 0.6)
                                        .delay(0.9 + Double(i) * 0.09), value: go)
                    }
                }

                Text("Xbox ISO toolkit")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(introGreen.opacity(0.9))
                    .opacity(go ? 1 : 0)
                    .animation(.easeIn(duration: 0.6).delay(1.8), value: go)
            }
        }
        .opacity(fade)
        .contentShape(Rectangle())
        .onTapGesture { finish(skipped: true) }
        .onAppear { begin() }
    }

    private func begin() {
        music.playIntro()
        withAnimation(.spring(response: 0.9, dampingFraction: 0.55)) {
            discScale = 1
            discOpacity = 1
        }
        withAnimation(.easeOut(duration: 1.6)) { spin = 360 }
        go = true

        for i in 0..<3 {
            let start = 0.75 + Double(i) * 0.28
            DispatchQueue.main.asyncAfter(deadline: .now() + start) {
                withAnimation(.easeOut(duration: 0.12)) { ringPhase[i] = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.14) {
                withAnimation(.easeOut(duration: 1.7)) { ringPhase[i] = 2 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) { finish(skipped: false) }
    }

    private func finish(skipped: Bool) {
        guard !finished else { return }
        finished = true
        if skipped { music.stopIntro() }
        withAnimation(.easeInOut(duration: 0.5)) { fade = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onFinish() }
    }
}
