import UIKit
import CoreHaptics

/// Haptics built with Core Haptics: each animation gets one shaped pattern that's scheduled
/// the moment the animation starts, so the hits stay locked to what's on screen.
/// The engine is started once at launch (no warm-up delay on the first touch) and plays
/// haptics only, so it never touches the audio session or a recording that's playing.
@MainActor
enum Haptics {
    /// One hit: when (seconds from now), how strong (0...1), how crisp (0 soft ... 1 sharp).
    struct Hit { var t: Double = 0; var i: Float; var s: Float }

    private static var engine: CHHapticEngine?
    private static var buildUp: CHHapticAdvancedPatternPlayer?
    private static var lastAt: [String: Date] = [:]
    private static let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    static func start() {
        guard supported else { return }
        if let engine { try? engine.start(); return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = false
            e.resetHandler = { Task { @MainActor in try? engine?.start() } }
            e.stoppedHandler = { _ in Task { @MainActor in try? engine?.start() } }
            try e.start()
            engine = e
        } catch { engine = nil }
    }

    // MARK: Shaped patterns, one per animation

    /// Plain press: crisp, short.
    static func press(_ i: Float = 0.75) { play([Hit(i: i, s: 0.7)]) }

    /// Something heavy settles: a firm, soft-edged hit with a short fading tail.
    static func land(at t: Double = 0, _ i: Float = 0.95) {
        play([Hit(t: t, i: i, s: 0.25)], tail: (t, 0.12, i * 0.35))
    }

    /// Switch: soft lift as the knob stretches, crisp click as it lands (matches the spring).
    static func toggle() { play([Hit(t: 0, i: 0.45, s: 0.3), Hit(t: 0.17, i: 1, s: 0.75)]) }

    /// Download finished: ring closes (soft), tick lands (crisp). Same timing as the drawing.
    static func tick() {
        throttled("tick", 0.6) { play([Hit(t: 0.3, i: 0.55, s: 0.35), Hit(t: 0.55, i: 0.95, s: 0.8)]) }
    }

    /// Player slides up and lands.
    static func playerIn() { land(at: 0.26, 0.9) }
    /// Close tapped: crisp press now, soft settle as the bar finishes sliding away.
    static func playerOut() { play([Hit(i: 0.8, s: 0.75), Hit(t: 0.3, i: 0.5, s: 0.2)]) }

    /// Button turns into a progress bar (or back): press, then it settles as the morph ends.
    static func morph() { play([Hit(i: 0.85, s: 0.7), Hit(t: 0.36, i: 0.7, s: 0.25)], tail: (0.36, 0.1, 0.25)) }

    /// Search opens: soft start, light click as the field finishes growing.
    static func expand() { play([Hit(i: 0.5, s: 0.3), Hit(t: 0.24, i: 0.6, s: 0.7)]) }

    /// Numbers roll: a single light, crisp tick.
    static func roll() { throttled("roll", 1.0) { play([Hit(i: 0.45, s: 0.85)]) } }

    /// All done: two clean rising hits.
    static func success() { play([Hit(i: 0.7, s: 0.4), Hit(t: 0.11, i: 1, s: 0.7)]) }

    // MARK: Hold to confirm

    /// Smooth rumble that rises with the fill, with ticks that speed up. Stops the moment you let go.
    static func startBuildUp(duration: Double) {
        guard let engine else { return }
        stopBuildUp()
        var events: [CHHapticEvent] = [
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: 1), .init(parameterID: .hapticSharpness, value: 0.2),
            ], relativeTime: 0, duration: duration)
        ]
        // Ticks get closer together and stronger as the bar fills.
        var t = 0.0, k = 0
        while t < duration - 0.05 {
            let f = Float(t / duration)
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.3 + 0.6 * f), .init(parameterID: .hapticSharpness, value: 0.5 + 0.4 * f),
            ], relativeTime: t))
            t += 0.16 - 0.1 * Double(f); k += 1
        }
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.08), .init(relativeTime: duration * 0.7, value: 0.45),
            .init(relativeTime: duration, value: 0.75),
        ], relativeTime: 0)
        do {
            let p = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: events, parameterCurves: [curve]))
            try p.start(atTime: CHHapticTimeImmediate)
            buildUp = p
        } catch {}
    }

    /// Let go early: rumble stops, a soft bump as it drains back.
    static func cancelBuildUp() { stopBuildUp(); play([Hit(i: 0.4, s: 0.2)]) }

    /// Held all the way: one clean, heavy landing, then a crisp confirm.
    static func completeBuildUp() {
        stopBuildUp()
        play([Hit(i: 1, s: 0.35), Hit(t: 0.09, i: 0.8, s: 0.85)], tail: (0, 0.14, 0.4))
    }

    private static func stopBuildUp() {
        try? buildUp?.stop(atTime: CHHapticTimeImmediate)
        buildUp = nil
    }

    // MARK: Helpers

    /// Runs `body` at most once per `interval` for a key, so a big Download all never buzzes nonstop.
    static func throttled(_ key: String, _ interval: TimeInterval, _ body: () -> Void) {
        let now = Date()
        if let t = lastAt[key], now.timeIntervalSince(t) < interval { return }
        lastAt[key] = now
        body()
    }

    private static func play(_ hits: [Hit], tail: (t: Double, length: Double, i: Float)? = nil) {
        guard let engine else { return }
        var events = hits.map {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: $0.i), .init(parameterID: .hapticSharpness, value: $0.s),
            ], relativeTime: $0.t)
        }
        var curves: [CHHapticParameterCurve] = []
        if let tail {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: tail.i), .init(parameterID: .hapticSharpness, value: 0.1),
            ], relativeTime: tail.t, duration: tail.length))
            curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: tail.t, value: 1), .init(relativeTime: tail.t + tail.length, value: 0),
            ], relativeTime: 0))
        }
        do {
            let p = try engine.makePlayer(with: CHHapticPattern(events: events, parameterCurves: curves))
            try p.start(atTime: CHHapticTimeImmediate)
        } catch {}
    }
}
