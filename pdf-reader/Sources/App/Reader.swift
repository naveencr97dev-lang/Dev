import SwiftUI
import UIKit

struct ContentsItem: Identifiable {
    let id = UUID()
    var title: String
    var level: Int
    var section: Int
    /// EPUB: the spot in the chapter this entry points to.
    var fragment: String?
}

/// What the reading screen needs from a book, whatever its format. `PDFReader` and `EPUBReader` do the work.
@MainActor
class Reader: NSObject, ObservableObject {
    let library: Library
    let bookID: UUID
    /// The book as it was when opened, in case it can't be found later.
    private let opened: Book

    @Published var place: Position
    /// Where you are, for people: "Page 12 of 300" or a chapter and percentage.
    @Published var label = ""
    /// For the bottom bar: the chapter, how much of it is left, and the page in the book.
    @Published var chapter = ""
    @Published var left = ""
    @Published var pageText = ""
    @Published var hasSelection = false
    @Published var barsVisible = true
    @Published var isLocked = false
    @Published var isLoading = true
    @Published var needsPassword = false
    @Published var failure: String?
    @Published var tappedHighlight: UUID?
    /// Places you jumped away from, newest last.
    @Published private(set) var history: [Position] = []

    init(book: Book, library: Library) {
        self.library = library
        opened = book
        bookID = book.id
        place = book.position
        super.init()
    }

    var book: Book { library.book(bookID) ?? opened }

    var progress: Double {
        var b = book
        b.position = place
        b.lastOpened = Date()
        b.finished = nil
        return b.progress
    }

    // MARK: For each format

    func makeView() -> UIView { UIView() }
    func unlock(_ password: String) {}
    func apply(_ settings: ReaderSettings, dark: Bool) {}
    func applyTrim() {}
    func applyRepair() {}
    /// Whether this is a PDF that can also be read as flowing text.
    var hasText: Bool { false }
    /// Moves without remembering where you were.
    func move(to position: Position) {}
    func turn(_ direction: Int) {}
    func contents() -> [ContentsItem] { [] }
    func open(_ item: ContentsItem) {}
    func search(_ query: String) async -> [SearchHit] { [] }
    func open(_ hit: SearchHit) {}
    func highlightSelection(_ color: HighlightColor) async -> Highlight? { nil }
    func clearSelection() {}
    func drawHighlights() {}
    func position(at share: Double) -> Position { .start }
    func open(_ highlight: Highlight) {}
    /// Reads the exact place before leaving.
    func capture() {}
    func close() {}

    /// Names for the bottom bar at some place in the book.
    func chapterName(at p: Position) -> String { book.sectionName(p.section) }
    func pageName(at p: Position) -> String { "Page \(p.section + 1) of \(book.sectionCount)" }

    // MARK: Shared

    /// Whether pages turn sideways right now.
    var isPaged: Bool { library.settings.pagedEPUB }

    static func leftInChapter(_ pages: Int) -> String {
        pages <= 0 ? "Last page in chapter" : pages == 1 ? "1 page left in chapter" : "\(pages) pages left in chapter"
    }

    func moved(to position: Position, label: String) {
        self.label = label
        guard position != place || book.lastOpened == nil else { return }
        place = position
        library.setPlace(position, in: bookID)
    }

    /// Runs a jump and remembers where you were, so Back can return there.
    func jump(_ action: () -> Void) {
        history.append(place)
        if history.count > 50 { history.removeFirst() }
        action()
    }

    func goBack() {
        guard let last = history.popLast() else { return }
        move(to: last)
    }

    func highlight(_ color: HighlightColor) async -> Highlight? {
        guard let made = await highlightSelection(color) else { return nil }
        if library.settings.highlightColor != color { library.updateSettings { $0.highlightColor = color } }
        clearSelection()
        drawHighlights()
        return made
    }

    func tapped(at x: Double) {
        let paged = isPaged
        if paged, !barsVisible, x < 0.25 { turn(-1) }
        else if paged, !barsVisible, x > 0.75 { turn(1) }
        else { barsVisible.toggle() }
    }

    var isBookmarked: Bool { currentBookmark != nil }

    private var currentBookmark: Bookmark? {
        book.bookmarks.first {
            guard $0.position.section == place.section else { return false }
            return book.format == .pdf || abs($0.position.fraction - place.fraction) < 0.005
        }
    }

    func toggleBookmark() {
        capture()
        if let b = currentBookmark {
            library.update(bookID) { $0.removeBookmark(b.id) }
        } else {
            library.update(bookID) { $0.bookmarks.append(Bookmark(position: place, label: label)) }
        }
        objectWillChange.send()
    }
}

/// Tells its owner when it gets a size, so a place can be restored after layout and rotation.
final class SizedView: UIView {
    var onResize: (() -> Void)?
    var onTouch: (() -> Void)?
    private var last = CGSize.zero
    /// False from a size change until the contents have been laid out for it.
    var isLaidOut: Bool { bounds.size == last }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches { onTouch?() }
        return super.hitTest(point, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != last, bounds.width > 1, bounds.height > 1 else { return }
        last = bounds.size
        onResize?()
    }
}
