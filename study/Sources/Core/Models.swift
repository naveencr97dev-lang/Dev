import Foundation

/// How well you remembered a card. Raw values match FSRS grades 1...4.
public enum Rating: Int, Codable, CaseIterable, Sendable {
    case again = 1, hard, good, easy

    public var title: String {
        switch self {
        case .again: return "Again"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

public enum CardState: String, Codable, Sendable {
    /// Never reviewed.
    case new
    /// Seen, but still inside the short same-day steps.
    case learning
    /// Graduated: scheduled in days.
    case review
    /// Forgotten after graduating: back in short steps.
    case relearning
}

/// A flashcard: one question, one answer, plus its FSRS memory state.
public struct Card: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var front: String
    public var back: String
    public var sourceID: UUID?
    /// 1-based page in the source PDF, if the card came from one.
    public var page: Int?
    public var created: Date

    public var due: Date
    public var stability: Double
    public var difficulty: Double
    public var state: CardState
    public var reps: Int
    public var lapses: Int
    public var lastReview: Date?

    public init(id: UUID = UUID(), front: String, back: String, sourceID: UUID? = nil, page: Int? = nil, created: Date = Date()) {
        self.id = id
        self.front = front
        self.back = back
        self.sourceID = sourceID
        self.page = page
        self.created = created
        self.due = created
        self.stability = 0
        self.difficulty = 0
        self.state = .new
        self.reps = 0
        self.lapses = 0
        self.lastReview = nil
    }
}

public enum SourceKind: String, Codable, Sendable {
    /// An imported PDF book or paper.
    case pdf
    /// A hand-made deck with no file behind it.
    case deck
    /// An imported EPUB book, unpacked into its own folder.
    case epub

    public var isBook: Bool { self != .deck }
}

/// Something you study from: a PDF, or a plain deck of cards.
public struct Source: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: SourceKind
    /// PDF: file name inside the app's Books folder. EPUB: the unpacked book's folder name there.
    public var fileName: String?
    /// PDF pages, or EPUB chapters (spine items).
    public var pageCount: Int
    /// 0-based page (PDF) or chapter (EPUB) you were last on.
    public var lastPage: Int
    /// 0-based furthest page reached: drives the PDF progress bar.
    public var furthestPage: Int
    public var added: Date
    public var lastOpened: Date?
    public var author: String?
    /// Cover image file name inside the Books folder.
    public var coverFile: String?
    /// EPUB only: contents, reading order and cover.
    public var epub: EPUBInfo?
    /// EPUB only: how far through the current chapter you are, 0...1.
    public var chapterFraction: Double?

    public init(id: UUID = UUID(), title: String, kind: SourceKind, fileName: String? = nil, pageCount: Int = 0, added: Date = Date()) {
        self.id = id
        self.title = title
        self.kind = kind
        self.fileName = fileName
        self.pageCount = pageCount
        self.lastPage = 0
        self.furthestPage = 0
        self.added = added
        self.lastOpened = nil
    }

    /// Share of the book read, 0...1 (0 for decks).
    public var progress: Double {
        switch kind {
        case .deck: return 0
        case .pdf:
            guard pageCount > 0 else { return 0 }
            return min(1, Double(furthestPage + 1) / Double(pageCount))
        case .epub:
            return epub?.progress(chapter: lastPage, fraction: chapterFraction ?? 0) ?? 0
        }
    }
}

/// One answer you gave in a review.
public struct ReviewLog: Codable, Hashable, Sendable {
    public var cardID: UUID
    public var date: Date
    public var rating: Rating
    /// State of the card before this review.
    public var stateBefore: CardState

    public init(cardID: UUID, date: Date, rating: Rating, stateBefore: CardState) {
        self.cardID = cardID
        self.date = date
        self.rating = rating
        self.stateBefore = stateBefore
    }
}

public struct StudySettings: Codable, Hashable, Sendable {
    public var newCardsPerDay: Int = 20
    /// Target chance of remembering a card when it comes due (FSRS desired retention).
    public var desiredRetention: Double = 0.9

    public init() {}
}

public enum HighlightColor: String, Codable, CaseIterable, Sendable {
    case yellow, green, blue, pink, purple

    public var title: String { rawValue.capitalized }
}

/// A passage you marked in a book, with an optional note.
public struct Highlight: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    /// 0-based PDF page or EPUB chapter.
    public var location: Int
    public var text: String
    /// Which match of `text` on that page or chapter it is (0-based), to find it again.
    public var occurrence: Int
    public var color: HighlightColor
    public var note: String
    public var created: Date

    public init(id: UUID = UUID(), sourceID: UUID, location: Int, text: String, occurrence: Int = 0,
                color: HighlightColor = .yellow, note: String = "", created: Date = Date()) {
        self.id = id
        self.sourceID = sourceID
        self.location = location
        self.text = text
        self.occurrence = occurrence
        self.color = color
        self.note = note
        self.created = created
    }
}

/// A saved place in a book.
public struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    /// 0-based PDF page or EPUB chapter.
    public var location: Int
    /// EPUB only: position within the chapter, 0...1.
    public var fraction: Double
    public var created: Date

    public init(id: UUID = UUID(), sourceID: UUID, location: Int, fraction: Double = 0, created: Date = Date()) {
        self.id = id
        self.sourceID = sourceID
        self.location = location
        self.fraction = fraction
        self.created = created
    }
}

/// How books look in the reader. EPUB uses all of it; PDF uses the page-turn style.
public struct ReaderSettings: Codable, Hashable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable { case auto, light, sepia, gray, dark }
    public enum FontChoice: String, Codable, CaseIterable, Sendable { case original, serif, sans, rounded }
    public enum Spacing: String, Codable, CaseIterable, Sendable { case compact, normal, relaxed }
    public enum Margins: String, Codable, CaseIterable, Sendable { case narrow, normal, wide }
    public enum PageTurn: String, Codable, CaseIterable, Sendable { case scroll, pages }

    public var fontSize: Int = 100          // percent
    public var font: FontChoice = .original
    public var theme: Theme = .auto
    public var spacing: Spacing = .normal
    public var margins: Margins = .normal
    public var justify: Bool = false
    public var pdfPageTurn: PageTurn = .scroll

    public static let fontSizes = [70, 80, 90, 100, 110, 120, 135, 150, 170, 200]

    public init() {}

    public mutating func biggerText() {
        fontSize = Self.fontSizes.first { $0 > fontSize } ?? fontSize
    }

    public mutating func smallerText() {
        fontSize = Self.fontSizes.last { $0 < fontSize } ?? fontSize
    }
}
