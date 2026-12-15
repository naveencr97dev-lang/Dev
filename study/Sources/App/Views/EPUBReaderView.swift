import SwiftUI
import WebKit
import UIKit

/// Forwards script messages without the user content controller retaining the reader.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: EPUBController?
    init(_ target: EPUBController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        MainActor.assumeIsolated { target?.handle(body) }
    }
}

/// Drives one EPUB in a WKWebView: chapters, look, highlights, links and progress.
@MainActor
final class EPUBController: NSObject, ObservableObject, WKNavigationDelegate {
    let root: URL
    let info: EPUBInfo
    let sourceID: UUID
    weak var store: StudyStore?
    var webView: WKWebView?

    @Published var chapter = 0
    @Published var fraction = 0.0
    @Published var hasSelection = false
    @Published var tappedHighlight: UUID?

    private var pending: ReaderTarget?
    private var storedFraction = -1.0
    private var css = ""
    private var lastActivity = Date()
    private var chapterTexts: [(index: Int, text: String)]?

    init(root: URL, info: EPUBInfo, sourceID: UUID) {
        self.root = root
        self.info = info
        self.sourceID = sourceID
    }

    var chapterTitle: String { info.title(forChapter: chapter) ?? "Section \(chapter + 1)" }
    var bookProgress: Double { info.progress(chapter: chapter, fraction: fraction) }

    func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        let content = WKUserContentController()
        if let url = Bundle.main.url(forResource: "reader", withExtension: "js"),
           let js = try? String(contentsOf: url, encoding: .utf8) {
            content.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        content.add(WeakScriptHandler(self), name: "recall")
        config.userContentController = content
        config.dataDetectorTypes = []
        let v = WKWebView(frame: .zero, configuration: config)
        v.navigationDelegate = self
        v.isOpaque = false
        v.allowsLinkPreview = false
        v.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView = v
        return v
    }

    func teardown() {
        noteActivity()
        store?.setChapter(chapter, fraction: fraction, of: sourceID)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "recall")
        webView?.navigationDelegate = nil
    }

    // MARK: Navigation

    func open(_ target: ReaderTarget) {
        let c = min(max(target.location, 0), info.spine.count - 1)
        if c == chapter, webView?.url != nil {
            pending = nil
            apply(target)
            return
        }
        chapter = c
        fraction = target.fraction ?? 0
        storedFraction = fraction
        pending = target
        let url = root.appendingPathComponent(info.spine[c])
        webView?.loadFileURL(url, allowingReadAccessTo: root)
        store?.setChapter(c, fraction: fraction, of: sourceID)
    }

    func next() { if chapter + 1 < info.spine.count { open(ReaderTarget(location: chapter + 1)) } }
    func previous() { if chapter > 0 { open(ReaderTarget(location: chapter - 1)) } }

    private func apply(_ t: ReaderTarget) {
        if let text = t.findText {
            run("Recall.find(\(json(text)), \(t.occurrence))")
        } else if let frag = t.fragment {
            run("Recall.scrollToId(\(json(frag)))")
        } else if let f = t.fraction {
            run("Recall.scrollToFraction(\(f))")
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        run("Recall.setStyle(\(json(css)))")
        refreshHighlights()
        let next = chapter + 1 < info.spine.count ? "Next: " + (info.title(forChapter: chapter + 1) ?? "Section \(chapter + 2)") : ""
        run("Recall.setNext(\(json(next)))")
        // Images can change the page height after load; apply the position once more a moment later.
        if let t = pending {
            apply(t)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                if self?.pending == t { self?.apply(t) }
                self?.pending = nil
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL {
            // Compare real paths: the web view may report /private/var where we stored /var.
            let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            if path.hasPrefix(rootPath) {
                let rel = String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if let i = info.spineIndex(of: rel) {
                    open(ReaderTarget(location: i, fragment: url.fragment))
                }
            }
        } else {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    // MARK: Page script

    func handle(_ body: Any) {
        guard let msg = body as? [String: Any], let type = msg["type"] as? String else { return }
        switch type {
        case "progress":
            if let v = msg["value"] as? Double {
                fraction = v
                // Saving every scroll step would redraw the whole app; 2% steps are enough.
                if abs(v - storedFraction) >= 0.02 || v >= 0.999 {
                    storedFraction = v
                    store?.setChapter(chapter, fraction: v, of: sourceID)
                }
                noteActivity()
            }
        case "next": next()
        case "selection": hasSelection = msg["active"] as? Bool ?? false
        case "highlightTap":
            if let s = msg["id"] as? String { tappedHighlight = UUID(uuidString: s) }
        default: break
        }
    }

    func setStyle(_ settings: ReaderSettings, dark: Bool) {
        css = ReaderCSS.css(settings, systemDark: dark)
        let p = ReaderCSS.palette(settings.theme, systemDark: dark)
        webView?.backgroundColor = UIColor(Color(hex: p.background))
        webView?.scrollView.indicatorStyle = p.isDark ? .white : .black
        let keep = fraction
        run("Recall.setStyle(\(json(css))); Recall.scrollToFraction(\(keep))")
    }

    func refreshHighlights() {
        guard let store else { return }
        let list = store.data.highlights(in: sourceID, at: chapter).map {
            ["id": $0.id.uuidString, "text": $0.text, "occurrence": $0.occurrence, "color": $0.color.rawValue] as [String: Any]
        }
        let data = (try? JSONSerialization.data(withJSONObject: list)) ?? Data("[]".utf8)
        run("Recall.setHighlights(\(String(decoding: data, as: UTF8.self)))")
    }

    /// Calls back with the selected text ("" if none) and which match of it this is in the chapter.
    func withSelection(_ done: @escaping (String, Int) -> Void) {
        guard let webView else { done("", 0); return }
        webView.evaluateJavaScript("Recall.selection()") { result, _ in
            let d = result as? [String: Any]
            let text = d?["text"] as? String ?? ""
            let occ = (d?["occurrence"] as? Int) ?? (d?["occurrence"] as? Double).map { Int($0) } ?? 0
            MainActor.assumeIsolated { done(text, occ) }
        }
    }

    func clearSelection() { run("Recall.clearSelection()") }

    private func run(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func json(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: d, as: UTF8.self).dropFirst().dropLast())
    }

    private func noteActivity() {
        let now = Date()
        let secs = Int(min(now.timeIntervalSince(lastActivity), 120))
        lastActivity = now
        if secs > 0 { store?.addReading(seconds: secs) }
    }

    // MARK: Search

    func search(_ query: String) async -> [ReaderSearchHit] {
        if chapterTexts == nil {
            let root = root, spine = info.spine
            chapterTexts = await Task.detached(priority: .userInitiated) {
                spine.enumerated().map { i, path -> (index: Int, text: String) in
                    let html = (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
                    return (i, HTMLText.plain(html))
                }
            }.value
        }
        let texts = chapterTexts ?? []
        let info = info
        return BookSearch.find(query, chapters: texts).map {
            ReaderSearchHit(location: $0.chapter, occurrence: $0.occurrence, snippet: $0.snippet,
                            label: info.title(forChapter: $0.chapter) ?? "Section \($0.chapter + 1)", query: query)
        }
    }
}

struct EPUBWebView: UIViewRepresentable {
    let controller: EPUBController

    func makeUIView(context: Context) -> WKWebView { controller.makeWebView() }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Read an EPUB: themes, fonts, contents, highlights, bookmarks, search, and cards.
struct EPUBReaderView: View {
    @EnvironmentObject var store: StudyStore
    @Environment(\.colorScheme) private var colorScheme
    let source: Source
    let root: URL
    let info: EPUBInfo
    @StateObject private var controller: EPUBController
    @State private var editing: Card?
    @State private var editingHighlight: Highlight?
    @State private var showContents = false
    @State private var showSearch = false
    @State private var showAppearance = false
    @State private var showCards = false
    @State private var started = false

    init(source: Source, root: URL, info: EPUBInfo) {
        self.source = source
        self.root = root
        self.info = info
        _controller = StateObject(wrappedValue: EPUBController(root: root, info: info, sourceID: source.id))
    }

    private var palette: ReaderCSS.Palette {
        ReaderCSS.palette(store.data.reader.theme, systemDark: colorScheme == .dark)
    }

    private var bookmarked: Bool {
        store.data.bookmark(in: source.id, at: controller.chapter, fraction: controller.fraction) != nil
    }

    var body: some View {
        EPUBWebView(controller: controller)
            .background(Color(hex: palette.background).ignoresSafeArea())
            .ignoresSafeArea(edges: .bottom)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbar(.visible, for: .bottomBar)
            .toolbar(.hidden, for: .tabBar)
            .onAppear(perform: start)
            .onDisappear {
                controller.teardown()
                store.save()
            }
            .onChange(of: store.data.reader) { r in controller.setStyle(r, dark: colorScheme == .dark) }
            .onChange(of: colorScheme) { c in controller.setStyle(store.data.reader, dark: c == .dark) }
            .onChange(of: store.data.highlights(in: source.id)) { _ in controller.refreshHighlights() }
            .onChange(of: controller.tappedHighlight) { id in
                guard let id else { return }
                editingHighlight = store.data.highlights.first { $0.id == id }
                controller.tappedHighlight = nil
            }
            .sheet(item: $editing) { c in CardEditor(card: c, isNew: true) }
            .sheet(item: $editingHighlight) { h in
                HighlightEditor(highlight: h, pageLabel: info.title(forChapter: h.location) ?? "Section \(h.location + 1)")
            }
            .sheet(isPresented: $showContents) {
                ContentsSheet(source: source, toc: tocItems, currentLocation: controller.chapter,
                              label: { loc, frac in
                                  let t = info.title(forChapter: loc) ?? "Section \(loc + 1)"
                                  return "\(t) · \(Int((info.progress(chapter: loc, fraction: frac) * 100).rounded()))%"
                              },
                              onJump: { controller.open($0) })
            }
            .sheet(isPresented: $showSearch) {
                SearchSheet(search: { q in await controller.search(q) },
                            onPick: { h in controller.open(ReaderTarget(location: h.location, findText: h.query, occurrence: h.occurrence)) })
            }
            .sheet(isPresented: $showAppearance) { AppearanceSheet(isPDF: false) }
            .sheet(isPresented: $showCards) {
                NavigationStack {
                    DeckView(sourceID: source.id)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { showCards = false } }
                        }
                }
            }
    }

    private var tocItems: [ReaderTOCItem] {
        info.toc.compactMap { e in
            guard let i = info.spineIndex(of: e.path) else { return nil }
            return ReaderTOCItem(title: e.title, level: e.level, location: i, fragment: e.fragment)
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        controller.store = store
        controller.setStyle(store.data.reader, dark: colorScheme == .dark)
        store.update { $0.markOpened(source.id) }
        controller.open(ReaderTarget(location: source.lastPage, fraction: source.chapterFraction ?? 0))
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(controller.chapterTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(Int((controller.bookProgress * 100).rounded()))%")
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                .accessibilityLabel("Search")
            Button { showContents = true } label: { Image(systemName: "list.bullet") }
                .accessibilityLabel("Contents, bookmarks and highlights")
            Button {
                store.update { $0.toggleBookmark(in: source.id, at: controller.chapter, fraction: controller.fraction) }
            } label: {
                Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel(bookmarked ? "Remove bookmark" : "Bookmark this place")
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button { controller.previous() } label: { Image(systemName: "chevron.left") }
                .disabled(controller.chapter == 0)
                .accessibilityLabel("Previous chapter")
            Spacer()
            HighlightMenu(enabled: controller.hasSelection) { color in addHighlight(color) }
            Spacer()
            Button {
                controller.withSelection { text, _ in
                    editing = Card(front: "", back: text.collapsedText, sourceID: source.id)
                }
            } label: {
                Image(systemName: "plus.rectangle.on.rectangle")
            }
            .accessibilityLabel("Make a card")
            Spacer()
            Button { showCards = true } label: { Image(systemName: "rectangle.stack") }
                .accessibilityLabel("Cards from this book")
            Spacer()
            Button { showAppearance = true } label: { Image(systemName: "textformat.size") }
                .accessibilityLabel("Appearance")
            Spacer()
            Button { controller.next() } label: { Image(systemName: "chevron.right") }
                .disabled(controller.chapter + 1 >= info.spine.count)
                .accessibilityLabel("Next chapter")
        }
    }

    private func addHighlight(_ color: HighlightColor) {
        let chapter = controller.chapter
        controller.withSelection { text, occurrence in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            store.update { $0.addHighlight(Highlight(sourceID: source.id, location: chapter, text: text,
                                                     occurrence: occurrence, color: color)) }
            controller.clearSelection()
        }
    }
}
