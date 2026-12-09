import SwiftUI

@main
struct UnboxApp: App {
    @StateObject private var engine = JobEngine()
    @StateObject private var music = MusicPlayer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .environmentObject(music)
        }
    }
}
