import Foundation
import AVFoundation

final class MusicPlayer: ObservableObject {
    @Published var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "musicOn")
            apply()
        }
    }
    @Published var volume: Double {
        didSet {
            UserDefaults.standard.set(volume, forKey: "musicVolume")
            player?.volume = Float(volume)
        }
    }

    private var player: AVAudioPlayer?
    private var intro: AVAudioPlayer?
    private var started = false

    init() {
        isOn = UserDefaults.standard.object(forKey: "musicOn") as? Bool ?? true
        volume = UserDefaults.standard.object(forKey: "musicVolume") as? Double ?? 0.35
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if let url = Bundle.main.url(forResource: "music", withExtension: "wav") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1
            player?.volume = Float(volume)
            player?.prepareToPlay()
        }
        if let url = Bundle.main.url(forResource: "intro", withExtension: "wav") {
            intro = try? AVAudioPlayer(contentsOf: url)
            intro?.volume = 0.85
            intro?.prepareToPlay()
        }
    }

    func playIntro() {
        let on = UserDefaults.standard.object(forKey: "introSound") as? Bool ?? true
        if isOn && on { intro?.currentTime = 0; intro?.play() }
    }

    func stopIntro() { intro?.stop() }

    /// Called when the intro ends: fades the background loop in.
    func begin() {
        started = true
        if isOn {
            player?.volume = 0
            player?.play()
            player?.setVolume(Float(volume), fadeDuration: 2.0)
        }
    }

    private func apply() {
        guard started else { return }
        if isOn { player?.play() } else { player?.pause() }
    }
}
