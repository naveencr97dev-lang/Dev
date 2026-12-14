import Foundation

/// Everything the app saves: sources, cards, review history and settings.
/// All study logic lives here (pure Foundation) so it can be unit-tested on Linux.
public struct StudyData: Codable, Sendable {
    public static let currentSchema = 1

    public var schema: Int = StudyData.currentSchema
    public var sources: [Source] = []
    public var cards: [Card] = []
    public var logs: [ReviewLog] = []
    public var settings = StudySettings()

    public init() {}

    var fsrs: FSRS { FSRS(desiredRetention: settings.desiredRetention) }

    // MARK: Lookup

    public func source(_ id: UUID?) -> Source? {
        guard let id else { return nil }
        return sources.first { $0.id == id }
    }

    public func cards(in sourceID: UUID?) -> [Card] {
        cards.filter { $0.sourceID == sourceID }
    }

    /// Sources, most recently opened (or added) first.
    public var recentSources: [Source] {
        sources.sorted { ($0.lastOpened ?? $0.added) > ($1.lastOpened ?? $1.added) }
    }

    // MARK: Editing

    public mutating func addSource(_ s: Source) { sources.append(s) }

    /// Removes a source and every card made from it. Returns the PDF file name to delete, if any.
    @discardableResult
    public mutating func removeSource(_ id: UUID) -> String? {
        let file = source(id)?.fileName
        let cardIDs = Set(cards.filter { $0.sourceID == id }.map(\.id))
        sources.removeAll { $0.id == id }
        cards.removeAll { cardIDs.contains($0.id) }
        logs.removeAll { cardIDs.contains($0.cardID) }
        return file
    }

    public mutating func renameSource(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[i].title = t
    }

    /// Records the page you're on (0-based) and moves the progress mark forward.
    public mutating func setPage(_ page: Int, of id: UUID, now: Date = Date()) {
        guard let i = sources.firstIndex(where: { $0.id == id }) else { return }
        let p = max(0, sources[i].pageCount > 0 ? min(page, sources[i].pageCount - 1) : page)
        sources[i].lastPage = p
        sources[i].furthestPage = max(sources[i].furthestPage, p)
        sources[i].lastOpened = now
    }

    public mutating func markOpened(_ id: UUID, now: Date = Date()) {
        guard let i = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[i].lastOpened = now
    }

    public mutating func addCard(_ c: Card) { cards.append(c) }

    /// Changes a card's text or source; keeps its memory state.
    public mutating func updateCard(_ c: Card) {
        guard let i = cards.firstIndex(where: { $0.id == c.id }) else { return }
        cards[i].front = c.front
        cards[i].back = c.back
        cards[i].sourceID = c.sourceID
        cards[i].page = c.page
    }

    public mutating func removeCard(_ id: UUID) {
        cards.removeAll { $0.id == id }
        logs.removeAll { $0.cardID == id }
    }

    /// Forgets a card's history: it becomes new again.
    public mutating func resetCard(_ id: UUID, now: Date = Date()) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        var c = Card(id: cards[i].id, front: cards[i].front, back: cards[i].back,
                     sourceID: cards[i].sourceID, page: cards[i].page, created: cards[i].created)
        c.due = now
        cards[i] = c
        logs.removeAll { $0.cardID == id }
    }

    // MARK: Reviewing

    /// Answers a card: schedules it with FSRS and logs the answer. Returns the updated card.
    @discardableResult
    public mutating func review(_ id: UUID, rating: Rating, now: Date = Date()) -> Card? {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return nil }
        let before = cards[i]
        cards[i] = fsrs.schedule(before, rating: rating, now: now)
        logs.append(ReviewLog(cardID: id, date: now, rating: rating, stateBefore: before.state))
        return cards[i]
    }

    /// What each answer would do to a card right now.
    public func preview(_ card: Card, now: Date = Date()) -> [Rating: Card] {
        fsrs.preview(card, now: now)
    }

    /// True when a card you've seen should be reviewed now. Day-scheduled cards are due for the
    /// whole of their due day; short learning steps wait for their exact minute.
    public static func isDue(_ c: Card, now: Date, calendar: Calendar = .current) -> Bool {
        switch c.state {
        case .new: return false
        case .review:
            let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            return c.due < startOfTomorrow
        case .learning, .relearning:
            return c.due <= now
        }
    }

    /// New cards first studied today.
    public func newStudiedToday(now: Date = Date(), calendar: Calendar = .current) -> Int {
        logs.filter { $0.stateBefore == .new && calendar.isDate($0.date, inSameDayAs: now) }.count
    }

    /// New cards still allowed today under the daily limit.
    public func newAllowance(now: Date = Date(), calendar: Calendar = .current) -> Int {
        max(0, settings.newCardsPerDay - newStudiedToday(now: now, calendar: calendar))
    }

    /// Today's review session: due cards first, then today's new cards, each interleaved across
    /// sources so you switch topics (interleaving), never one source in a block.
    /// Pass `only` to review one source.
    public func queue(now: Date = Date(), only: UUID? = nil, calendar: Calendar = .current) -> [Card] {
        let pool = only.map { id in cards.filter { $0.sourceID == id } } ?? cards
        let due = pool.filter { Self.isDue($0, now: now, calendar: calendar) }.sorted { $0.due < $1.due }
        let fresh = Array(pool.filter { $0.state == .new }.sorted { $0.created < $1.created }
            .prefix(newAllowance(now: now, calendar: calendar)))
        return Self.interleave(due) + Self.interleave(fresh)
    }

    /// Round-robin across sources, keeping each source's own order.
    public static func interleave(_ cards: [Card]) -> [Card] {
        var order: [UUID?] = []
        var groups: [UUID?: [Card]] = [:]
        for c in cards {
            if groups[c.sourceID] == nil { order.append(c.sourceID) }
            groups[c.sourceID, default: []].append(c)
        }
        var out: [Card] = []
        var i = 0
        while out.count < cards.count {
            for key in order where i < groups[key]!.count { out.append(groups[key]![i]) }
            i += 1
        }
        return out
    }

    // MARK: Stats

    public func dueCount(now: Date = Date(), calendar: Calendar = .current) -> Int {
        cards.filter { Self.isDue($0, now: now, calendar: calendar) }.count
    }

    /// Cards that will be due by the end of tomorrow but aren't due today.
    public func dueTomorrow(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return cards.filter { !Self.isDue($0, now: now, calendar: calendar) && $0.state != .new
            && Self.isDue($0, now: tomorrow, calendar: calendar) }.count
    }

    /// When the next card comes due, if nothing is due now.
    public func nextDue(now: Date = Date()) -> Date? {
        cards.filter { $0.state != .new && $0.due > now }.map(\.due).min()
    }

    public func reviewsToday(now: Date = Date(), calendar: Calendar = .current) -> Int {
        logs.filter { calendar.isDate($0.date, inSameDayAs: now) }.count
    }

    /// Days in a row with at least one review, ending today (or yesterday, if today has none yet).
    public func streak(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day), days.contains(y) else { return 0 }
            day = y
        }
        var n = 0
        while days.contains(day) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return n
    }

    /// Share of reviews of seen cards answered without "Again" in the last `days` days (nil if none).
    public func retention(days: Int = 30, now: Date = Date()) -> Double? {
        let from = now.addingTimeInterval(-Double(days) * 86400)
        let seen = logs.filter { $0.date >= from && $0.stateBefore == .review }
        guard !seen.isEmpty else { return nil }
        return Double(seen.filter { $0.rating != .again }.count) / Double(seen.count)
    }

    /// Cards answered "Again" most often: your weak spots.
    public func weakCards(limit: Int = 5) -> [Card] {
        Array(cards.filter { $0.lapses > 0 }.sorted { ($0.lapses, $0.difficulty) > ($1.lapses, $1.difficulty) }.prefix(limit))
    }
}
