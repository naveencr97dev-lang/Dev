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
}

/// Something you study from: a PDF, or a plain deck of cards.
public struct Source: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: SourceKind
    /// File name inside the app's Books folder (PDF only).
    public var fileName: String?
    public var pageCount: Int
    /// 0-based page you were last on.
    public var lastPage: Int
    /// 0-based furthest page reached: drives the progress bar.
    public var furthestPage: Int
    public var added: Date
    public var lastOpened: Date?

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

    /// Share of pages reached, 0...1 (0 for decks).
    public var progress: Double {
        guard kind == .pdf, pageCount > 0 else { return 0 }
        return min(1, Double(furthestPage + 1) / Double(pageCount))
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
