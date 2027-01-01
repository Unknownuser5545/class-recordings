import Foundation

/// Background downloads: they keep going when the app is closed or the phone is locked.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = Downloader()
    static let identifier = "org.alhikmahinstitute.zainabrecordings.downloads"

    /// Set by the app delegate when iOS wakes the app for finished background downloads.
    var backgroundCompletion: (() -> Void)?

    private struct Tag: Codable { var id: String; var dest: String }   // dest is relative to Documents

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.allowsCellularAccess = true
        c.httpMaximumConnectionsPerHost = 3
        c.timeoutIntervalForResource = 60 * 60 * 24
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    private var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    func wake() { _ = session }

    func start(sessionID: String, url: URL, destination: URL) {
        let rel = destination.path.replacingOccurrences(of: docs.path + "/", with: "")
        let task = session.downloadTask(with: url)
        task.taskDescription = String(data: try! JSONEncoder().encode(Tag(id: sessionID, dest: rel)), encoding: .utf8)
        task.resume()
    }

    func cancel(sessionID: String) {
        session.getAllTasks { tasks in
            tasks.filter { self.tag($0)?.id == sessionID }.forEach { $0.cancel() }
        }
    }

    /// Stops every recording download. Book downloads are left alone.
    func cancelAll() {
        session.getAllTasks { tasks in
            tasks.filter { !(self.tag($0)?.id.hasPrefix(BookStore.tagPrefix) ?? false) }.forEach { $0.cancel() }
        }
    }

    /// After launch: mark recordings that are still downloading.
    func syncStates() async {
        let tasks = await session.allTasks
        let ids = tasks.filter { $0.state == .running || $0.state == .suspended }.compactMap { tag($0)?.id }
        await MainActor.run {
            ids.forEach { $0.hasPrefix(BookStore.tagPrefix) ? BookStore.shared.downloadQueued($0) : Library.shared.downloadQueued($0) }
        }
    }

    private func tag(_ t: URLSessionTask) -> Tag? {
        guard let s = t.taskDescription, let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Tag.self, from: d)
    }

    // MARK: Delegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = tag(downloadTask)?.id, totalBytesExpectedToWrite > 0 else { return }
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            if id.hasPrefix(BookStore.tagPrefix) { BookStore.shared.downloadProgress(id, p) }
            else { Library.shared.downloadProgress(id, p) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let t = tag(downloadTask) else { return }
        let isBook = t.id.hasPrefix(BookStore.tagPrefix)
        let http = downloadTask.response as? HTTPURLResponse
        let type = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        if let code = http?.statusCode, !(200..<300).contains(code) {
            finish(t.id, error: isBook ? "The website didn't send the book. Try again later." : "Google Drive didn't send this recording. Try again later.")
            return
        }
        if type.contains("text/html") {
            // Drive sent a web page instead of the file (not shared, or too many downloads today).
            finish(t.id, error: isBook ? "The website sent a page instead of the book. Try again later."
                                        : "Google Drive didn't allow this download. Try again later.")
            return
        }
        let dest = docs.appendingPathComponent(t.dest)
        do {
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            finish(t.id, error: "Couldn't save the file. The phone may be full.")
            return
        }
        finish(t.id, error: nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = tag(task)?.id else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        finish(id, error: Self.plainWords(error, book: id.hasPrefix(BookStore.tagPrefix)))
    }

    /// A failed download in plain words (no error codes).
    static func plainWords(_ error: Error, book: Bool) -> String {
        let from = book ? "the website" : "Google Drive"
        switch (error as? URLError)?.code {
        case .notConnectedToInternet?, .networkConnectionLost?, .dataNotAllowed?:
            return "No internet connection. Try again when you're online."
        case .timedOut?: return "The download took too long. Try again."
        default: return "Couldn't download from \(from). Try again."
        }
    }

    /// Sends the result to the books or the recordings, depending on the tag.
    private func finish(_ id: String, error: String?) {
        Task { @MainActor in
            if id.hasPrefix(BookStore.tagPrefix) { BookStore.shared.downloadFinished(id, error: error) }
            else { Library.shared.downloadFinished(id, error: error) }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
