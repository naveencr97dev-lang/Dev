import SwiftUI
import WebKit

/// Reads an EPUB in a web view, one chapter at a time. `reader.js` handles pages, places and highlights.
class EPUBReader: Reader, WKNavigationDelegate, UIGestureRecognizerDelegate {
    enum Target {
        /// A place as the book counts them.
        case place(Position)
        case start, id(String), end, match(String, Double)
        /// Worked out once the chapter has been prepared.
        case later(@MainActor () -> [String: Any])
    }

    /// Passes page messages on without keeping the reader alive.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var reader: EPUBReader?
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any] ?? [:]
            MainActor.assumeIsolated { reader?.receive(body) }
        }
    }

    private let container = SizedView()
    private(set) var web: WKWebView?
    private var root: URL?
    /// The chapter on screen, as a web page.
    private(set) var section = 0
    private var pending: Target?
    private var css = ""
    private var paged = true
    private(set) var page = 0, pages = 1
    /// True between asking for a chapter and showing it.
    private var isTurningChapter = false
    /// Counts chapter loads, so a late message from the chapter before isn't taken for this one.
    private var loads = 0
    /// The styles and highlights the chapter was opened with.
    private var openedWith = (css: "", paged: true, highlights: "")

    // MARK: What a book read this way has to provide. A PDF read as text has its own answers.

    var info: EPUBInfo { book.epub ?? EPUBInfo(spine: [], spineSizes: [], toc: [], coverPath: nil) }
    var repairs: Bool { book.repairText }
    /// Gets the book ready and gives the folder its chapters are in.
    func prepare() async throws -> URL {
        guard let shelf = library.shelf else { throw CocoaError(.fileNoSuchFile) }
        let file = shelf.fileURL(book), id = bookID
        return try await Task.detached(priority: .userInitiated) { try BookFiles.unpack(file, id: id) }.value
    }
    func isPrepared(_ chapter: Int) -> Bool { true }
    func prepare(_ chapter: Int) async throws {}
    func didOpen(_ chapter: Int) {}
    func webChapter(for p: Position) -> Int { p.section }
    /// Between a place in the book and one in the chapter's web page.
    func inner(_ p: Position) -> Position { p }
    func outer(_ p: Position) -> Position { p }
    func nextName(after chapter: Int) -> String { book.sectionName(chapter + 1) }
    func screensLeft(_ left: Int, screens: Int, in chapter: Int) -> Int { left }

    private func json(_ target: Target) -> [String: Any] {
        switch target {
        case .place(let p):
            let q = inner(p)
            return ["offset": q.offset ?? -1, "fraction": q.fraction]
        case .start: return ["offset": -1, "fraction": 0]
        case .id(let id): return ["id": id]
        case .end: return ["end": true]
        case .match(let text, let f): return ["match": text, "matchFraction": f]
        case .later(let make): return make()
        }
    }

    // MARK: Setup

    override func makeView() -> UIView {
        guard web == nil else { return container }
        let config = WKWebViewConfiguration()
        for name in ["tidy", "reader"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "js"), let js = try? String(contentsOf: url, encoding: .utf8) {
                config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            }
        }
        let relay = Relay()
        relay.reader = self
        config.userContentController.add(relay, name: "folio")
        config.dataDetectorTypes = []
        let v = WKWebView(frame: .zero, configuration: config)
        v.navigationDelegate = self
        v.isOpaque = false
        v.backgroundColor = .clear
        v.allowsLinkPreview = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        v.scrollView.showsHorizontalScrollIndicator = false
        v.scrollView.bounces = false
        v.alpha = 0
        v.accessibilityIdentifier = "epub"
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.delegate = self
            v.addGestureRecognizer(swipe)
        }
        v.frame = container.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(v)
        web = v
        // Chapters are laid out to the screen, so wait until there is one.
        container.onResize = { [weak self] in
            guard let self else { return }
            self.container.onResize = nil
            Task { await self.start() }
        }
        return container
    }

    private func start() async {
        do {
            root = try await prepare()
        } catch {
            failure = "This book can't be opened: \(error.localizedDescription)"
            isLoading = false
            return
        }
        guard !info.spine.isEmpty else {
            failure = "This book has no text to show."
            isLoading = false
            return
        }
        // Books shouldn't phone home: block anything that isn't in the book, and scripts it brings along.
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":".*","resource-type":["script"]},"action":{"type":"block"}}]"#
        if let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "folio", encodedContentRuleList: rules) {
            web?.configuration.userContentController.add(list)
        }
        load(min(max(webChapter(for: place), 0), info.spine.count - 1), .place(place))
    }

    override func close() {
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.navigationDelegate = nil
        web?.stopLoading()
    }

    // MARK: Chapters

    private func load(_ chapter: Int, _ target: Target, attempt: Int = 1) {
        guard let root, let web, info.spine.indices.contains(chapter) else { return }
        section = chapter
        loads += 1
        pending = target
        isTurningChapter = true
        web.alpha = 0
        let page = root.appendingPathComponent(info.spine[chapter]), number = loads
        // The web view can fail to answer when the phone is very busy. Try again rather than wait forever.
        func start() {
            web.loadFileURL(page, allowingReadAccessTo: root)
            guard attempt < 4 else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(8 * attempt))
                guard let self, number == self.loads, self.isTurningChapter, self.failure == nil else { return }
                self.load(chapter, target, attempt: attempt + 1)
            }
        }
        if isPrepared(chapter) {
            start()
            return
        }
        web.stopLoading()
        isLoading = true
        Task {
            do { try await prepare(chapter) } catch {
                if number == loads { failed(error) }
                return
            }
            // Another chapter may have been asked for meanwhile.
            if number == loads { start() }
        }
    }

    func show(_ chapter: Int, _ target: Target) {
        if chapter == section, !isTurningChapter { run("Folio.go(\(json(json(target))))") } else { load(chapter, target) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let next = section + 1 < info.spine.count ? "Next: " + nextName(after: section) : ""
        let highlights = highlightList()
        let options: [String: Any] = ["css": css, "paged": paged, "next": next, "highlights": highlights, "tidy": repairs,
                                      "load": loads, "width": webView.bounds.width, "height": webView.bounds.height,
                                      "target": json(pending ?? .start)]
        pending = nil
        openedWith = (css, paged, json(highlights))
        webView.scrollView.isPagingEnabled = paged
        webView.evaluateJavaScript("Folio.open(\(json(options)))") { [weak self] _, error in
            MainActor.assumeIsolated {
                if let error { self?.failed(error) }
            }
        }
    }

    /// The chapter is laid out for the screen and at the right place.
    private func opened() {
        isTurningChapter = false
        isLoading = false
        web?.alpha = 1
        didOpen(section)
        // Changed while the chapter was opening.
        if openedWith.css != css || openedWith.paged != paged {
            web?.scrollView.isPagingEnabled = paged
            run("Folio.setStyle(\(json(css)), \(paged))")
        }
        let highlights = json(highlightList())
        if openedWith.highlights != highlights { run("Folio.setHighlights(\(highlights))") }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        // Starting another chapter cancels the one before it; that isn't a failure.
        if (error as NSError).code == NSURLErrorCancelled { return }
        isTurningChapter = false
        isLoading = false
        web?.alpha = 1
        failure = "This chapter can't be shown: \(error.localizedDescription)"
    }

    /// iOS can stop the page while the app is in the background; load it again where you were.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load(section, .place(place)) }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.navigationType == .linkActivated, let url = action.request.url else {
            decisionHandler(action.request.url?.isFileURL == true || action.targetFrame?.isMainFrame == false ? .allow : .cancel)
            return
        }
        decisionHandler(.cancel)
        guard url.isFileURL, let root else {
            UIApplication.shared.open(url)
            return
        }
        let base = root.resolvingSymlinksInPath().path, path = url.resolvingSymlinksInPath().path
        guard path.hasPrefix(base), let chapter = info.spineIndex(of: String(path.dropFirst(base.count))) else { return }
        let fragment = url.fragment.map { $0.removingPercentEncoding ?? $0 }
        jump { show(chapter, fragment.map { .id($0) } ?? .start) }
    }

    // MARK: Messages from the page

    private func receive(_ m: [String: Any]) {
        func number(_ key: String) -> Double { (m[key] as? NSNumber)?.doubleValue ?? 0 }
        switch m["type"] as? String {
        case "opened": if Int(number("load")) == loads { opened() }
        case "place":
            guard !isTurningChapter else { return }
            page = Int(number("page"))
            pages = Int(number("pages"))
            let offset = Int(number("offset"))
            let p = outer(Position(section: section, fraction: number("fraction"), offset: offset >= 0 ? offset : nil))
            chapter = chapterName(at: p)
            pageText = pageName(at: p)
            left = Self.leftInChapter(screensLeft(Int(number("left")), screens: pages, in: section))
            moved(to: p, label: placeLabel(p))
        case "selection": hasSelection = (m["active"] as? NSNumber)?.boolValue ?? false
        case "highlight": tappedHighlight = (m["id"] as? String).flatMap(UUID.init(uuidString:))
        case "tap": tapped(at: number("x"))
        case "next": nextChapter()
        default: break
        }
    }

    private func nextChapter() { if section + 1 < info.spine.count { load(section + 1, .start) } }
    private func previousChapter() { if section > 0 { load(section - 1, .end) } }

    nonisolated func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    /// Swiping past the last or first page of a chapter moves to the next or previous one.
    @objc private func swiped(_ g: UISwipeGestureRecognizer) {
        guard paged, !isTurningChapter, !hasSelection else { return }
        if g.direction == .left, page >= pages - 1 { nextChapter() }
        if g.direction == .right, page <= 0 { previousChapter() }
    }

    // MARK: Reader

    func placeLabel(_ p: Position) -> String {
        "\(book.sectionName(p.section)) · \(Int((info.progress(chapter: p.section, fraction: p.fraction) * 100).rounded(.down)))%"
    }

    /// EPUBs have no pages of their own. These come from the amount of text, so they stay the same at any text size.
    override func pageName(at p: Position) -> String {
        let total = max(1, info.spineSizes.reduce(0, +) / 2000)
        return "Page \(1 + Int((info.progress(chapter: p.section, fraction: p.fraction) * Double(total - 1)).rounded(.down))) of \(total)"
    }

    override func apply(_ settings: ReaderSettings, dark: Bool) {
        let new = ReaderCSS.css(settings, systemDark: dark)
        guard new != css else { return }
        css = new
        paged = settings.pagedEPUB
        guard web?.url != nil, !isTurningChapter else { return }
        web?.scrollView.isPagingEnabled = paged
        run("Folio.setStyle(\(json(css)), \(paged))")
    }

    /// Loads the chapter again, at the same place.
    override func applyRepair() { load(section, .place(place)) }

    override func move(to p: Position) { show(webChapter(for: p), .place(p)) }

    override func turn(_ direction: Int) {
        guard !isTurningChapter else { return }
        web?.evaluateJavaScript("Folio.turn(\(direction))") { [weak self] moved, _ in
            MainActor.assumeIsolated {
                guard (moved as? NSNumber)?.boolValue == false else { return }
                if direction > 0 { self?.nextChapter() } else { self?.previousChapter() }
            }
        }
    }

    override func position(at share: Double) -> Position { info.place(at: share) }

    override func contents() -> [ContentsItem] {
        info.toc.compactMap { e in
            info.spineIndex(of: e.path).map { ContentsItem(title: e.title, level: e.level, section: $0, fragment: e.fragment) }
        }
    }

    override func open(_ item: ContentsItem) { show(item.section, item.fragment.map { .id($0) } ?? .start) }
    override func open(_ h: Highlight) { show(h.section, .place(Position(section: h.section, offset: h.start))) }
    override func open(_ hit: SearchHit) { show(hit.section, .match(hit.match, hit.fraction)) }

    override func search(_ query: String) async -> [SearchHit] {
        guard let root else { return [] }
        let spine = info.spine
        let work = Task.detached(priority: .userInitiated) { () -> [SearchHit] in
            var hits: [SearchHit] = []
            for (i, path) in spine.enumerated() {
                if Task.isCancelled || hits.count >= 300 { break }
                guard let data = try? Data(contentsOf: root.appendingPathComponent(path)) else { continue }
                let text = HTMLText.plain(String(decoding: data, as: UTF8.self))
                hits += BookSearch.find(query, in: text, section: i, limit: 300 - hits.count)
            }
            return hits
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    /// Saves a selection made in the chapter on screen.
    func save(_ range: Range<Int>, _ text: String, _ color: HighlightColor) async -> Highlight? {
        let h = Highlight(section: section, quote: text, color: color, start: range.lowerBound, end: range.upperBound)
        library.update(bookID) { $0.highlights.append(h) }
        return h
    }

    override func highlightSelection(_ color: HighlightColor) async -> Highlight? {
        guard let web, let s = try? await web.evaluateJavaScript("Folio.selection()") as? [String: Any],
              let start = (s["start"] as? NSNumber)?.intValue, let end = (s["end"] as? NSNumber)?.intValue,
              start < end, let text = s["text"] as? String else { return nil }
        return await save(start..<end, text, color)
    }

    override func clearSelection() {
        run("Folio.clearSelection()")
        hasSelection = false
    }

    /// The highlights in a chapter and where they are in its text.
    func highlights(inChapter chapter: Int) -> [(Highlight, Range<Int>)] {
        book.highlights(in: chapter).compactMap { h in
            guard let start = h.start, let end = h.end, start < end else { return nil }
            return (h, start..<end)
        }
    }

    private func highlightList() -> [[String: Any]] {
        highlights(inChapter: section).map { h, r in
            ["id": h.id.uuidString, "start": r.lowerBound, "end": r.upperBound, "color": h.color.rawValue]
        }
    }

    override func drawHighlights() {
        guard !isTurningChapter else { return }
        run("Folio.setHighlights(\(json(highlightList())))")
    }

    private func run(_ js: String) { web?.evaluateJavaScript(js, completionHandler: nil) }

    private func json(_ value: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) else { return "null" }
        return String(decoding: d, as: UTF8.self)
    }
}
