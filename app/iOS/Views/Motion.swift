import SwiftUI

/// Switch whose knob stretches while it slides and lands round.
struct SquashToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SquashToggle(configuration: configuration)
    }

    private struct SquashToggle: View {
        let configuration: ToggleStyleConfiguration
        @State private var stretch = false

        var body: some View {
            let on = configuration.isOn
            HStack {
                configuration.label
                Spacer(minLength: 12)
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule().fill(on ? Theme.fill : Theme.track)
                        .frame(width: 52, height: 32)
                    Capsule().fill(.white)
                        .frame(width: stretch ? 36 : 26, height: 26)
                        .padding(3)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                }
                .onTapGesture {
                    Haptics.bump(0.7)                                   // knob starts to stretch
                    Haptics.after(0.2) { Haptics.click(1) }              // knob lands round
                    withAnimation(.easeOut(duration: 0.12)) { stretch = true }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.68)) { configuration.isOn.toggle() }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6).delay(0.12)) { stretch = false }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityAction { configuration.isOn.toggle() }
        }
    }
}

/// Destructive button you press and hold. It fills while held; let go early and it drains back.
struct HoldToConfirmButton: View {
    var title: String
    var holdingTitle = "Keep holding…"
    var duration: Double = 1.2
    var action: () -> Void

    @State private var progress: CGFloat = 0
    @State private var holding = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .leading) {
            GeometryReader { g in
                Rectangle().fill(Theme.danger.opacity(0.28)).frame(width: g.size.width * progress)
            }
            Text(holding ? holdingTitle : title)
                .foregroundStyle(Theme.danger)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
        }
        .frame(minHeight: 28)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 30) {
            task?.cancel()
            Haptics.thud(1)
            Haptics.after(0.08) { Haptics.success() }
            action()
            withAnimation(.easeOut(duration: 0.3)) { progress = 0; holding = false }
        } onPressingChanged: { pressing in
            if pressing {
                holding = true
                withAnimation(.linear(duration: duration)) { progress = 1 }
                // Build-up: clicks get faster and stronger as the bar fills.
                task?.cancel()
                task = Task { @MainActor in
                    let steps = 12
                    for k in 0..<steps {
                        let f = Double(k) / Double(steps)
                        Haptics.click(CGFloat(0.35 + 0.6 * f))
                        try? await Task.sleep(for: .seconds(duration / Double(steps) * (1.25 - 0.5 * f)))
                        if Task.isCancelled { return }
                    }
                }
            } else if progress < 1 {
                task?.cancel()
                Haptics.bump(0.5)                                       // let go: it drains back
                withAnimation(.easeOut(duration: 0.35)) { progress = 0; holding = false }
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint("Press and hold to confirm")
        .accessibilityAction { action() }
    }
}

/// Magnifying-glass button that grows into a search field, and shrinks back when closed.
struct ExpandingSearch: View {
    @Binding var text: String
    @Binding var open: Bool
    var prompt = "Search"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(open ? Theme.muted : Theme.accent)
            if open {
                TextField(prompt, text: $text)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(Theme.text)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                Button {
                    Haptics.click(0.6)
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { text = ""; open = false }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
                .transition(.opacity)
            }
        }
        .font(.system(size: 16))
        .padding(.horizontal, open ? 14 : 0)
        .frame(width: open ? nil : 44, height: 44)
        .frame(maxWidth: open ? .infinity : nil)
        .glassEffect(.regular.interactive(), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture {
            guard !open else { return }
            Haptics.bump(0.8)
            Haptics.after(0.25) { Haptics.click(0.7) }                  // field finishes opening
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { open = true }
        }
        .onChange(of: open) { _, o in focused = o }
        .accessibilityLabel(open ? "" : "Search recordings")
    }
}
