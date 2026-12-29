import SwiftUI

/// "Books" on the home screen: one card per book, same look as the subjects.
/// Tap a book that's on the phone to read it; otherwise the arrow (or the card) downloads it.
struct BooksSection: View {
    @ObservedObject private var store = BookStore.shared
    @State private var reading: Book?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Books").font(.system(size: 22, weight: .bold)).kerning(-0.3).foregroundStyle(Theme.text)
                if Books.all.contains(where: { NewTag.isNew($0.addedIn) }) { NewPill() }
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(Books.all) { book in
                BookRow(book: book) { open(book) }
            }
        }
        .sheet(item: $reading) { book in
            BookReader(book: book, url: store.fileURL(book))
        }
    }

    private func open(_ book: Book) {
        if store.isDownloaded(book) {
            Haptics.press(0.7)
            reading = book
        } else {
            store.download(book)
        }
    }
}

private struct BookRow: View {
    @ObservedObject private var store = BookStore.shared
    let book: Book
    let open: () -> Void

    var body: some View {
        let st = store.state(book)
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 14) {
                    Image(book.cover).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 46, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(book.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Text(subtitle(st)).font(.system(size: 14).monospacedDigit())
                            .foregroundStyle(isFailed(st) ? Theme.danger : Theme.muted)
                            .lineLimit(2)
                            .contentTransition(.numericText())
                            .animation(.smooth, value: subtitle(st))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(st == .done ? "Opens the book" : "Downloads the book")

            DownloadButton(state: st) {
                switch st {
                case .none, .failed: store.download(book)
                case .queued, .downloading: store.cancel(book)
                case .done: break
                }
            }
        }
        .card()
        .contextMenu {
            if st == .done {
                Button(action: open) { Label("Read", systemImage: "book") }
                Button(role: .destructive) { store.remove(book) } label: {
                    Label("Remove from phone", systemImage: "trash")
                }
            } else {
                Button { store.download(book) } label: { Label("Download", systemImage: "arrow.down.circle") }
            }
        }
    }

    private func isFailed(_ st: DownloadState) -> Bool { if case .failed = st { return true }; return false }

    private func subtitle(_ st: DownloadState) -> String {
        let info = "\(book.pages) pages · \(Fmt.bytes(book.bytes))"
        switch st {
        case .none: return "Urdu · \(info)"
        case .queued: return "Waiting to download…"
        case .downloading(let p): return "Downloading · \(Int(p * 100))% of \(Fmt.bytes(book.bytes))"
        case .done: return "On your phone · tap to read"
        case .failed(let e): return e
        }
    }
}
