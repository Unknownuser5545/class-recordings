import SwiftUI

struct HomeView: View {
    @EnvironmentObject var lib: Library
    @Binding var showSettings: Bool
    @State private var pull: CGFloat = 0          // how far the list is pulled down
    @State private var armed = false              // pulled far enough to refresh
    @State private var dragging = false
    private let threshold: CGFloat = 80

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                PullArrow(progress: min(pull / threshold, 1), armed: armed, refreshing: lib.refreshing)
                    .frame(height: 0)
                    .offset(y: lib.refreshing ? 4 : -pull / 2 - 4)

                Text("Zainab Center\nRecordings")
                    .font(.system(size: 34, weight: .bold)).kerning(-0.6)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.text)
                    .padding(.top, 24)
                Text("Audio recordings")
                    .font(.system(size: 15)).foregroundStyle(Theme.muted).padding(.top, 8)

                ContinueCard().padding(.top, 24)

                DownloadPanel().padding(.top, 16)

                VStack(spacing: 10) {
                    ForEach(lib.catalog?.subjects ?? []) { sub in
                        NavigationLink(value: sub.id) { SubjectCard(subject: sub) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 16)

                BooksSection().padding(.top, 28)

                Link(destination: Links.website) { Label("Website", systemImage: "globe") }
                .buttonStyle(.glass)
                .tint(Theme.accent)
                .padding(.top, 24)

                if lib.catalog == nil {
                    VStack(spacing: 12) {
                        Text(lib.isSetUp ? "Loading the recordings…" : "No recordings yet. Add the Google Drive folder in Settings.")
                            .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        if !lib.isSetUp {
                            Button("Open Settings") { showSettings = true }
                                .buttonStyle(.glass).tint(Theme.accent)
                        }
                    }
                    .padding(.top, 40)
                }
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(GlassBackground())
        .onScrollGeometryChange(for: CGFloat.self) { g in
            -(g.contentOffset.y + g.contentInsets.top)
        } action: { _, new in
            pull = max(0, new)
            if dragging {
                let nowArmed = pull >= threshold
                if nowArmed != armed {
                    armed = nowArmed
                    if nowArmed { Haptics.press(0.8) }
                }
            }
        }
        .onScrollPhaseChange { old, new in
            dragging = (new == .interacting)
            if old == .interacting && new != .interacting {
                if armed && !lib.refreshing { Haptics.land(at: 0, 0.7); Task { await lib.refresh() } }
                armed = false
            }
        }
        .navigationDestination(for: String.self) { SubjectView(subjectID: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .foregroundStyle(Theme.muted)
                    .accessibilityLabel("Settings")
            }
        }
    }
}

private struct SubjectCard: View {
    @EnvironmentObject var lib: Library
    let subject: Subject
    var body: some View {
        let onPhone = subject.sessions.filter { lib.isDownloaded($0, subject: subject.id) }.count
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(subject.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                Text(subject.sessions.isEmpty ? "Recordings coming soon"
                     : "\(subject.sessions.count) recordings · \(onPhone) on phone")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .contentTransition(.numericText(value: Double(onPhone)))
                    .animation(.smooth, value: onPhone)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accent)
        }
        .card()
    }
}

/// "Download all" box at the top of the home screen.
struct DownloadPanel: View {
    @EnvironmentObject var lib: Library
    @State private var batchStartDone = 0     // recordings already on the phone when this batch started
    @State private var batchSize = 0          // most recordings seen downloading at once in this batch
    @State private var justFinished = false   // a whole batch just landed: tick shows for a moment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = lib.downloadedCount, total = lib.totalCount, active = lib.activeCount
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if justFinished {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.accent)
                                .symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
                                .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                                .accessibilityLabel("Downloads finished")
                        }
                        Text(done == total && total > 0 ? "All recordings are on your phone" : "\(done) of \(total) on your phone")
                            .contentTransition(.numericText(value: Double(done)))
                            .animation(.smooth, value: done)
                            .onChange(of: done) { _, _ in Haptics.roll() }
                    }
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(subtitle(active: active))
                        .font(.system(size: 13)).foregroundStyle(lib.lastError == nil ? Theme.muted : Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if lib.refreshing { ProgressView().tint(Theme.muted) }
                else if lib.refreshFailed {
                    Button {
                        Haptics.press(0.6)
                        Task { await lib.refresh() }
                    } label: {
                        Label("Try again", systemImage: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.glass).tint(Theme.accent)
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: lib.refreshFailed)
            if active > 0 || done < total {
                DownloadProgressButton(active: active, progress: batchProgress(done: done, active: active)) {
                    Haptics.morph()
                    withAnimation(.smooth(duration: 0.4)) { active > 0 ? lib.stopAll() : lib.downloadAll() }
                }
            }
        }
        .card()
        .onChange(of: active, initial: true) { old, new in
            if new > 0 && (old == 0 || batchSize == 0) { batchStartDone = done; batchSize = new }
            batchSize = max(batchSize, new + (done - batchStartDone))
            if new == 0 {
                // The whole batch landed (not stopped, nothing failed): tick + success, once.
                if old > 0 && batchSize > 1 && done - batchStartDone >= batchSize { finishedBatch() }
                batchSize = 0
            }
        }
    }

    private func finishedBatch() {
        Haptics.success()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.3)) { justFinished = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            withAnimation(.easeInOut(duration: 0.3)) { justFinished = false }
        }
    }

    /// Whole batch, 0...1, so the bar only moves forward as recordings finish.
    private func batchProgress(done: Int, active: Int) -> Double {
        guard batchSize > 0 else { return 0 }
        let finished = Double(max(0, done - batchStartDone))
        let partial = lib.activeProgress * Double(active)
        return min(1, (finished + partial) / Double(batchSize))
    }

    private func subtitle(active: Int) -> String {
        if let e = lib.lastError { return e }
        if lib.isPreview { return "Preview: downloads start once the recordings are on Google Drive." }
        if active > 0 { return "Downloading \(active) recording\(active == 1 ? "" : "s")… keeps going if you close the app." }
        return "\(Fmt.bytes(lib.bytesOnPhone)) used of \(Fmt.bytes(lib.totalBytes))"
    }
}

/// Small arrow shown when you pull the list down.
/// Points down while pulling, flips up when you've pulled far enough, then spins while refreshing.
struct PullArrow: View {
    var progress: CGFloat
    var armed: Bool
    var refreshing: Bool
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: refreshing ? 0.75 : progress)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(refreshing && spin ? 270 : -90))
                .animation(refreshing ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: spin)
            Image(systemName: refreshing ? "arrow.clockwise" : "arrow.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.accent)
                .rotationEffect(.degrees(armed && !refreshing ? 180 : 0))
                .contentTransition(.symbolEffect(.replace))
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: armed)
        }
        .frame(width: 34, height: 34)
        .glassEffect(.regular, in: Circle())
        .scaleEffect(refreshing ? 1 : max(0.4, progress))
        .opacity(refreshing ? 1 : Double(progress))
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: refreshing)
        .onChange(of: refreshing) { _, r in spin = r }
        .accessibilityLabel(refreshing ? "Refreshing" : "Pull down to refresh")
    }
}

/// "Download all" button that turns into its own progress bar while downloading.
/// The green fills from the left as recordings come in; tap it again to stop.
struct DownloadProgressButton: View {
    var active: Int
    var progress: Double
    var action: () -> Void

    var body: some View {
        let working = active > 0
        Button(action: action) {
            ZStack(alignment: .leading) {
                GeometryReader { g in
                    Capsule()
                        .fill(Theme.fill.opacity(working ? 0.45 : 1))
                        .frame(width: working ? max(g.size.height, g.size.width * progress) : g.size.width)
                }
                HStack(spacing: 8) {
                    Image(systemName: working ? "stop.fill" : "arrow.down.circle.fill")
                        .contentTransition(.symbolEffect(.replace))
                    Text(working ? "Downloading · \(Int(progress * 100))%" : "Download all")
                        .contentTransition(.numericText(value: progress))
                }
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
            }
            .frame(height: 44)
            .clipShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.4), value: working)
        .animation(.easeOut(duration: 0.3), value: progress)
        .accessibilityLabel(working ? "Stop downloads" : "Download all")
        .accessibilityValue(working ? "\(Int(progress * 100)) percent" : "")
    }
}
