import UIKit

/// Firm haptics timed to the animations. Feedback generators don't touch the audio session,
/// so they never interrupt a recording that's playing.
@MainActor
enum Haptics {
    private static let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let noteGen = UINotificationFeedbackGenerator()
    private static var lastAt: [String: Date] = [:]

    /// Big landing hit (player arrives, morph finishes, hold completes).
    static func thud(_ intensity: CGFloat = 1) { heavyGen.impactOccurred(intensity: intensity) }
    /// Sharp click (toggle lands, tick closes, button press).
    static func click(_ intensity: CGFloat = 1) { rigidGen.impactOccurred(intensity: intensity) }
    /// Softer bump (search opens, stretch starts).
    static func bump(_ intensity: CGFloat = 0.9) { mediumGen.impactOccurred(intensity: intensity) }
    static func success() { noteGen.notificationOccurred(.success) }

    /// Runs `body` at most once per `interval` for a given key, so many things finishing
    /// at once (a big Download all) never turns into constant buzzing.
    static func throttled(_ key: String, _ interval: TimeInterval = 0.6, _ body: () -> Void) {
        let now = Date()
        if let t = lastAt[key], now.timeIntervalSince(t) < interval { return }
        lastAt[key] = now
        body()
    }

    static func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { body() } }
    }
}
