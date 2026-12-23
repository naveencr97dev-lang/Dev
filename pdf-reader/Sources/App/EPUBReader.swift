import SwiftUI
import WebKit

/// Reads an EPUB in a web view, one chapter at a time. `reader.js` handles pages, places and highlights.
final class EPUBReader: Reader, WKNavigationDelegate, UIGestureRecognizerDelegate {
    private enum Target {
        case place(Position), id(String), end, match(String, Double)

        var json: [String: Any] {
            switch self {
            case .place(let p): return ["offset": p.offset ?? -1, "fraction": p.fraction]
            case .id(let id): return ["id": id]
            case .end: return ["end": true]
            case .match(let text, let f): return ["match": text, "matchFraction": f]
            }
        }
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
    private var section = 0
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

    private var info: EPUBInfo { book.epub ?? EPUBInfo(spine: [], spineSizes: [], toc: [], coverPath: nil) }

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
        section = min(max(place.section, 0), max(0, info.spine.count - 1))
        // Chapters are laid out to the screen, so wait until there is one.
        container.onResize = { [weak self] in
            guard let self else { return }
            self.container.onResize = nil
            Task { await self.start() }
        }
        return container
    }

    private func start() async {
        guard let shelf = library.shelf, !info.spine.isEmpty else {
            failure = "This EPUB can't be opened."
            isLoading = false
            return
        }
        let file = shelf.fileURL(book), id = bookID
        do {
            root = try await Task.detached(priority: .userInitiated) { try BookFiles.unpack(file, id: id) }.value
        } catch {
            failure = "This EPUB can't be opened: \(error.localizedDescription)"
            isLoading = false
            return
        }
        // Books shouldn't phone home: block anything that isn't in the book, and scripts it brings along.
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":".*","resource-type":["script"]},"action":{"type":"block"}}]"#
        if let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "folio", encodedContentRuleList: rules) {
            web?.configuration.userContentController.add(list)
        }
        load(section, .place(place))
    }

    override func close() {
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.navigationDelegate = nil
        web?.stopLoading()
    }

    // MARK: Chapters

    private func load(_ chapter: Int, _ target: Target) {
        guard let root, let web, info.spine.indices.contains(chapter) else { return }
        section = chapter
        loads += 1
        pending = target
        isTurningChapter = true
        web.alpha = 0
        web.loadFileURL(root.appendingPathComponent(info.spine[chapter]), allowingReadAccessTo: root)
    }

    private func show(_ chapter: Int, _ target: Target) {
        if chapter == section, !isTurningChapter { run("Folio.go(\(json(target.json)))") } else { load(chapter, target) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let next = section + 1 < info.spine.count ? "Next: " + book.sectionName(section + 1) : ""
        let highlights = highlightList()
        let options: [String: Any] = ["css": css, "paged": paged, "next": next, "highlights": highlights, "tidy": book.repairText,
                                      "load": loads, "width": webView.bounds.width, "height": webView.bounds.height,
                                      "target": (pending ?? .place(.start)).json]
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
        jump { show(chapter, fragment.map { .id($0) } ?? .place(.start)) }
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
            let p = Position(section: section, fraction: number("fraction"), offset: offset >= 0 ? offset : nil)
            let share = info.progress(chapter: p.section, fraction: p.fraction)
            moved(to: p, label: "\(book.sectionName(section)) · \(Int((share * 100).rounded(.down)))%")
        case "selection": hasSelection = (m["active"] as? NSNumber)?.boolValue ?? false
        case "highlight": tappedHighlight = (m["id"] as? String).flatMap(UUID.init(uuidString:))
        case "tap": tapped(at: number("x"))
        case "next": nextChapter()
        default: break
        }
    }

    private func nextChapter() { if section + 1 < info.spine.count { load(section + 1, .place(.start)) } }
    private func previousChapter() { if section > 0 { load(section - 1, .end) } }

    nonisolated func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    /// Swiping past the last or first page of a chapter moves to the next or previous one.
    @objc private func swiped(_ g: UISwipeGestureRecognizer) {
        guard paged, !isTurningChapter, !hasSelection else { return }
        if g.direction == .left, page >= pages - 1 { nextChapter() }
        if g.direction == .right, page <= 0 { previousChapter() }
    }

    // MARK: Reader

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

    override func move(to p: Position) { show(p.section, .place(p)) }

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

    override func open(_ item: ContentsItem) { show(item.section, item.fragment.map { .id($0) } ?? .place(.start)) }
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

    override func highlightSelection(_ color: HighlightColor) async -> Highlight? {
        guard let web, let s = try? await web.evaluateJavaScript("Folio.selection()") as? [String: Any],
              let start = (s["start"] as? NSNumber)?.intValue, let end = (s["end"] as? NSNumber)?.intValue,
              let text = s["text"] as? String else { return nil }
        let h = Highlight(section: section, quote: text, color: color, start: start, end: end)
        library.update(bookID) { $0.highlights.append(h) }
        return h
    }

    override func clearSelection() {
        run("Folio.clearSelection()")
        hasSelection = false
    }

    private func highlightList() -> [[String: Any]] {
        book.highlights(in: section).compactMap { h in
            guard let start = h.start, let end = h.end else { return nil }
            return ["id": h.id.uuidString, "start": start, "end": end, "color": h.color.rawValue]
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
