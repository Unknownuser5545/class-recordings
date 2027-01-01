import SwiftUI

struct SubjectView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    let subjectID: String
    @State private var query = ""
    @State private var searching = false

    var body: some View {
        if let sub = lib.subject(subjectID) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Text(sub.name).font(.system(size: 32, weight: .bold)).kerning(-0.6)
                            .foregroundStyle(Theme.text).multilineTextAlignment(.center).padding(.top, 12)
                        Text("\(sub.sessions.count) recordings")
                            .font(.system(size: 15)).foregroundStyle(Theme.muted).padding(.top, 8)
                        HStack(spacing: 10) {
                            if !searching {
                                Button("Jump to latest \u{2193}") {
                                    if let last = sub.sessions.last {
                                        withAnimation { proxy.scrollTo(last.id, anchor: .center) }
                                    }
                                }
                                if !lib.autoDownload || sub.sessions.contains(where: { !lib.isDownloaded($0, subject: sub.id) }) {
                                    SubjectDownloadButton(subject: sub)
                                }
                            }
                            if sub.sessions.count > 1 {
                                ExpandingSearch(text: $query, open: $searching, prompt: "Session number or date")
                            }
                        }
                        .buttonStyle(.glass)
                        .tint(Theme.accent)
                        .padding(.top, 16)

                        if sub.sessions.isEmpty {
                            VStack(spacing: 12) {
                                Text("No recordings yet. They're still uploading.")
                                    .font(.system(size: 15)).foregroundStyle(Theme.muted)
                                    .multilineTextAlignment(.center)
                                if lib.refreshing {
                                    ProgressView().tint(Theme.muted).frame(minHeight: 44)
                                } else {
                                    Button("Check again") { Haptics.press(0.6); Task { await lib.refresh() } }
                                        .buttonStyle(.glass).tint(Theme.accent)
                                }
                            }
                            .padding(.top, 32)
                        }

                        LazyVStack(spacing: 10) {
                            ForEach(Array(sub.sessions.enumerated()).filter { matches($0.element) }, id: \.element.id) { i, s in
                                SessionRow(subject: sub, session: s, index: i).id(s.id)
                            }
                        }
                        .padding(.top, 24)
                        .animation(.smooth(duration: 0.3), value: query)

                        if searching && !query.isEmpty && !sub.sessions.contains(where: matches) {
                            VStack(spacing: 12) {
                                Text("No recordings match \u{201C}\(query)\u{201D}.")
                                    .font(.system(size: 15)).foregroundStyle(Theme.muted)
                                Button("Clear search") {
                                    Haptics.press(0.55)
                                    withAnimation(.smooth(duration: 0.3)) { query = "" }
                                }
                                .buttonStyle(.glass).tint(Theme.accent)
                            }
                            .padding(.top, 8)
                        }
                    }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 16).padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(GlassBackground())
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
        } else {
            Text("Not found").foregroundStyle(Theme.muted)
        }
    }
}

extension SubjectView {
    /// "12" or "session 12" matches the session number; anything else is looked for in the date ("nov", "11-20").
    func matches(_ s: Session) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard searching, !q.isEmpty else { return true }
        let num = q.replacingOccurrences(of: "session", with: "").trimmingCharacters(in: .whitespaces)
        if let n = Int(num) { return s.n == n }
        let us = s.date.count == 10 ? "\(s.date.dropFirst(5))-\(s.date.prefix(4))" : ""   // MM-dd-yyyy
        return Fmt.date(s.date).lowercased().contains(q) || s.date.contains(q) || us.contains(q)
    }
}

/// "Download all" for one subject. While its recordings download it shows how many are left
/// (the number rolls down) and a tap stops them. Downloads start the moment it's tapped.
struct SubjectDownloadButton: View {
    @EnvironmentObject var lib: Library
    let subject: Subject

    var body: some View {
        let left = subject.sessions.filter {
            switch lib.state($0) { case .queued, .downloading: return true; default: return false }
        }
        let working = !left.isEmpty
        Button {
            Haptics.morph()
            if working { left.forEach { lib.cancel($0) } }
            else { subject.sessions.forEach { lib.download($0, subject: subject.id) } }
        } label: {
            HStack(spacing: 6) {
                if working { Image(systemName: "stop.fill").transition(.opacity) }
                Text(working ? "\(left.count) left" : "Download all")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(left.count)))
            }
            .lineLimit(1).fixedSize()
        }
        .overlay(alignment: .topTrailing) {
            if !working && NewTag.isNew(3) { NewPill().offset(x: 8, y: -12).allowsHitTesting(false) }
        }
        .animation(.smooth(duration: 0.3), value: left.count)
        .accessibilityLabel(working ? "Stop downloads, \(left.count) left" : "Download all in \(subject.name)")
    }
}

struct SessionRow: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    let subject: Subject
    let session: Session
    let index: Int

    var body: some View {
        let playing = player.isCurrent(session)
        let st = lib.state(session)
        HStack(spacing: 12) {
            Button { player.play(subject: subject.id, index: index) } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            if playing { EqBars(animating: player.isPlaying) }
                            Text("Session \(session.n)").font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.text)
                        }
                        Text(session.date.isEmpty ? session.file : Fmt.date(session.date))
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        let p = player.progress(session)
                        if p > 0.01 && !playing {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.track)
                                    Capsule().fill(Theme.accent.opacity(0.7)).frame(width: g.size.width * p)
                                }
                            }
                            .frame(width: 90, height: 3).padding(.top, 3)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(rightText)
                        .font(.system(size: 15).monospacedDigit())
                        .foregroundStyle(playing ? Theme.accent : Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            DownloadButton(state: st) {
                switch st {
                case .none, .failed: lib.download(session, subject: subject.id)
                case .queued, .downloading: lib.cancel(session)
                case .done: break
                }
            }
        }
        .card(highlighted: playing)
        .contextMenu {
            if lib.isDownloaded(session, subject: subject.id) {
                Button(role: .destructive) { lib.remove(session, subject: subject.id) } label: {
                    Label("Remove from phone", systemImage: "trash")
                }
            } else {
                Button { lib.download(session, subject: subject.id) } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
            }
        }
    }

    private var rightText: String {
        let d = lib.duration(session)
        if d > 0 { return Fmt.length(d) }
        return session.bytes > 0 ? Fmt.bytes(session.bytes) : ""
    }
}

/// Download status on the right of each row: arrow, ring with progress, or tick.
struct DownloadButton: View {
    let state: DownloadState
    let action: () -> Void
    @State private var justFinished = false

    var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .none:
                    Image(systemName: "arrow.down.circle").foregroundStyle(Theme.accent)
                case .failed:
                    Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(Theme.danger)
                case .queued:
                    Circle().stroke(Theme.track, lineWidth: 2.5).frame(width: 22, height: 22)
                    Image(systemName: "stop.fill").font(.system(size: 8)).foregroundStyle(Theme.muted)
                case .downloading(let p):
                    Circle().stroke(Theme.track, lineWidth: 2.5).frame(width: 22, height: 22)
                    Circle().trim(from: 0, to: p).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).frame(width: 22, height: 22)
                    Image(systemName: "stop.fill").font(.system(size: 8)).foregroundStyle(Theme.accent)
                case .done:
                    CheckDraw(play: justFinished)
                }
            }
            .font(.system(size: 20))
            .frame(width: 42, height: 42)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(state == .done)
        .accessibilityLabel(label)
        .onChange(of: state) { old, new in
            if new == .done && old != .done { justFinished = true }
        }
    }

    private var label: String {
        switch state {
        case .none: return "Download"
        case .failed: return "Download failed, try again"
        case .queued: return "Waiting to download, tap to cancel"
        case .downloading: return "Downloading, tap to cancel"
        case .done: return "On your phone"
        }
    }
}

/// Tick for "on your phone". When a download finishes, the ring closes and the tick draws itself.
struct CheckDraw: View {
    var play: Bool
    @State private var ring: CGFloat = 1
    @State private var tick: CGFloat = 1

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: ring)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Tick().trim(from: 0, to: tick)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .padding(6)
        }
        .frame(width: 22, height: 22)
        .onAppear { if play { draw() } }
        .onChange(of: play) { _, p in if p { draw() } }
    }

    private func draw() {
        Haptics.tick()                                              // ring closes, tick lands
        ring = 0; tick = 0
        withAnimation(.easeOut(duration: 0.35)) { ring = 1 }
        withAnimation(.easeOut(duration: 0.25).delay(0.3)) { tick = 1 }
    }

    private struct Tick: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY - r.height * 0.1))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
            return p
        }
    }
}
