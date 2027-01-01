import SwiftUI

/// "Continue" at the top of the home screen: the last recording you played and where you stopped.
/// Tap it (or its play button) to carry on from that spot in the player below.
struct ContinueCard: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var lib: Library

    var body: some View {
        if let last = player.last {
            let sub = last.subject, i = last.index
            let s = sub.sessions[i]
            let isThis = player.isCurrent(s)
            let playing = isThis && player.isPlaying
            let t = isThis ? player.time : player.savedTime(s)
            let d = isThis && player.duration > 0 ? player.duration : lib.duration(s)
            Button {
                Haptics.press(0.8)
                if isThis { player.toggle() } else { player.play(subject: sub.id, index: i) }
            } label: {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(playing ? "Now playing" : "Continue")
                            .font(.system(size: 13, weight: .semibold)).textCase(.uppercase).kerning(0.4)
                            .foregroundStyle(Theme.accent)
                            .contentTransition(.opacity)
                        Text("\(sub.name) · Session \(s.n)")
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                        Text(Fmt.date(s.date))
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        if d > 0 {
                            ProgressView(value: min(t, d), total: d)
                                .tint(Theme.accent)
                                .padding(.top, 6)
                            Text(t > 5 ? "\(Fmt.time(t)) of \(Fmt.time(d))" : "Start · \(Fmt.length(d))")
                                .font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 24))
                        .contentTransition(.symbolEffect(.replace))
                        .opticallyCentred(play: !playing, size: 24)
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Theme.fill))
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .card(highlighted: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(playing ? "Pause" : "Continue") \(sub.name), Session \(s.n)")
            .accessibilityValue(t > 5 ? "Stopped at \(Fmt.time(t))" : "")
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}
