import SwiftUI

/// What changed in each update. The first time the app opens after an update, the entries
/// newer than the last one seen pop up once. Add a new entry (next number) with each update.
enum ChangeLog {
    struct Entry: Identifiable {
        let id: Int
        let date: String
        let items: [String]
    }

    static let entries: [Entry] = [
        Entry(id: 5, date: "January 1, 2027", items: [
            "The play triangle now sits properly in the middle of its round button, in the player and on Continue. Pause was already centred.",
        ]),
        Entry(id: 4, date: "January 1, 2027 · clean-up", items: [
            "Behind-the-scenes clean-up: old, unused bits of code removed. Nothing should look different.",
            "Fixed: after you close the player, Continue on the first screen shows how far you got again.",
        ]),
        Entry(id: 3, date: "January 1, 2027 · version 1.14", items: [
            "Removed something by mistake? \u{201C}Remove from phone\u{201D} now shows Undo for 5 seconds at the bottom.",
            "Download all inside a class now counts down how many are left. Tap it again to stop.",
            "When a batch of downloads finishes, a tick shows in the download box.",
            "No internet or Google Drive slow? The app says so in plain words and gives you Try again, on the first screen and in the player.",
            "Settings: Save and refresh now tells you how many recordings it found.",
            "Book reader: if the book won't open, Download again fixes it in one tap.",
        ]),
        Entry(id: 2, date: "January 1, 2027 · version 1.13", items: [
            "New: Continue. The app remembers the last recording you played and where you stopped. It shows at the top of the first screen, and the player is ready below.",
            "Press play and it carries on from that spot. When you finish a recording, Continue moves on to the next session.",
        ]),
        Entry(id: 1, date: "December 28, 2026 · version 1.12", items: [
            "New: Books. The first one is Ayaat e Qurani Kay Shaan e Nuzool (Urdu, 489 pages). Download it once and read it any time, even with no internet.",
            "Book reader: pages turn right to left, like an Urdu book. Pinch or double-tap to zoom, tap the page number to jump to a page, and the grid button shows every page.",
            "The book opens where you left off. The share button saves the PDF to Files or sends it to someone.",
        ]),
    ]

    static var latest: Int { entries.map(\.id).max() ?? 0 }
    private static let key = "changeLog.lastSeen"

    /// For test launches: `-keepNew` leaves What's new and the NEW pills unseen.
    static let keepNew = ProcessInfo.processInfo.arguments.contains("-keepNew")

    /// Entries not seen yet, newest first.
    static var unseen: [Entry] {
        let seen = UserDefaults.standard.integer(forKey: key)
        return entries.filter { $0.id > seen }.sorted { $0.id > $1.id }
    }

    static func markSeen() {
        guard !keepNew else { return }
        UserDefaults.standard.set(latest, forKey: key)
    }
}

/// NEW pill. Shows only during the first launch after the update that added the item;
/// close the app, open it again, and it is gone.
enum NewTag {
    private static let key = "newTag.lastLaunch"
    /// The update the app last launched with, read once when the app starts.
    static let lastLaunch: Int = {
        let d = UserDefaults.standard
        let stored = d.object(forKey: key) as? Int ?? 0
        if !ChangeLog.keepNew { d.set(ChangeLog.latest, forKey: key) }
        return stored
    }()

    static func start() { _ = lastLaunch }
    static func isNew(_ version: Int) -> Bool { version > lastLaunch }
}

struct NewPill: View {
    var body: some View {
        Text("NEW").font(.system(size: 11, weight: .bold)).kerning(0.4)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Theme.fill)).foregroundStyle(.white)
            .accessibilityLabel("New")
    }
}

/// What's new as a small glass card in the middle of the screen.
struct ChangeLogPopup: View {
    let entries: [ChangeLog.Entry]
    let close: () -> Void
    @State private var shown = false
    @State private var listHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? 0.45 : 0).ignoresSafeArea()
                .onTapGesture { dismiss() }
            VStack(spacing: 0) {
                HStack {
                    Label("What's new", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.text)
                    Spacer()
                    Button(action: dismiss) {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(entries) { e in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(e.date).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                                ForEach(e.items, id: \.self) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "sparkle").font(.footnote).foregroundStyle(Theme.accent).padding(.top, 1)
                                        Text(item).font(.footnote).foregroundStyle(Theme.text)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .frame(height: min(max(listHeight, 40), 300))
                .scrollBounceBehavior(.basedOnSize)
                Button(action: dismiss) {
                    Text("Continue").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.fill)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
            .frame(maxWidth: 330)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(32)
            .scaleEffect(shown || reduceMotion ? 1 : 0.85)
            .opacity(shown ? 1 : 0)
        }
        .onAppear {
            Haptics.press(0.5)
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { shown = true }
        }
    }

    private func dismiss() {
        Haptics.press(0.6)
        withAnimation(.easeIn(duration: 0.18)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { close() }
    }
}
