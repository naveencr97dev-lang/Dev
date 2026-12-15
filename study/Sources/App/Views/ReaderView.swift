import SwiftUI
import PDFKit
import UIKit

/// Holds the live PDFView so SwiftUI buttons can read the page and selection and draw highlights.
@MainActor
final class ReaderController: ObservableObject {
    weak var pdfView: PDFView?
    @Published var page = 0
    @Published var hasSelection = false
    /// A highlight annotation the reader tapped.
    @Published var tappedHighlight: UUID?
    var observers: [NSObjectProtocol] = []
    /// Highlight id → the annotations drawing it.
    private var drawn: [UUID: [(PDFPage, PDFAnnotation)]] = [:]
    private var lastActivity = Date()
    var onReadingTime: ((Int) -> Void)?

    var document: PDFDocument? { pdfView?.document }

    var selectedText: String {
        (pdfView?.currentSelection?.string ?? "").collapsedText
    }

    func go(to index: Int) {
        guard let v = pdfView, let p = v.document?.page(at: index) else { return }
        v.go(to: p)
    }

    func applyPageTurn(_ turn: ReaderSettings.PageTurn) {
        guard let v = pdfView else { return }
        let current = v.currentPage
        if turn == .pages {
            v.displayMode = .singlePage
            v.displayDirection = .horizontal
            v.usePageViewController(true, withViewOptions: nil)
        } else {
            v.usePageViewController(false, withViewOptions: nil)
            v.displayMode = .singlePageContinuous
            v.displayDirection = .vertical
        }
        v.autoScales = true
        if let current { v.go(to: current) }
    }

    /// Counts time between page turns, at most 2 minutes per turn, as reading time.
    func noteActivity() {
        let now = Date()
        let secs = Int(min(now.timeIntervalSince(lastActivity), 120))
        lastActivity = now
        if secs > 0 { onReadingTime?(secs) }
    }

    // MARK: Contents

    func outline() -> [ReaderTOCItem] {
        guard let doc = document, let root = doc.outlineRoot else { return [] }
        var out: [ReaderTOCItem] = []
        func walk(_ node: PDFOutline, level: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                if let label = child.label?.collapsedText, !label.isEmpty, let page = child.destination?.page {
                    out.append(ReaderTOCItem(title: label, level: level, location: doc.index(for: page)))
                }
                walk(child, level: level + 1)
            }
        }
        walk(root, level: 0)
        return out
    }

    // MARK: Highlights

    /// Every match of `text` on a page, tolerant of line breaks and spacing differences.
    static func ranges(of text: String, in page: PDFPage, caseInsensitive: Bool = false) -> [NSRange] {
        guard let s = page.string, !text.isEmpty else { return [] }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty,
              let re = try? NSRegularExpression(pattern: words.joined(separator: "\\s+"),
                                                options: caseInsensitive ? [.caseInsensitive] : []) else { return [] }
        return re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map(\.range)
    }

    /// The current selection as a highlight to save: page, text and which match on the page it is.
    func selectionForHighlight() -> (page: Int, text: String, occurrence: Int)? {
        guard let doc = document, let sel = pdfView?.currentSelection, let page = sel.pages.first else { return nil }
        let text = (sel.string ?? "").collapsedText
        guard !text.isEmpty else { return nil }
        let target = sel.bounds(for: page)
        var occurrence = 0
        var best = CGFloat.greatestFiniteMagnitude
        for (i, r) in Self.ranges(of: text, in: page).enumerated() {
            guard let b = page.selection(for: r)?.bounds(for: page) else { continue }
            let d = abs(b.minX - target.minX) + abs(b.maxY - target.maxY)
            if d < best { best = d; occurrence = i }
        }
        return (doc.index(for: page), text, occurrence)
    }

    func clearSelection() { pdfView?.clearSelection() }

    /// Redraws highlights to match `list` (the book's saved highlights).
    func sync(_ list: [Highlight]) {
        guard let doc = document else { return }
        let wanted = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        for (id, items) in drawn where wanted[id] == nil {
            for (page, a) in items { page.removeAnnotation(a) }
            drawn[id] = nil
        }
        for h in list {
            if let items = drawn[h.id] {
                // Colour may have changed.
                for (_, a) in items { a.color = h.color.uiColor }
                continue
            }
            guard let page = doc.page(at: h.location) else { continue }
            let rs = Self.ranges(of: h.text, in: page)
            guard let r = rs.indices.contains(h.occurrence) ? rs[h.occurrence] : rs.first,
                  let sel = page.selection(for: r) else { continue }
            var items: [(PDFPage, PDFAnnotation)] = []
            for line in sel.selectionsByLine() {
                let a = PDFAnnotation(bounds: line.bounds(for: page), forType: .highlight, withProperties: nil)
                a.color = h.color.uiColor
                a.userName = "recall:" + h.id.uuidString
                page.addAnnotation(a)
                items.append((page, a))
            }
            drawn[h.id] = items
        }
    }

    func highlightID(for annotation: PDFAnnotation) -> UUID? {
        guard let name = annotation.userName, name.hasPrefix("recall:") else { return nil }
        return UUID(uuidString: String(name.dropFirst(7)))
    }

    // MARK: Search

    /// Finds `query` page by page off the main thread.
    static func search(_ query: String, url: URL) async -> [ReaderSearchHit] {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(url: url) else { return [] }
            var texts: [(index: Int, text: String)] = []
            for i in 0..<doc.pageCount {
                if let s = doc.page(at: i)?.string { texts.append((i, s)) }
            }
            return BookSearch.find(query, chapters: texts).map {
                ReaderSearchHit(location: $0.chapter, occurrence: $0.occurrence, snippet: $0.snippet.collapsedText,
                                label: "Page \($0.chapter + 1)", query: query)
            }
        }.value
    }

    /// Goes to a page and selects the nth case-insensitive match of `text` on it.
    func show(_ text: String, occurrence: Int, onPage index: Int) {
        guard let v = pdfView, let page = document?.page(at: index) else { return }
        let rs = Self.ranges(of: text, in: page, caseInsensitive: true)
        guard let r = rs.indices.contains(occurrence) ? rs[occurrence] : rs.first, let sel = page.selection(for: r) else {
            v.go(to: page)
            return
        }
        v.setCurrentSelection(sel, animate: true)
        v.go(to: sel)
    }
}

extension String {
    var collapsedText: String { split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
}

/// Wraps PDFKit's PDFView.
struct PDFKitView: UIViewRepresentable {
    let url: URL
    let startPage: Int
    let pageTurn: ReaderSettings.PageTurn
    let controller: ReaderController

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.document = PDFDocument(url: url)
        controller.pdfView = v
        controller.applyPageTurn(pageTurn)
        let c = controller
        let center = NotificationCenter.default
        controller.observers = [
            center.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard let view = c.pdfView, let page = view.currentPage, let doc = view.document else { return }
                    c.page = doc.index(for: page)
                    c.noteActivity()
                }
            },
            center.addObserver(forName: .PDFViewSelectionChanged, object: v, queue: .main) { _ in
                MainActor.assumeIsolated {
                    c.hasSelection = !(c.pdfView?.currentSelection?.string ?? "").isEmpty
                }
            },
            center.addObserver(forName: .PDFViewAnnotationHit, object: v, queue: .main) { note in
                let hit = note.userInfo?["PDFAnnotationHit"] as? PDFAnnotation
                MainActor.assumeIsolated {
                    if let hit, let id = c.highlightID(for: hit) { c.tappedHighlight = id }
                }
            },
        ]
        // Jump after the first layout pass, or PDFView ignores it.
        DispatchQueue.main.async { c.go(to: startPage) }
        return v
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

/// Read a PDF: contents, highlights, bookmarks, search, and cards from what you read.
struct ReaderView: View {
    @EnvironmentObject var store: StudyStore
    let source: Source
    let url: URL
    @StateObject private var controller = ReaderController()
    @State private var editing: Card?
    @State private var editingHighlight: Highlight?
    @State private var showContents = false
    @State private var showCards = false
    @State private var showSearch = false
    @State private var showAppearance = false
    @State private var jumping = false
    @State private var jumpText = ""
    @State private var toc: [ReaderTOCItem] = []

    private var highlights: [Highlight] { store.data.highlights(in: source.id) }
    private var isBookmarked: Bool { store.data.bookmark(in: source.id, at: controller.page) != nil }

    var body: some View {
        PDFKitView(url: url, startPage: source.lastPage, pageTurn: store.data.reader.pdfPageTurn, controller: controller)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(source.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbar(.visible, for: .bottomBar)
            .toolbar(.hidden, for: .tabBar)
            .onAppear {
                controller.page = source.lastPage
                controller.onReadingTime = { [weak store] s in store?.addReading(seconds: s) }
                store.update { $0.markOpened(source.id) }
                DispatchQueue.main.async {
                    toc = controller.outline()
                    controller.sync(highlights)
                }
            }
            .onChange(of: controller.page) { p in store.setPage(p, of: source.id) }
            .onChange(of: highlights) { list in controller.sync(list) }
            .onChange(of: store.data.reader.pdfPageTurn) { t in controller.applyPageTurn(t) }
            .onChange(of: controller.tappedHighlight) { id in
                guard let id else { return }
                editingHighlight = highlights.first { $0.id == id }
                controller.tappedHighlight = nil
            }
            .onDisappear {
                controller.noteActivity()
                store.save()
                controller.observers.forEach { NotificationCenter.default.removeObserver($0) }
                controller.observers = []
            }
            .sheet(item: $editing) { card in
                CardEditor(card: card, isNew: true, selectionHint: card.back.isEmpty
                           ? "Tip: select text on the page first to copy it into the answer." : nil)
            }
            .sheet(item: $editingHighlight) { h in HighlightEditor(highlight: h, pageLabel: "Page \(h.location + 1)") }
            .sheet(isPresented: $showContents) {
                ContentsSheet(source: source, toc: toc, currentLocation: controller.page,
                              label: { loc, _ in "Page \(loc + 1)" }, onJump: jump)
            }
            .sheet(isPresented: $showSearch) {
                SearchSheet(search: { q in await ReaderController.search(q, url: url) },
                            onPick: { h in controller.show(h.snippetQuery, occurrence: h.occurrence, onPage: h.location) })
            }
            .sheet(isPresented: $showAppearance) { AppearanceSheet(isPDF: true) }
            .sheet(isPresented: $showCards) {
                NavigationStack {
                    DeckView(sourceID: source.id, onOpenPage: { page in
                        showCards = false
                        controller.go(to: page - 1)
                    })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showCards = false } }
                    }
                }
            }
            .alert("Go to page", isPresented: $jumping) {
                TextField("1–\(source.pageCount)", text: $jumpText)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) {}
                Button("Go") {
                    if let n = Int(jumpText), n >= 1 { controller.go(to: min(n, source.pageCount) - 1) }
                }
            }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Button { jumpText = ""; jumping = true } label: {
                Text("\(controller.page + 1) / \(source.pageCount)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
            }
            .accessibilityLabel("Go to page")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                .accessibilityLabel("Search")
            Button { showContents = true } label: { Image(systemName: "list.bullet") }
                .accessibilityLabel("Contents, bookmarks and highlights")
            Button {
                store.update { $0.toggleBookmark(in: source.id, at: controller.page) }
            } label: {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel(isBookmarked ? "Remove bookmark" : "Bookmark this page")
        }
        ToolbarItemGroup(placement: .bottomBar) {
            HighlightMenu(enabled: controller.hasSelection) { color in addHighlight(color) }
            Spacer()
            Button {
                editing = Card(front: "", back: controller.selectedText, sourceID: source.id, page: controller.page + 1)
            } label: {
                Label("Make a card", systemImage: "plus.rectangle.on.rectangle").labelStyle(.titleAndIcon)
            }
            Spacer()
            Button { showCards = true } label: { Image(systemName: "rectangle.stack") }
                .accessibilityLabel("Cards from this book")
            Button { showAppearance = true } label: { Image(systemName: "textformat.size") }
                .accessibilityLabel("Appearance")
        }
    }

    private func addHighlight(_ color: HighlightColor) {
        guard let s = controller.selectionForHighlight() else { return }
        store.update { $0.addHighlight(Highlight(sourceID: source.id, location: s.page, text: s.text,
                                                 occurrence: s.occurrence, color: color)) }
        controller.clearSelection()
    }

    private func jump(_ t: ReaderTarget) {
        if let text = t.findText {
            controller.show(text, occurrence: 0, onPage: t.location)
        } else {
            controller.go(to: t.location)
        }
    }
}

extension ReaderSearchHit {
    /// The matched words, recovered from the snippet for re-finding on the page.
    var snippetQuery: String { query ?? snippet }
}

/// Tap to highlight in yellow; hold for other colours.
struct HighlightMenu: View {
    let enabled: Bool
    let action: (HighlightColor) -> Void

    var body: some View {
        Menu {
            ForEach(HighlightColor.allCases, id: \.self) { c in
                Button { action(c) } label: { Label(c.title, systemImage: "circle.fill") }
            }
        } label: {
            Image(systemName: "highlighter")
        } primaryAction: {
            action(.yellow)
        }
        .disabled(!enabled)
        .accessibilityLabel("Highlight selection")
    }
}
