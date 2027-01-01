import SwiftUI

/// One "Removed … · Undo" at a time. The removal shows at once; the real delete (`commit`)
/// runs after 5 seconds, or straight away when another removal comes in.
@MainActor
final class UndoCenter: ObservableObject {
    static let shared = UndoCenter()

    struct Offer: Identifiable {
        let id = UUID()
        let key: String
        let message: String
        let undo: () -> Void
        let commit: () -> Void
    }

    @Published private(set) var current: Offer?
    private var timer: Task<Void, Never>?
    static let seconds: Double = 5

    func offer(key: String, message: String, undo: @escaping () -> Void, commit: @escaping () -> Void) {
        commitNow()
        let o = Offer(key: key, message: message, undo: undo, commit: commit)
        current = o
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.seconds))
            guard !Task.isCancelled, let self, self.current?.id == o.id else { return }
            self.commitNow()
        }
    }

    func isPending(_ key: String) -> Bool { current?.key == key }

    /// Brings back what was just removed.
    func undo(key: String? = nil) {
        guard let o = current, key == nil || o.key == key else { return }
        timer?.cancel()
        current = nil
        o.undo()
    }

    /// Deletes for real now (used before Remove all, and when a new removal replaces this one).
    func commitNow() {
        timer?.cancel()
        guard let o = current else { return }
        current = nil
        o.commit()
    }
}

/// Small glass bar above the player: "Removed Usool · Session 12   Undo".
struct UndoBar: View {
    @ObservedObject private var center = UndoCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let o = center.current {
                HStack(spacing: 12) {
                    Image(systemName: "trash").foregroundStyle(Theme.muted).accessibilityHidden(true)
                    Text(o.message)
                        .font(.system(size: 15)).foregroundStyle(Theme.text)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Haptics.press(0.7)
                        withAnimation(.smooth(duration: 0.3)) { center.undo() }
                    } label: {
                        Text("Undo").font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
                .padding(.leading, 16).padding(.trailing, 4)
                .frame(minHeight: 52)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 12).padding(.bottom, 8)
                .id(o.id)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "Undo") { center.undo() }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.3), value: center.current?.id)
    }
}
