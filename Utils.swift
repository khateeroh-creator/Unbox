import SwiftUI
import UIKit
import CryptoKit

// MARK: - Big-endian reads

extension Data {
    func b16(_ o: Int) -> Int {
        Int(self[startIndex + o]) << 8 | Int(self[startIndex + o + 1])
    }
    func b32(_ o: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in 0..<4 { v = (v << 8) | UInt32(self[startIndex + o + i]) }
        return v
    }
    func b64(_ o: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v = (v << 8) | UInt64(self[startIndex + o + i]) }
        return v
    }
}

// MARK: - Helpers

func formatBytes(_ n: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(min(n, UInt64(Int64.max))), countStyle: .file)
}

func safeName(_ s: String) -> String {
    let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
    let cleaned = s.components(separatedBy: bad).joined(separator: "_")
    return cleaned.isEmpty ? "output" : cleaned
}

func openInFiles(_ path: String) {
    guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
          let url = URL(string: "shareddocuments://" + encoded) else { return }
    UIApplication.shared.open(url)
}

enum AppInfo {
    static let githubURL = URL(string: "https://github.com/khateeroh-creator/Unbox")!
    static let issuesURL = URL(string: "https://github.com/khateeroh-creator/Unbox/issues")!
    static let releasesURL = URL(string: "https://github.com/khateeroh-creator/Unbox/releases")!
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.0"
    }
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}

extension Notification.Name {
    static let replayIntro = Notification.Name("unbox.replayIntro")
}

enum Haptics {
    private static var enabled: Bool {
        UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true
    }
    static func soft() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func tap() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func success() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func error() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

struct InfoRow: Identifiable {
    let id = UUID()
    let key: String
    let value: String
}

// MARK: - CRC32

struct CRC32 {
    private static let table: [UInt32] = (0..<256).map { (i: Int) -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }
    private var value: UInt32 = 0xFFFF_FFFF

    mutating func update(_ data: Data) {
        var v = value
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for b in raw { v = CRC32.table[Int((v ^ UInt32(b)) & 0xFF)] ^ (v >> 8) }
        }
        value = v
    }

    mutating func update(_ bytes: [UInt8]) {
        var v = value
        for b in bytes { v = CRC32.table[Int((v ^ UInt32(b)) & 0xFF)] ^ (v >> 8) }
        value = v
    }

    var result: UInt32 { value ^ 0xFFFF_FFFF }
}

// MARK: - Background task helper for tools

final class ToolTask: ObservableObject {
    @Published var busy = false
    @Published var progress = 0.0
    @Published var message = ""
    @Published var result: String?
    @Published var error: String?

    /// Runs `work` off the main thread. The returned string is shown as the result.
    func run(_ work: @escaping (ToolTask) throws -> String) {
        busy = true; progress = 0; message = ""; result = nil; error = nil
        Haptics.tap()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let r = try work(self)
                DispatchQueue.main.async {
                    self.result = r
                    self.progress = 1
                    self.busy = false
                    Haptics.success()
                }
            } catch {
                let text = error.localizedDescription
                DispatchQueue.main.async {
                    self.error = text
                    self.busy = false
                    Haptics.error()
                }
            }
        }
    }

    func report(_ p: Double, _ msg: String? = nil) {
        DispatchQueue.main.async {
            self.progress = min(max(p, 0), 1)
            if let m = msg { self.message = m }
        }
    }
}
