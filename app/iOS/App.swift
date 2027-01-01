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
        NewTag.start()
        _ = BookStore.shared
        Downloader.shared.wake()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .task {
                    player.restoreLast()            // last recording waits in the player, paused where you stopped
                    await library.refresh()
                    player.restoreLast()
                    await Downloader.shared.syncStates()
                }
                .onChange(of: phase) { _, p in
                    if p == .active { Haptics.start(); Task { await library.refresh() } }
                    if p == .background { UndoCenter.shared.commitNow() }   // the app may be closed: finish removals
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var theme = ThemeStore.shared
    @State private var showSettings = false
    @State private var whatsNew: [ChangeLog.Entry] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .tint(Theme.accent)
            .id(theme.palette.id)               // redraw every screen in the new colours
            .animation(.easeInOut(duration: 0.35), value: theme.palette.id)
            // Outside the redraw, so Settings stays open while you pick colours.
            .sheet(isPresented: $showSettings) { SettingsView() }
            .overlay {
                if !whatsNew.isEmpty {
                    ChangeLogPopup(entries: whatsNew) {
                        ChangeLog.markSeen()
                        withAnimation(.spring(duration: 0.3, bounce: 0)) { whatsNew = [] }
                    }
                }
            }
            .onAppear {
                let unseen = ChangeLog.unseen
                guard !unseen.isEmpty else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    withAnimation(.spring(duration: 0.4, bounce: 0.25)) { whatsNew = unseen }
                }
            }
    }

    private var content: some View {
        NavigationStack {
            HomeView(showSettings: $showSettings)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                UndoBar()
                if player.current != nil {
                    PlayerBar().transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: player.current != nil)
    }
}
