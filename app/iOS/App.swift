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
                .task { await library.refresh(); await Downloader.shared.syncStates() }
                .onChange(of: phase) { _, p in
                    if p == .active { Haptics.start(); Task { await library.refresh() } }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var theme = ThemeStore.shared
    @State private var showSettings = false

    var body: some View {
        content
            .tint(Theme.accent)
            .id(theme.palette.id)               // redraw every screen in the new colours
            .animation(.easeInOut(duration: 0.35), value: theme.palette.id)
            // Outside the redraw, so Settings stays open while you pick colours.
            .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var content: some View {
        NavigationStack {
            HomeView(showSettings: $showSettings)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.current != nil {
                PlayerBar().transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: player.current != nil)
    }
}
