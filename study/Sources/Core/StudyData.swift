import Foundation

/// Everything the app saves: sources, cards, review history and settings.
/// All study logic lives here (pure Foundation) so it can be unit-tested on Linux.
public struct StudyData: Codable, Sendable {
    /// 1: L1 (PDFs, cards, reviews). 2: EPUB, highlights, bookmarks, reader look, reading time.
    public static let currentSchema = 2

    public var schema: Int = StudyData.currentSchema
    public var sources: [Source] = []
    public var cards: [Card] = []
    public var logs: [ReviewLog] = []
    public var settings = StudySettings()
    public var highlights: [Highlight] = []
    public var bookmarks: [Bookmark] = []
    public var reader = ReaderSettings()
    /// Seconds spent reading, by day ("yyyy-MM-dd").
    public var readingSeconds: [String: Int] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case schema, sources, cards, logs, settings, highlights, bookmarks, reader, readingSeconds
    }

    /// Reads any schema up to the current one; fields added later default when missing (schema 1 → 2).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sources = try c.decodeIfPresent([Source].self, forKey: .sources) ?? []
        cards = try c.decodeIfPresent([Card].self, forKey: .cards) ?? []
        logs = try c.decodeIfPresent([ReviewLog].self, forKey: .logs) ?? []
        settings = try c.decodeIfPresent(StudySettings.self, forKey: .settings) ?? StudySettings()
        highlights = try c.decodeIfPresent([Highlight].self, forKey: .highlights) ?? []
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        reader = try c.decodeIfPresent(ReaderSettings.self, forKey: .reader) ?? ReaderSettings()
        readingSeconds = try c.decodeIfPresent([String: Int].self, forKey: .readingSeconds) ?? [:]
        schema = StudyData.currentSchema
    }

    var fsrs: FSRS {
        var f = FSRS(desiredRetention: settings.desiredRetention)
        f.fuzz = settings.fuzz
        return f
    }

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

    /// Removes a source with its cards, highlights and bookmarks. Returns the files (book, cover) to delete.
    @discardableResult
    public mutating func removeSource(_ id: UUID) -> [String] {
        let files = [source(id)?.fileName, source(id)?.coverFile].compactMap { $0 }
        let cardIDs = Set(cards.filter { $0.sourceID == id }.map(\.id))
        sources.removeAll { $0.id == id }
        cards.removeAll { cardIDs.contains($0.id) }
        logs.removeAll { cardIDs.contains($0.cardID) }
        highlights.removeAll { $0.sourceID == id }
        bookmarks.removeAll { $0.sourceID == id }
        return files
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

    /// Records the EPUB chapter and how far through it you are.
    public mutating func setChapter(_ chapter: Int, fraction: Double, of id: UUID, now: Date = Date()) {
        guard let i = sources.firstIndex(where: { $0.id == id }) else { return }
        let c = max(0, sources[i].pageCount > 0 ? min(chapter, sources[i].pageCount - 1) : chapter)
        sources[i].lastPage = c
        sources[i].furthestPage = max(sources[i].furthestPage, c)
        sources[i].chapterFraction = min(max(fraction, 0), 1)
        sources[i].lastOpened = now
    }

    // MARK: Highlights and bookmarks

    public func highlights(in sourceID: UUID) -> [Highlight] {
        highlights.filter { $0.sourceID == sourceID }.sorted { ($0.location, $0.created) < ($1.location, $1.created) }
    }

    public func highlights(in sourceID: UUID, at location: Int) -> [Highlight] {
        highlights.filter { $0.sourceID == sourceID && $0.location == location }
    }

    public mutating func addHighlight(_ h: Highlight) { highlights.append(h) }

    public mutating func updateHighlight(_ h: Highlight) {
        guard let i = highlights.firstIndex(where: { $0.id == h.id }) else { return }
        highlights[i] = h
    }

    public mutating func removeHighlight(_ id: UUID) { highlights.removeAll { $0.id == id } }

    public func bookmarks(in sourceID: UUID) -> [Bookmark] {
        bookmarks.filter { $0.sourceID == sourceID }.sorted { ($0.location, $0.fraction) < ($1.location, $1.fraction) }
    }

    /// The bookmark at this place, if any. EPUB places match within 3% of a chapter.
    public func bookmark(in sourceID: UUID, at location: Int, fraction: Double = 0) -> Bookmark? {
        bookmarks.first { $0.sourceID == sourceID && $0.location == location && abs($0.fraction - fraction) < 0.03 }
    }

    /// Adds a bookmark here, or removes the one already here. Returns true if one was added.
    @discardableResult
    public mutating func toggleBookmark(in sourceID: UUID, at location: Int, fraction: Double = 0, now: Date = Date()) -> Bool {
        if let b = bookmark(in: sourceID, at: location, fraction: fraction) {
            bookmarks.removeAll { $0.id == b.id }
            return false
        }
        bookmarks.append(Bookmark(sourceID: sourceID, location: location, fraction: fraction, created: now))
        return true
    }

    public mutating func removeBookmark(_ id: UUID) { bookmarks.removeAll { $0.id == id } }

    // MARK: Reading time

    static func dayKey(_ d: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public mutating func addReading(seconds: Int, now: Date = Date(), calendar: Calendar = .current) {
        guard seconds > 0 else { return }
        readingSeconds[Self.dayKey(now, calendar: calendar), default: 0] += seconds
    }

    public func readingToday(now: Date = Date(), calendar: Calendar = .current) -> Int {
        readingSeconds[Self.dayKey(now, calendar: calendar)] ?? 0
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

    /// Answers a card: schedules it with FSRS and logs the answer. A card forgotten too often
    /// becomes a leech (flagged, and suspended by default). Returns the updated card.
    @discardableResult
    public mutating func review(_ id: UUID, rating: Rating, now: Date = Date()) -> Card? {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return nil }
        let before = cards[i]
        var after = fsrs.schedule(before, rating: rating, now: now)
        if after.lapses > before.lapses, settings.isLeechLapse(after.lapses) {
            after.leech = true
            if settings.leechAction == .suspend { after.suspended = true }
        }
        cards[i] = after
        logs.append(ReviewLog(cardID: id, date: now, rating: rating, stateBefore: before.state))
        return after
    }

    /// Takes back the last answer to a card: restores the card as it was and drops its log entry.
    public mutating func undoReview(restoring previous: Card) {
        guard let i = cards.firstIndex(where: { $0.id == previous.id }) else { return }
        cards[i] = previous
        if let j = logs.lastIndex(where: { $0.cardID == previous.id }) { logs.remove(at: j) }
    }

    public mutating func setSuspended(_ id: UUID, _ on: Bool) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].suspended = on
    }

    public var suspendedCount: Int { cards.filter(\.isSuspended).count }

    // MARK: Fill-in-the-blank

    /// Creates or updates the cards for a cloze passage: one card per blank number. Blanks that
    /// still exist keep their review history; removed blanks lose their card. Returns the cards.
    @discardableResult
    public mutating func saveCloze(_ text: String, noteID: UUID, sourceID: UUID?, page: Int?, now: Date = Date()) -> [Card] {
        let wanted = Cloze.indices(text)
        let gone = Set(cards.filter { $0.noteID == noteID && !wanted.contains($0.clozeIndex ?? -1) }.map(\.id))
        cards.removeAll { gone.contains($0.id) }
        logs.removeAll { gone.contains($0.cardID) }
        for i in cards.indices where cards[i].noteID == noteID {
            cards[i].cloze = text
            cards[i].sourceID = sourceID
            cards[i].page = page
        }
        let have = Set(cards.filter { $0.noteID == noteID }.compactMap(\.clozeIndex))
        for (k, n) in wanted.enumerated() where !have.contains(n) {
            var c = Card(front: "", back: "", sourceID: sourceID, page: page, created: now.addingTimeInterval(Double(k) * 0.001))
            c.cloze = text
            c.clozeIndex = n
            c.noteID = noteID
            cards.append(c)
        }
        return cards.filter { $0.noteID == noteID }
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
    /// Suspended cards are left out, and so are siblings (blanks of the same passage) once one
    /// of them has been seen today: they'd give each other away. Learning steps always show.
    public func queue(now: Date = Date(), only: UUID? = nil, calendar: Calendar = .current) -> [Card] {
        let pool = (only.map { id in cards.filter { $0.sourceID == id } } ?? cards).filter { !$0.isSuspended }
        let reviewedToday = Set(logs.filter { calendar.isDate($0.date, inSameDayAs: now) }.map(\.cardID))
        var buried = Set(cards.filter { reviewedToday.contains($0.id) }.compactMap(\.noteID))
        func keep(_ c: Card) -> Bool {
            if c.state == .learning || c.state == .relearning { return true }
            guard let n = c.noteID else { return true }
            if buried.contains(n) { return false }
            buried.insert(n)
            return true
        }
        let learning = pool.filter { ($0.state == .learning || $0.state == .relearning) && Self.isDue($0, now: now, calendar: calendar) }
        learning.compactMap(\.noteID).forEach { buried.insert($0) }
        let due = pool.filter { Self.isDue($0, now: now, calendar: calendar) }.sorted { $0.due < $1.due }.filter(keep)
        let fresh = Array(pool.filter { $0.state == .new }.sorted { $0.created < $1.created }.filter(keep)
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

    /// Seen cards waiting in today's queue (not new ones).
    public func dueCount(now: Date = Date(), calendar: Calendar = .current) -> Int {
        queue(now: now, calendar: calendar).filter { $0.state != .new }.count
    }

    /// Cards that will be due by the end of tomorrow but aren't due today.
    public func dueTomorrow(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return cards.filter { !$0.isSuspended && !Self.isDue($0, now: now, calendar: calendar) && $0.state != .new
            && Self.isDue($0, now: tomorrow, calendar: calendar) }.count
    }

    /// When the next card comes due, if nothing is due now.
    public func nextDue(now: Date = Date()) -> Date? {
        cards.filter { !$0.isSuspended && $0.state != .new && $0.due > now }.map(\.due).min()
    }

    public func reviewsToday(now: Date = Date(), calendar: Calendar = .current) -> Int {
        logs.filter { calendar.isDate($0.date, inSameDayAs: now) }.count
    }

    /// Days in a row with at least one review or a minute of reading, ending today (or yesterday,
    /// if today has none yet).
    public func streak(now: Date = Date(), calendar: Calendar = .current) -> Int {
        var days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        for (key, secs) in readingSeconds where secs >= 60 {
            let p = key.split(separator: "-").compactMap { Int($0) }
            if p.count == 3, let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) {
                days.insert(calendar.startOfDay(for: d))
            }
        }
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
