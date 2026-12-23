import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Downloader.shared.backgroundCompletion = completionHandler
        Downloader.shared.wake()
    }
}

@main
struct ZainabRecordingsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var library = Library.shared
    @StateObject private var player = Player.shared
    @Environment(\.scenePhase) private var phase

    init() {
        Haptics.start()
        Downloader.shared.wake()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task { await library.refresh(); await Downloader.shared.syncStates() }
                .onChange(of: phase) { _, p in
                    if p == .active { Haptics.start(); Task { await library.refresh() } }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var player: Player
    var body: some View {
        NavigationStack {
            HomeView()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.current != nil {
                PlayerBar().transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: player.current != nil)
    }
}
