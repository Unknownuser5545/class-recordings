import SwiftUI
import PDFKit
import UIKit

/// Full-screen book reader built on Apple's PDFKit.
/// Pages turn right to left (Urdu): swipe from left to right for the next page.
/// Pinch or double-tap to zoom, tap once to hide or show the controls.
/// Opens where you left off. Swipe down (or the X) closes it.
struct BookReader: View {
    let book: Book
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var doc: PDFDocument?
    @State private var page = 0                 // 0-based
    @State private var zoomed = false
    @State private var chrome = true
    @State private var showGrid = false
    @State private var askPage = false
    @State private var pageText = ""
    @State private var failed = false

    private var pageKey: String { "book.page.\(book.id)" }
    private var count: Int { doc?.pageCount ?? book.pages }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let doc {
                RTLPager(document: doc, page: $page, zoomed: $zoomed) {
                    withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() }
                }
                .ignoresSafeArea()
            } else if failed {
                VStack(spacing: 12) {
                    Text("This book couldn't be opened.").foregroundStyle(Theme.text)
                    Text("Download it again to fix it.").font(.footnote).foregroundStyle(Theme.muted)
                    Button("Download again") {
                        Haptics.press(0.7)
                        BookStore.shared.redownload(book)       // starts now; the list shows its progress
                        dismiss()
                    }
                    .buttonStyle(.glass).tint(Theme.accent)
                }
                .multilineTextAlignment(.center).padding(24)
            } else {
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.muted)
                    Text("Opening the book…").font(.footnote).foregroundStyle(Theme.muted)
                }
            }
        }
        .overlay(alignment: .top) { if chrome { topBar.transition(.move(edge: .top).combined(with: .opacity)) } }
        .overlay(alignment: .bottom) { if chrome && doc != nil { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .statusBarHidden(!chrome)
        .interactiveDismissDisabled(zoomed)           // panning a zoomed page shouldn't close the book
        .presentationBackground(.black)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .sheet(isPresented: $showGrid) {
            PageGrid(url: url, count: count, current: page) { p in
                showGrid = false
                page = p
            }
        }
        .alert("Go to page", isPresented: $askPage) {
            TextField("1 to \(count)", text: $pageText).keyboardType(.numberPad)
            Button("Go") {
                if let n = Int(pageText.trimmingCharacters(in: .whitespaces)), (1...count).contains(n) {
                    page = n - 1
                } else {
                    Haptics.press(0.4)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type a page number from 1 to \(count).")
        }
        .onChange(of: page) { _, p in
            UserDefaults.standard.set(p, forKey: pageKey)
            Haptics.press(0.35)
        }
        .task {
            guard doc == nil else { return }
            let u = url
            let loaded = await Task.detached(priority: .userInitiated) { PDFDocument(url: u) }.value
            guard let loaded, loaded.pageCount > 0 else { failed = true; return }
            // Saved page first, then the document, so opening never overwrites it with page 1.
            page = min(max(0, UserDefaults.standard.integer(forKey: pageKey)), loaded.pageCount - 1)
            doc = loaded
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleButton("xmark", "Close") {
                Haptics.playerOut()
                dismiss()
            }
            Spacer(minLength: 4)
            Text(book.urduTitle)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .glassEffect(.regular, in: Capsule())
                .accessibilityLabel(book.title)
            Spacer(minLength: 4)
            ShareLink(item: url, preview: SharePreview(book.title, image: Image(book.cover))) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { Haptics.press(0.6) })
            .accessibilityLabel("Share or save to Files")
        }
        .padding(.horizontal, 14).padding(.top, 6)
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            circleButton("square.grid.2x2", "All pages") { Haptics.expand(); showGrid = true }
            Spacer()
            Button {
                Haptics.press(0.6)
                pageText = ""
                askPage = true
            } label: {
                Text("Page \(page + 1) of \(count)")
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText(value: Double(page)))
                    .animation(.smooth(duration: 0.25), value: page)
                    .padding(.horizontal, 18).frame(minHeight: 40)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Page \(page + 1) of \(count)")
            .accessibilityHint("Go to a page")
            Spacer()
            // Same size as the grid button, so the page number stays centred.
            circleButton(zoomed ? "arrow.down.right.and.arrow.up.left" : "book.pages", zoomed ? "Fit page" : "Pages turn right to left") {
                if zoomed { NotificationCenter.default.post(name: .bookReaderFit, object: nil); Haptics.press(0.6) }
            }
            .opacity(zoomed ? 1 : 0.55)
            .allowsHitTesting(zoomed)
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private func circleButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension Notification.Name {
    static let bookReaderFit = Notification.Name("bookReaderFit")
}

// MARK: - Right-to-left pager

/// UIPageViewController whose "previous" side is the next page, so swiping from left to right
/// moves forward through the book, the way an Urdu book opens. Each page is its own PDFView.
struct RTLPager: UIViewControllerRepresentable {
    let document: PDFDocument
    @Binding var page: Int
    @Binding var zoomed: Bool
    var onTap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pvc = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                       options: [.interPageSpacing: 16])
        pvc.view.backgroundColor = .black
        pvc.dataSource = context.coordinator
        pvc.delegate = context.coordinator
        pvc.setViewControllers([context.coordinator.make(page)], direction: .forward, animated: false)
        return pvc
    }

    func updateUIViewController(_ pvc: UIPageViewController, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let shown = pvc.viewControllers?.first as? PDFPageController, shown.index != page, !c.turning else { return }
        // Going to a later page comes in from the left (.reverse), like turning an Urdu page.
        let dir: UIPageViewController.NavigationDirection = page > shown.index ? .reverse : .forward
        pvc.setViewControllers([c.make(page)], direction: dir, animated: abs(page - shown.index) == 1)
        DispatchQueue.main.async { zoomed = false }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: RTLPager
        var turning = false
        init(_ p: RTLPager) { parent = p }

        func make(_ i: Int) -> PDFPageController {
            let vc = PDFPageController(document: parent.document, index: i)
            vc.onTap = { [weak self] in self?.parent.onTap() }
            vc.onZoom = { [weak self] z in
                guard let self else { return }
                if self.parent.zoomed != z { self.parent.zoomed = z }
            }
            return vc
        }

        // "Before" (the page on the left) is the NEXT page.
        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            guard let i = (vc as? PDFPageController)?.index, i + 1 < parent.document.pageCount else { return nil }
            return make(i + 1)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            guard let i = (vc as? PDFPageController)?.index, i > 0 else { return nil }
            return make(i - 1)
        }

        func pageViewController(_ pvc: UIPageViewController, willTransitionTo pending: [UIViewController]) {
            turning = true
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            turning = false
            guard completed, let vc = pvc.viewControllers?.first as? PDFPageController else { return }
            (previousViewControllers.first as? PDFPageController)?.fit(animated: false)
            if parent.page != vc.index { parent.page = vc.index }
            if parent.zoomed { parent.zoomed = false }
        }
    }
}

/// One page in its own PDFView: pinch to zoom, double-tap to zoom in where you tapped (or back out).
final class PDFPageController: UIViewController {
    let index: Int
    private let document: PDFDocument
    private let pdfView = PDFView()
    var onTap: (() -> Void)?
    var onZoom: ((Bool) -> Void)?
    private var fitScale: CGFloat = 0
    private weak var myDoubleTap: UITapGestureRecognizer?

    init(document: PDFDocument, index: Int) {
        self.document = document
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pdfView)
        NSLayoutConstraint.activate([
            pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: view.topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        pdfView.backgroundColor = .black
        pdfView.displayMode = .singlePage
        pdfView.displaysPageBreaks = false
        pdfView.pageShadowsEnabled = false
        pdfView.autoScales = true
        pdfView.document = document
        if let p = document.page(at: index) { pdfView.go(to: p) }

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        myDoubleTap = double
        pdfView.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        single.require(toFail: double)
        pdfView.addGestureRecognizer(single)

        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged),
                                               name: .PDFViewScaleChanged, object: pdfView)
        NotificationCenter.default.addObserver(self, selector: #selector(fitRequested),
                                               name: .bookReaderFit, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let fit = pdfView.scaleFactorForSizeToFit
        guard fit > 0, abs(fit - fitScale) > 0.0001 else { return }
        let wasFit = fitScale == 0 || pdfView.scaleFactor <= fitScale * 1.01
        fitScale = fit
        pdfView.minScaleFactor = fit
        pdfView.maxScaleFactor = fit * 6
        if wasFit { pdfView.scaleFactor = fit }
        if let p = document.page(at: index), pdfView.currentPage != p { pdfView.go(to: p) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // PDFKit's own double-tap (text selection) would fight ours; these are scanned pages.
        for case let t as UITapGestureRecognizer in allGestures(in: pdfView)
        where t.numberOfTapsRequired == 2 && t !== myDoubleTap {
            t.isEnabled = false
        }
    }

    private func allGestures(in v: UIView) -> [UIGestureRecognizer] {
        (v.gestureRecognizers ?? []) + v.subviews.flatMap { allGestures(in: $0) }
    }

    private var isZoomed: Bool { fitScale > 0 && pdfView.scaleFactor > fitScale * 1.02 }

    @objc private func scaleChanged() { onZoom?(isZoomed) }

    @objc private func fitRequested() {
        guard viewIfLoaded?.window != nil else { return }
        fit(animated: true)
    }

    @objc private func singleTap() { onTap?() }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if isZoomed {
            fit(animated: true)
            Haptics.press(0.5)
            return
        }
        Haptics.press(0.6)
        if let scroll = scrollView(in: pdfView), let content = scroll.delegate?.viewForZooming?(in: scroll) {
            let target = min(scroll.maximumZoomScale, scroll.zoomScale * 2.5)
            let pt = g.location(in: content)
            let w = scroll.bounds.width / target, h = scroll.bounds.height / target
            scroll.zoom(to: CGRect(x: pt.x - w / 2, y: pt.y - h / 2, width: w, height: h), animated: true)
        } else {
            UIView.animate(withDuration: 0.3) { self.pdfView.scaleFactor = self.fitScale * 2.5 }
        }
    }

    func fit(animated: Bool) {
        guard fitScale > 0 else { return }
        if animated, let scroll = scrollView(in: pdfView) {
            scroll.setZoomScale(scroll.minimumZoomScale, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                if self.isZoomed { self.pdfView.scaleFactor = self.fitScale }
            }
        } else {
            pdfView.scaleFactor = fitScale
        }
    }

    private func scrollView(in v: UIView) -> UIScrollView? {
        for s in v.subviews {
            if let sv = s as? UIScrollView { return sv }
            if let sv = scrollView(in: s) { return sv }
        }
        return nil
    }
}

// MARK: - Page grid

/// Every page as a small picture, right to left like the book. Tap one to jump to it.
struct PageGrid: View {
    let url: URL
    let count: Int
    let current: Int
    let pick: (Int) -> Void
    @StateObject private var thumbs: Thumbnails
    @Environment(\.dismiss) private var dismiss

    init(url: URL, count: Int, current: Int, pick: @escaping (Int) -> Void) {
        self.url = url; self.count = count; self.current = current; self.pick = pick
        _thumbs = StateObject(wrappedValue: Thumbnails(url: url))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 18) {
                        ForEach(0..<count, id: \.self) { i in
                            Button { pick(i) } label: {
                                VStack(spacing: 6) {
                                    Thumb(thumbs: thumbs, index: i)
                                        .aspectRatio(0.7, contentMode: .fit)
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(i == current ? Theme.accent : .white.opacity(0.1), lineWidth: i == current ? 2.5 : 0.5))
                                    Text("\(i + 1)").font(.system(size: 13, weight: i == current ? .bold : .regular).monospacedDigit())
                                        .foregroundStyle(i == current ? Theme.accent : Theme.muted)
                                }
                            }
                            .buttonStyle(.plain)
                            .id(i)
                            .accessibilityLabel("Page \(i + 1)")
                        }
                    }
                    .padding(16)
                    .environment(\.layoutDirection, .rightToLeft)
                }
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            .background(Theme.bg)
            .navigationTitle("All pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

private struct Thumb: View {
    let thumbs: Thumbnails
    let index: Int
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.deep)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .task(id: index) { image = await thumbs.image(index) }
    }
}

/// Renders page pictures one at a time off the main thread, from its own copy of the PDF, and keeps them.
final class Thumbnails: ObservableObject, @unchecked Sendable {
    private let doc: PDFDocument?
    private let cache = NSCache<NSNumber, UIImage>()
    private let queue = DispatchQueue(label: "book.thumbnails", qos: .userInitiated)

    init(url: URL) {
        doc = PDFDocument(url: url)
        cache.countLimit = 300
    }

    func image(_ i: Int) async -> UIImage? {
        if let img = cache.object(forKey: i as NSNumber) { return img }
        return await withCheckedContinuation { cont in
            queue.async { [self] in
                if Task.isCancelled { cont.resume(returning: nil); return }
                if let img = cache.object(forKey: i as NSNumber) { cont.resume(returning: img); return }
                let img = doc?.page(at: i)?.thumbnail(of: CGSize(width: 220, height: 314), for: .mediaBox)
                if let img { cache.setObject(img, forKey: i as NSNumber) }
                cont.resume(returning: img)
            }
        }
    }
}
