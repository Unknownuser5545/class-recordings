import Foundation
import PDFKit

/// A book (PDF) that can be downloaded and read in the app.
struct Book: Identifiable, Hashable {
    let id: String
    let title: String
    let urduTitle: String
    let credit: String
    let url: URL
    let bytes: Int64
    let pages: Int
    let cover: String          // image in Assets.xcassets (the first page)
    let addedIn: Int           // ChangeLog id of the update that added it (for the NEW pill)
    /// Name of the file on the phone, also the name it gets when shared or saved to Files.
    var fileName: String { title + ".pdf" }
}

/// The books in the app. To add one: another entry here, and its first page as an image in the assets.
enum Books {
    static let all: [Book] = [
        Book(id: "ayaat-qurani-shan-e-nuzool",
             title: "Ayaat e Qurani Kay Shaan e Nuzool",
             urduTitle: "آیاتِ قرآنی کے شانِ نزول",
             credit: "Asbab al-Nuzul by al-Wahidi · Urdu by Maulana Khalid Mahmood",
             url: URL(string: "https://archive.org/download/AyaatQuraniKayShanENuzool/Ayaat_Qurani_Kay_Shan_E_Nuzool.pdf")!,
             bytes: 12_240_221, pages: 489, cover: "BookCover-ayaat", addedIn: 1),
    ]
}

/// Which books are on the phone. Downloads go through the same background downloader as the
/// recordings (tagged "book:<id>"), so they keep going when the app is closed.
@MainActor
final class BookStore: ObservableObject {
    static let shared = BookStore()
    nonisolated static let tagPrefix = "book:"

    @Published private(set) var states: [String: DownloadState] = [:]
    let dir: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var d = dir
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true      // can be downloaded again
        try? d.setResourceValues(rv)
        for b in Books.all where FileManager.default.fileExists(atPath: fileURL(b).path) { states[b.id] = .done }
    }

    func fileURL(_ b: Book) -> URL { dir.appendingPathComponent(b.fileName) }
    func state(_ b: Book) -> DownloadState { states[b.id] ?? .none }
    func isDownloaded(_ b: Book) -> Bool { state(b) == .done }

    func download(_ b: Book) {
        switch state(b) { case .queued, .downloading, .done: return; default: break }
        if UndoCenter.shared.isPending(Self.tagPrefix + b.id) { UndoCenter.shared.undo(key: Self.tagPrefix + b.id); return }
        states[b.id] = .queued
        Downloader.shared.start(sessionID: Self.tagPrefix + b.id, url: b.url, destination: fileURL(b))
    }

    func cancel(_ b: Book) {
        Downloader.shared.cancel(sessionID: Self.tagPrefix + b.id)
        states[b.id] = .none
    }

    /// The file on the phone is broken: delete it and download a fresh copy straight away.
    func redownload(_ b: Book) {
        try? FileManager.default.removeItem(at: fileURL(b))
        states[b.id] = .none
        download(b)
    }

    /// Takes the book off the phone; the file goes after 5 seconds unless Undo is tapped.
    func remove(_ b: Book) {
        let url = fileURL(b), id = b.id
        states[id] = .none
        UndoCenter.shared.offer(key: Self.tagPrefix + id, message: "Removed the book") { [weak self] in
            if FileManager.default.fileExists(atPath: url.path) { self?.states[id] = .done }
        } commit: { [weak self] in
            guard self?.states[id] == DownloadState.none || self?.states[id] == nil else { return }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Called by Downloader (tag ids start with "book:")

    private func book(_ tagID: String) -> Book? {
        Books.all.first { Self.tagPrefix + $0.id == tagID }
    }

    func downloadProgress(_ tagID: String, _ p: Double) {
        guard let b = book(tagID) else { return }
        if case .downloading(let old) = states[b.id], abs(p - old) < 0.01 { return }
        states[b.id] = .downloading(p)
    }

    func downloadQueued(_ tagID: String) {
        guard let b = book(tagID), state(b) == .none else { return }
        states[b.id] = .queued
    }

    func downloadFinished(_ tagID: String, error: String?) {
        guard let b = book(tagID) else { return }
        if let error { states[b.id] = .failed(error); return }
        // Make sure a real PDF arrived, not an error page.
        if let doc = PDFDocument(url: fileURL(b)), doc.pageCount > 0 {
            states[b.id] = .done
            Haptics.success()
        } else {
            try? FileManager.default.removeItem(at: fileURL(b))
            states[b.id] = .failed("The book didn't download properly. Try again.")
        }
    }
}
