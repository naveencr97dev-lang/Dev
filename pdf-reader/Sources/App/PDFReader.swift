import PDFKit
import SwiftUI

/// Reads a PDF with PDFKit. The file itself is never changed; highlights are drawn on top.
final class PDFReader: Reader, UIGestureRecognizerDelegate {
    let pdf = PDFView()
    private let container = SizedView()
    private let tint = UIView()
    private var document: PDFDocument?
    private var password: String?
    private var observers: [NSObjectProtocol] = []
    private var scrollWatch: NSKeyValueObservation?
    private var settle: Task<Void, Never>?
    private var drawn: [UUID: [(PDFPage, PDFAnnotation)]] = [:]
    /// The crop boxes the file came with, so trimming can be undone and places don't shift.
    private var fullBoxes: [Int: CGRect] = [:]
    private var trimTask: Task<Void, Never>?
    private var paged: Bool?
    /// Ignores movement caused by our own layout changes.
    private(set) var isPlacing = false
    /// The screen was touched since we last placed the page, so movement may be the reader's own.
    private var touched = false
    private var isReady = false

    var url: URL { library.shelf!.fileURL(book) }

    override var isPaged: Bool { library.settings.pagedPDF }
    private var outline: [ContentsItem] = []
    private(set) var hasPassword = false
    private var writtenPages = false
    override var hasText: Bool { !hasPassword && !needsPassword && writtenPages }

    override func makeView() -> UIView {
        guard document == nil else { return container }
        container.addSubview(pdf)
        container.addSubview(tint)
        for v in [pdf, tint] {
            v.frame = container.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        }
        tint.isUserInteractionEnabled = false
        pdf.pageShadowsEnabled = false
        pdf.accessibilityIdentifier = "pdf"
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        container.addGestureRecognizer(tap)

        guard let doc = PDFDocument(url: url) else {
            failure = "This PDF can't be opened. Restoring a backup may fix it."
            isLoading = false
            return container
        }
        document = doc
        if doc.isLocked { needsPassword = true; hasPassword = true; isLoading = false } else { show() }
        return container
    }

    override func unlock(_ password: String) {
        guard let document, document.unlock(withPassword: password) else {
            needsPassword = true
            return
        }
        self.password = password
        needsPassword = false
        show()
    }

    private func show() {
        guard let document else { return }
        if document.pageCount != book.sectionCount, document.pageCount > 0 {
            library.update(bookID) { $0.sectionCount = document.pageCount }
        }
        pdf.document = document
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .PDFViewPageChanged, object: pdf, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settleSoon() }
            },
            center.addObserver(forName: .PDFViewSelectionChanged, object: pdf, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.selectionChanged() }
            },
        ]
        outline = Self.outline(document)
        writtenPages = PrintText.hasWords(document)
        Self.hideMarks(document)
        drawHighlights()
        container.onResize = { [weak self] in self?.resized() }
        container.onTouch = { [weak self] in self?.touched = true }
        isLoading = false
        isReady = true
        if container.bounds.width > 1 { resized() }
        applyTrim()
    }

    /// Highlights saved in the file by another app. The file isn't changed, they just aren't shown.
    private static func hideMarks(_ doc: PDFDocument) {
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)?.annotations ?? [] where ["Highlight", "Underline", "StrikeOut", "Squiggly"].contains(a.type ?? "") {
                a.shouldDisplay = false
            }
        }
    }

    override func chapterName(at p: Position) -> String { Self.chapterName(outline, p.section) ?? book.title }

    static func chapterName(_ outline: [ContentsItem], _ page: Int) -> String? { outline.last { $0.section <= page }?.title }

    /// Updates the bottom bar for the page on screen.
    private func named(_ page: Int) {
        label = pageLabel(page)
        pageText = label
        chapter = chapterName(at: Position(section: page))
        let end = outline.first { $0.section > page }?.section ?? document?.pageCount ?? book.sectionCount
        left = outline.isEmpty ? "" : Self.leftInChapter(end - 1 - page)
    }

    override func close() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        scrollWatch = nil
        settle?.cancel()
        trimTask?.cancel()
    }

    // MARK: Look

    override func apply(_ settings: ReaderSettings, dark: Bool) {
        let palette = ReaderCSS.palette(settings.theme, systemDark: dark)
        // PDF pages are pictures: dark themes invert them, sepia tints them.
        if palette.isDark {
            tint.isHidden = false
            tint.backgroundColor = .white
            tint.layer.compositingFilter = "differenceBlendMode"
        } else if settings.theme == .sepia {
            tint.isHidden = false
            tint.backgroundColor = UIColor(Color(hex: palette.background))
            tint.layer.compositingFilter = "multiplyBlendMode"
        } else {
            tint.isHidden = true
        }
        pdf.backgroundColor = palette.isDark || settings.theme == .sepia ? .white : UIColor(white: 0.93, alpha: 1)
        if paged != settings.pagedPDF {
            paged = settings.pagedPDF
            setMode()
        }
    }

    private func setMode() {
        placing {
            if paged == true {
                pdf.displayMode = .singlePage
                pdf.displayDirection = .horizontal
                pdf.usePageViewController(true, withViewOptions: nil)
            } else {
                pdf.usePageViewController(false, withViewOptions: nil)
                pdf.displayMode = .singlePageContinuous
                pdf.displayDirection = .vertical
            }
        }
        watchScrolling()
    }

    private func scrollView() -> UIScrollView? {
        func find(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView { return s }
            for c in v.subviews { if let s = find(c) { return s } }
            return nil
        }
        return find(pdf)
    }

    private func watchScrolling() {
        scrollWatch = scrollView()?.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.settleSoon() }
        }
    }

    // MARK: Place

    /// Runs a layout change, then returns to the same place.
    private func placing(_ change: () -> Void) {
        let keep = place
        isPlacing = true
        change()
        restore(keep)
    }

    private func resized() {
        guard isReady else { return }
        placing {}
        watchScrolling()
    }

    private func restore(_ p: Position) {
        guard isReady, container.bounds.width > 1, let document,
              let page = document.page(at: min(max(p.section, 0), document.pageCount - 1)) else {
            isPlacing = false
            return
        }
        isPlacing = true
        settle?.cancel()
        pdf.layoutIfNeeded()
        let fit = pdf.scaleFactorForSizeToFit
        if fit > 0 {
            pdf.minScaleFactor = fit * 0.99
            pdf.maxScaleFactor = max(fit * 6, 4)
            if let zoom = p.zoom, zoom > 1.02 { pdf.scaleFactor = fit * zoom } else { pdf.autoScales = true }
        }
        pdf.layoutDocumentView()
        let full = fullBox(page, p.section), shown = page.bounds(for: .cropBox)
        let point = CGPoint(x: p.zoom == nil ? shown.minX : full.minX + full.width * (p.x ?? 0),
                            y: min(shown.maxY, full.maxY - full.height * p.fraction))
        show(page, at: point)
        place = p
        named(p.section)
        touched = false
        // PDFKit goes on laying out for a while and can drift. Hold the place until it stays put,
        // or the reader moves. Until then nothing is saved, so closing early keeps the right place.
        settle = Task { [weak self] in
            var calm = 0
            for round in 0..<15 where calm < 4 {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                let away = self.isAway(from: p)
                if self.touched {
                    if away { break }
                    calm += 1
                } else {
                    if away || round == 0 { self.show(page, at: point) }
                    // Some places can't be reached exactly, such as the foot of the last page.
                    calm = away && !self.isAway(from: p) ? 0 : calm + 1
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.isPlacing = false
            if self.touched { self.settleSoon() }
        }
    }

    /// Goes to a point, then makes sure it really is at the top of the screen.
    private func show(_ page: PDFPage, at point: CGPoint) {
        pdf.go(to: PDFDestination(page: page, at: point))
        guard paged != true, let scroll = scrollView() else { return }
        pdf.layoutIfNeeded()
        let off = pdf.convert(point, from: page).y
        let lowest = -scroll.adjustedContentInset.top
        let highest = max(lowest, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let y = min(highest, max(lowest, scroll.contentOffset.y + off))
        if abs(y - scroll.contentOffset.y) > 1 { scroll.contentOffset.y = y }
    }

    private func isAway(from p: Position) -> Bool {
        guard let now = currentPlace() else { return false }
        return now.section != p.section || abs(now.fraction - p.fraction) > 0.01
    }

    private func fullBox(_ page: PDFPage, _ index: Int) -> CGRect { fullBoxes[index] ?? page.bounds(for: .cropBox) }

    private func pageLabel(_ i: Int) -> String { "Page \(i + 1) of \(document?.pageCount ?? book.sectionCount)" }

    private func settleSoon() {
        guard isReady, !isPlacing else { return }
        if let page = pdf.currentPage, let document { named(document.index(for: page)) }
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.capture() }
        }
    }

    override func capture() {
        // Just after a rotation the page is still laid out for the old size, and the place would be wrong.
        guard isReady, !isPlacing, container.isLaidOut, let document, let p = currentPlace() else { return }
        let shown = pdf.currentPage.map { document.index(for: $0) } ?? p.section
        named(shown)
        moved(to: p, label: pageLabel(shown))
    }

    private func currentPlace() -> Position? {
        guard let document, pdf.bounds.width > 1 else { return nil }
        if paged == true {
            guard let page = pdf.currentPage else { return nil }
            return Position(section: document.index(for: page))
        }
        // The end of the last page counts as finished, even though the top of the screen shows the page before.
        let last = document.pageCount - 1
        let bottom = CGPoint(x: pdf.bounds.midX, y: pdf.bounds.maxY - 2)
        if last > 0, let page = pdf.page(for: bottom, nearest: true), document.index(for: page) == last,
           pdf.convert(bottom, to: page).y <= page.bounds(for: .cropBox).minY + 4 {
            return Position(section: last)
        }
        let corner = CGPoint(x: 1, y: 1)
        guard let page = pdf.page(for: corner, nearest: true) else { return nil }
        let index = document.index(for: page), full = fullBox(page, index), point = pdf.convert(corner, to: page)
        let fraction = min(1, max(0, (full.maxY - point.y) / full.height))
        let fit = pdf.scaleFactorForSizeToFit, zoom = fit > 0 ? pdf.scaleFactor / fit : 1
        guard zoom > 1.02 else { return Position(section: index, fraction: fraction) }
        return Position(section: index, fraction: fraction, zoom: zoom, x: max(0, (point.x - full.minX) / full.width))
    }

    override func move(to position: Position) { restore(position); library.setPlace(position, in: bookID) }

    override func turn(_ direction: Int) {
        if paged == true {
            settle?.cancel()
            isPlacing = false
            if direction > 0 { pdf.goToNextPage(nil) } else { pdf.goToPreviousPage(nil) }
        } else {
            guard let document, let page = pdf.currentPage else { return }
            let next = document.index(for: page) + direction
            if (0..<document.pageCount).contains(next) { move(to: Position(section: next, zoom: place.zoom, x: place.x)) }
        }
    }

    override func position(at share: Double) -> Position {
        Position(section: Int((Double(max(0, book.sectionCount - 1)) * share).rounded()))
    }

    // MARK: Trim margins

    override func applyTrim() {
        guard isReady, let document else { return }
        trimTask?.cancel()
        guard book.trimMargins else {
            guard !fullBoxes.isEmpty else { return }
            placing {
                for (i, box) in fullBoxes { document.page(at: i)?.setBounds(box, for: .cropBox) }
                fullBoxes = [:]
                pdf.layoutDocumentView()
            }
            return
        }
        guard fullBoxes.isEmpty else { return }
        let url = url, password = password
        trimTask = Task { [weak self] in
            let insets = await Task.detached(priority: .userInitiated) { Self.margins(url, password) }.value
            guard let self, !Task.isCancelled, self.book.trimMargins else { return }
            self.placing {
                for i in 0..<document.pageCount {
                    // Rotated pages have their sides in a different order; leave them alone.
                    guard let page = document.page(at: i), page.rotation % 360 == 0 else { continue }
                    let box = page.bounds(for: .cropBox), m = insets[i % 2]
                    self.fullBoxes[i] = box
                    page.setBounds(CGRect(x: box.minX + box.width * m.left, y: box.minY + box.height * m.bottom,
                                          width: box.width * (1 - m.left - m.right), height: box.height * (1 - m.top - m.bottom)), for: .cropBox)
                }
                self.pdf.layoutDocumentView()
            }
        }
    }

    /// Margins for left-hand and right-hand pages, from a sample across the book.
    nonisolated static func margins(_ url: URL, _ password: String?) -> [MarginTrim.Insets] {
        guard let doc = PDFDocument(url: url) else { return [.none, .none] }
        if let password { _ = doc.unlock(withPassword: password) }
        var found: [[MarginTrim.Insets]] = [[], []]
        let step = max(1, doc.pageCount / 24) | 1   // Odd, so both sides are sampled.
        // The cover usually runs to the edges, so it doesn't count.
        for i in stride(from: doc.pageCount > 4 ? 1 : 0, to: doc.pageCount, by: step) {
            guard let page = doc.page(at: i), page.rotation % 360 == 0, let gray = gray(page) else { continue }
            if let m = MarginTrim.insets(gray: gray.0, width: gray.1, height: gray.2) { found[i % 2].append(m) }
        }
        return found.map { MarginTrim.combine($0) }
    }

    nonisolated static func gray(_ page: PDFPage) -> ([UInt8], Int, Int)? {
        let box = page.bounds(for: .cropBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let w = 240, h = min(1000, max(8, Int(240 * box.height / box.width)))
        var pixels = [UInt8](repeating: 255, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.scaleBy(x: CGFloat(w) / box.width, y: CGFloat(h) / box.height)
            page.draw(with: .cropBox, to: c)
            return true
        }
        return ok ? (pixels, w, h) : nil
    }

    // MARK: Touch

    nonisolated func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        guard isReady, !hasSelection else { return }
        let spot = g.location(in: pdf)
        if let page = pdf.page(for: spot, nearest: false), let document {
            let point = pdf.convert(spot, to: page), index = document.index(for: page)
            if let hit = book.highlights(in: index).last(where: { h in
                (h.rects ?? []).contains { CGRect($0).insetBy(dx: -2, dy: -2).contains(point) }
            }) {
                tappedHighlight = hit.id
                return
            }
            // PDFKit follows links itself.
            if page.annotation(at: point)?.type == "Link" { jump {}; return }
        }
        tapped(at: spot.x / max(1, pdf.bounds.width))
    }

    // MARK: Highlights

    private func selectionChanged() {
        hasSelection = !(pdf.currentSelection?.string ?? "").trimmed.isEmpty
    }

    override func clearSelection() {
        pdf.clearSelection()
        hasSelection = false
    }

    override func highlightSelection(_ color: HighlightColor) async -> Highlight? {
        guard let document, let selection = pdf.currentSelection else { return nil }
        let lines = selection.selectionsByLine()
        var made: [Highlight] = []
        for page in selection.pages {
            let mine = lines.filter { $0.pages.contains(page) }
            let quote = mine.compactMap(\.string).joined(separator: " ").collapsed
            let rects = mine.map { PageRect($0.bounds(for: page)) }.filter { $0.width > 0.5 && $0.height > 0.5 }
            if quote.isEmpty || rects.isEmpty { continue }
            // Where the words are in the page's text, for reading it as text.
            let ranges = (0..<selection.numberOfTextRanges(on: page)).map { selection.range(at: $0, on: page) }.filter { $0.length > 0 }
            made.append(Highlight(section: document.index(for: page), quote: quote, color: color, rects: rects,
                                  start: ranges.map(\.location).min(), end: ranges.map { $0.location + $0.length }.max()))
        }
        guard !made.isEmpty else { return nil }
        library.update(bookID) { $0.highlights += made }
        return made.first
    }

    override func drawHighlights() {
        guard let document else { return }
        for (page, a) in drawn.values.flatMap({ $0 }) { page.removeAnnotation(a) }
        drawn = [:]
        for h in book.highlights {
            guard let page = document.page(at: h.section) else { continue }
            drawn[h.id] = (h.rects ?? []).map { r in
                let a = PDFAnnotation(bounds: CGRect(r), forType: .highlight, withProperties: nil)
                a.color = h.color.uiColor.withAlphaComponent(0.5)
                page.addAnnotation(a)
                return (page, a)
            }
        }
    }

    override func open(_ highlight: Highlight) {
        guard let page = document?.page(at: highlight.section) else { return }
        let full = fullBox(page, highlight.section)
        let top = (highlight.rects ?? []).map { $0.y + $0.height }.max() ?? full.maxY
        move(to: Position(section: highlight.section, fraction: min(1, max(0, (full.maxY - top - 60) / full.height))))
    }

    // MARK: Contents and search

    override func contents() -> [ContentsItem] { outline }

    nonisolated static func outline(_ document: PDFDocument) -> [ContentsItem] {
        guard let root = document.outlineRoot else { return [] }
        var out: [ContentsItem] = []
        func walk(_ node: PDFOutline, _ level: Int) {
            // Damaged files can nest forever.
            guard level < 12 else { return }
            for i in 0..<node.numberOfChildren where out.count < 5000 {
                guard let child = node.child(at: i) else { continue }
                let page = child.destination?.page ?? (child.action as? PDFActionGoTo)?.destination.page
                if let title = child.label?.collapsed.nilIfEmpty, let page {
                    out.append(ContentsItem(title: title, level: level, section: document.index(for: page)))
                }
                walk(child, level + 1)
            }
        }
        walk(root, 0)
        return out
    }

    override func open(_ item: ContentsItem) { move(to: Position(section: item.section)) }

    override func search(_ query: String) async -> [SearchHit] { await Self.search(query, url, password) }

    static func search(_ query: String, _ url: URL, _ password: String?) async -> [SearchHit] {
        let work = Task.detached(priority: .userInitiated) { () -> [SearchHit] in
            guard let doc = PDFDocument(url: url) else { return [] }
            if let password { _ = doc.unlock(withPassword: password) }
            var hits: [SearchHit] = []
            for i in 0..<doc.pageCount {
                if Task.isCancelled || hits.count >= 300 { break }
                autoreleasepool {
                    if let text = doc.page(at: i)?.string?.collapsed {
                        hits += BookSearch.find(query, in: text, section: i, limit: 300 - hits.count)
                    }
                }
            }
            return hits
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    override func open(_ hit: SearchHit) {
        guard let page = document?.page(at: hit.section), let text = page.string else { return }
        let words = hit.match.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        let found = (try? NSRegularExpression(pattern: words.joined(separator: "\\s+")))?.matches(in: text, range: whole) ?? []
        // Line breaks shift the count a little, so take the match nearest to where the search found it.
        func gap(_ r: NSRange) -> Double { abs(Double(r.location) / Double(max(1, whole.length)) - hit.fraction) }
        guard let best = found.map(\.range).min(by: { gap($0) < gap($1) }), let selection = page.selection(for: best) else {
            move(to: Position(section: hit.section))
            return
        }
        let full = fullBox(page, hit.section), top = selection.bounds(for: page).maxY
        move(to: Position(section: hit.section, fraction: min(1, max(0, (full.maxY - top - 120) / full.height))))
        selection.color = .systemOrange
        pdf.highlightedSelections = [selection]
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.pdf.highlightedSelections = nil
        }
    }
}

extension PageRect {
    init(_ r: CGRect) { self.init(x: r.minX, y: r.minY, width: r.width, height: r.height) }
}

extension CGRect {
    init(_ r: PageRect) { self.init(x: r.x, y: r.y, width: r.width, height: r.height) }
}
