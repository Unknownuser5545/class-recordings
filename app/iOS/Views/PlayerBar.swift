import SwiftUI

/// Player pinned to the bottom, same controls as the site:
/// previous, back 10, play/pause, forward 10, next. Plus a speed button.
struct PlayerBar: View {
    @EnvironmentObject var player: Player
    @State private var dragging = false
    @State private var dragValue: Double = 0
    // Swipe down to close: follows the finger 1:1, then decides from where the finger was heading.
    @State private var pull: CGFloat = 0
    @State private var barHeight: CGFloat = 200
    @State private var pastLine = false

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Theme.muted.opacity(0.5)).frame(width: 36, height: 5)
                .padding(.top, -6).padding(.bottom, 8)
                .accessibilityHidden(true)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                        .contentTransition(.numericText(value: Double(player.index)))
                        .animation(.smooth, value: player.index)
                    Text(player.status ?? (player.current.map { Fmt.date($0.date) } ?? ""))
                        .font(.system(size: 13)).lineLimit(2)
                        .foregroundStyle(player.status?.hasPrefix("Couldn't") == true ? Theme.danger : Theme.muted)
                    if player.canRetry {
                        Button {
                            Haptics.press(0.7)
                            player.retry()
                        } label: {
                            Label("Try again", systemImage: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                        .transition(.opacity)
                    }
                }
                Spacer()
                Menu {
                    ForEach(Player.speeds, id: \.self) { s in
                        Button { player.speed = s } label: {
                            if s == player.speed { Label(speedLabel(s), systemImage: "checkmark") } else { Text(speedLabel(s)) }
                        }
                    }
                } label: {
                    Text(speedLabel(player.speed))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(player.speed == 1 ? Theme.text : Theme.accent)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())     // 44 pt to tap, same look
                        .padding(.vertical, -6)
                }
                .accessibilityLabel("Playback speed")

                Button {
                    Haptics.playerOut()
                    withAnimation(.smooth(duration: 0.35)) { player.stop() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .padding(-6)                                        // 44 pt to tap, same spacing
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
                .accessibilityLabel("Close player")
                .accessibilityHint("Stops the recording. Your place is saved.")
            }

            HStack(spacing: 10) {
                Text(Fmt.time(dragging ? dragValue : player.time))
                    .frame(minWidth: 52, alignment: .leading)
                Slider(value: Binding(
                    get: { dragging ? dragValue : min(player.time, max(player.duration, 1)) },
                    set: { dragValue = $0 }),
                       in: 0...max(player.duration, 1)) { editing in
                    if editing { dragValue = player.time; dragging = true }
                    else { player.seek(to: dragValue); dragging = false }
                }
                .tint(Theme.accent)
                Text(Fmt.time(player.duration)).frame(minWidth: 52, alignment: .trailing)
            }
            .font(.system(size: 13).monospacedDigit())
            .foregroundStyle(Theme.muted)
            .padding(.top, 4)

            HStack {
                ctl("backward.end.fill", "Previous session", size: 24) { player.go(-1) }
                    .disabled(!player.hasNeighbour(-1))
                Spacer()
                ctl("gobackward.10", "Back 10 seconds", size: 28) { player.skip(-player.step) }
                Spacer()
                Button { Haptics.press(0.8); player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28))
                        .contentTransition(.symbolEffect(.replace))
                        .opticallyCentred(play: !player.isPlaying, size: 28)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(Theme.fill)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Spacer()
                ctl("goforward.10", "Forward 10 seconds", size: 28) { player.skip(player.step) }
                Spacer()
                ctl("forward.end.fill", "Next session", size: 24) { player.go(1) }
                    .disabled(!player.hasNeighbour(1))
            }
            .padding(.top, 2)
        }
        .animation(.easeInOut(duration: 0.25), value: player.canRetry)
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.horizontal, 10).padding(.bottom, 4)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
        .offset(y: pull)
        .gesture(closeDrag)                     // the scrubber and buttons keep their own touches
        .onAppear { Haptics.playerIn() }                                 // bar lands
        .onChange(of: player.index) { _, _ in Haptics.roll() }           // session number rolls
    }

    /// Where the bar would end up if the finger kept going: offset + 0.3 s of its speed.
    private func projected(_ v: DragGesture.Value) -> CGFloat {
        max(0, v.translation.height) + 0.3 * max(0, v.velocity.height)
    }
    private var closeLine: CGFloat { barHeight * 0.55 }

    private var closeDrag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                guard v.translation.height > abs(v.translation.width) || pull > 0 else { return }
                pull = max(0, v.translation.height)        // 1:1, no resistance, never above its spot
                let past = projected(v) > closeLine
                if past != pastLine { pastLine = past; if past { Haptics.press(0.55) } }
            }
            .onEnded { v in
                pastLine = false
                if pull > 0 && projected(v) > closeLine {
                    Haptics.playerOut()
                    withAnimation(.smooth(duration: 0.3)) { pull = barHeight + 40 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                        player.stop()
                        pull = 0
                    }
                } else {
                    withAnimation(.spring(duration: 0.45, bounce: 0.25)) { pull = 0 }
                }
            }
    }

    private var title: String {
        guard let s = player.current, let sub = player.currentSubject else { return "" }
        return "\(sub.name) · Session \(s.n)"
    }

    private func speedLabel(_ s: Float) -> String {
        s == Float(Int(s)) ? "\(Int(s))x" : String(format: "%gx", s)
    }

    private func ctl(_ icon: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button { Haptics.press(0.6); action() } label: {
            Image(systemName: icon).font(.system(size: size)).frame(width: 52, height: 52).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .accessibilityLabel(label)
    }
}
