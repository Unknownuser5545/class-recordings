import Foundation
import AVFoundation
import MediaPlayer

/// Plays recordings (from the phone if downloaded, otherwise streamed from Google Drive).
/// Remembers where you stopped in each recording.
@MainActor
final class Player: ObservableObject {
    static let shared = Player()

    @Published private(set) var subjectID: String?
    @Published private(set) var index: Int = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var time: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var status: String?
    /// Playback failed or is stuck loading: the player offers Try again.
    @Published private(set) var canRetry = false
    private var stallCheck: Task<Void, Never>?
    @Published var speed: Float = UserDefaults.standard.object(forKey: "speed") as? Float ?? 1.0 {
        didSet {
            UserDefaults.standard.set(speed, forKey: "speed")
            if isPlaying { player.rate = speed }
            updateNowPlaying()
        }
    }

    static let speeds: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    let step: Double = 10

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var lastSaved: Double = 0
    /// True when a recording is shown in the player but its audio isn't opened yet
    /// (the last recording, put back at launch). Pressing play opens it at the saved spot.
    private var waiting = false
    /// "subjectID|sessionID" of the last recording played. Kept after the player is closed.
    @Published private(set) var lastRef: String? = UserDefaults.standard.string(forKey: "lastPlayed")
    private var lib: Library { Library.shared }

    var current: Session? {
        guard let sid = subjectID, let sub = lib.subject(sid), sub.sessions.indices.contains(index) else { return nil }
        return sub.sessions[index]
    }
    var currentSubject: Subject? { subjectID.flatMap { lib.subject($0) } }

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(CMTimeGetSeconds(t)) }
        }
        setupRemote()
    }

    // MARK: Control

    func isCurrent(_ s: Session) -> Bool { current?.id == s.id }

    func play(subject: String, index i: Int) {
        guard let sub = lib.subject(subject), sub.sessions.indices.contains(i) else { return }
        let s = sub.sessions[i]
        if isCurrent(s) && !waiting { toggle(); return }
        if !waiting { saveNow() }
        waiting = false
        canRetry = false
        stallCheck?.cancel()
        remember(subject: subject, session: s)
        if lib.isPreview {
            player.replaceCurrentItem(with: nil)
            subjectID = subject; index = i; duration = lib.duration(s); time = 0; isPlaying = false
            status = "Playback starts once the recordings are on Google Drive."
            return
        }
        let url: URL
        if lib.isDownloaded(s, subject: subject) {
            url = lib.localURL(s, subject: subject)
            status = nil
        } else {
            url = lib.source.downloadURL(fileID: s.id)
            status = "Streaming from Google Drive…"
        }
        subjectID = subject
        index = i
        duration = lib.duration(s)
        let item = AVPlayerItem(url: url)
        statusObs = item.observe(\.status) { [weak self] it, _ in
            let st = it.status
            let d = CMTimeGetSeconds(it.duration)
            Task { @MainActor in
                guard let self else { return }
                if st == .failed {
                    self.status = "Couldn't play this recording."; self.isPlaying = false
                    self.canRetry = true; self.stallCheck?.cancel()
                }
                if st == .readyToPlay {
                    self.stallCheck?.cancel()
                    if self.canRetry { self.canRetry = false; self.status = nil }
                    if d.isFinite, d > 0 { self.duration = d }
                    if self.status == "Loading…" { self.status = nil }
                }
            }
        }
        player.replaceCurrentItem(with: item)
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        let resume = UserDefaults.standard.double(forKey: "pos-\(s.id)")
        time = resume
        if resume > 5 { player.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.playImmediately(atRate: speed)
        isPlaying = true
        updateNowPlaying()
        // Still not ready after 15 s (slow or no connection): say so, in plain words, and offer Try again.
        stallCheck = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, let item, self.player.currentItem === item,
                  item.status == .unknown else { return }
            self.status = "Still loading. The connection may be slow."
            self.canRetry = true
        }
    }

    /// Opens the same recording again, from where you were.
    func retry() {
        guard let sid = subjectID else { return }
        waiting = true
        play(subject: sid, index: index)
    }

    func toggle() {
        guard current != nil else { return }
        if waiting, let sid = subjectID { play(subject: sid, index: index); return }
        if isPlaying { pause() } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            player.playImmediately(atRate: speed)
            isPlaying = true
            updateNowPlaying()
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
        saveNow()
        updateNowPlaying()
    }

    /// Stops playback and closes the player. Your place in the recording is kept.
    func stop() {
        player.pause()
        saveNow()
        player.replaceCurrentItem(with: nil)
        waiting = false
        statusObs = nil
        stallCheck?.cancel()
        canRetry = false
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        isPlaying = false
        status = nil
        subjectID = nil
        index = 0
        time = 0
        duration = 0
        updateNowPlaying()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func skip(_ delta: Double) { seek(to: time + delta) }

    func seek(to t: Double) {
        if waiting {                        // not opened yet: just move the saved spot
            time = min(max(0, t), duration > 0 ? duration - 0.5 : .greatestFiniteMagnitude)
            saveNow(); updateNowPlaying(); return
        }
        let maxT = duration > 0 ? duration - 0.5 : .greatestFiniteMagnitude
        let target = min(max(0, t), maxT)
        time = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        saveNow()
        updateNowPlaying()
    }

    func hasNeighbour(_ dir: Int) -> Bool {
        guard let sub = currentSubject else { return false }
        return sub.sessions.indices.contains(index + dir)
    }

    func go(_ dir: Int) {
        guard let sid = subjectID, hasNeighbour(dir) else { return }
        play(subject: sid, index: index + dir)
    }

    // MARK: Continue where you stopped

    /// The last recording played, if it's still in the list.
    var last: (subject: Subject, index: Int)? {
        guard let ref = lastRef else { return nil }
        let parts = ref.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, let sub = lib.subject(parts[0]),
              let i = sub.sessions.firstIndex(where: { $0.id == parts[1] }) else { return nil }
        return (sub, i)
    }

    /// Where you stopped in a recording, in seconds.
    func savedTime(_ s: Session) -> Double { UserDefaults.standard.double(forKey: "pos-\(s.id)") }

    /// Puts the last recording back in the player, paused at the spot you stopped.
    /// Nothing streams or loads until you press play.
    func restoreLast() {
        guard current == nil, let l = last else { return }
        let sub = l.subject, i = l.index
        let s = sub.sessions[i]
        subjectID = sub.id
        index = i
        duration = lib.duration(s)
        time = savedTime(s)
        isPlaying = false
        status = nil
        waiting = true
        updateNowPlaying()
    }

    private func remember(subject: String, session s: Session) {
        let ref = "\(subject)|\(s.id)"
        lastRef = ref
        UserDefaults.standard.set(ref, forKey: "lastPlayed")
    }

    // MARK: Internals

    private func tick(_ t: Double) {
        guard t.isFinite else { return }
        time = t
        if let d = player.currentItem?.duration, CMTimeGetSeconds(d).isFinite, CMTimeGetSeconds(d) > 0 {
            duration = CMTimeGetSeconds(d)
        }
        if abs(t - lastSaved) > 5 { saveNow() }
    }

    private func saveNow() {
        guard let s = current else { return }
        lastSaved = time
        UserDefaults.standard.set(time, forKey: "pos-\(s.id)")
    }

    private func finished() {
        if let s = current { UserDefaults.standard.set(0.0, forKey: "pos-\(s.id)") }
        // Finished this one: Continue moves on to the next session.
        if let sid = subjectID, let sub = currentSubject, sub.sessions.indices.contains(index + 1) {
            remember(subject: sid, session: sub.sessions[index + 1])
        }
        isPlaying = false
        time = 0
        updateNowPlaying()
    }

    /// 0...1 how far you got in a recording (for the list).
    func progress(_ s: Session) -> Double {
        let d = lib.duration(s)
        guard d > 0 else { return 0 }
        return min(1, UserDefaults.standard.double(forKey: "pos-\(s.id)") / d)
    }

    // MARK: Lock screen

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.toggle() }; return .success }
        let step = self.step                    // same 10 s as the player's buttons
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: step)]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: step)]
        c.skipBackwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(-step) }; return .success }
        c.skipForwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(step) }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.go(1) }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.go(-1) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let s = current, let sub = currentSubject else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Session \(s.n) · \(Fmt.date(s.date))",
            MPMediaItemPropertyArtist: sub.name,
            MPMediaItemPropertyAlbumTitle: "Zainab Center Recordings",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0.0,
        ]
    }
}
