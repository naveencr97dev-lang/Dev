import XCTest
@testable import RecallCore

final class FSRSTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    // Exact-interval checks run without fuzz; FuzzTests covers fuzz.
    let fsrs: FSRS = { var f = FSRS(); f.fuzz = false; return f }()

    func days(_ c: Card) -> Double { c.due.timeIntervalSince(now) / 86400 }

    func testNewCardSteps() {
        let card = Card(front: "q", back: "a", created: now)
        let p = fsrs.preview(card, now: now)
        XCTAssertEqual(p[.again]!.state, .learning)
        XCTAssertEqual(p[.again]!.due.timeIntervalSince(now), 60, accuracy: 0.1)
        XCTAssertEqual(p[.hard]!.state, .learning)
        XCTAssertEqual(p[.hard]!.due.timeIntervalSince(now), 300, accuracy: 0.1)
        XCTAssertEqual(p[.good]!.state, .review)
        XCTAssertEqual(p[.easy]!.state, .review)
        XCTAssertGreaterThan(days(p[.easy]!), days(p[.good]!))
        // Default weights: Good on a new card ≈ 4 days, Easy ≈ 14.
        XCTAssertEqual(days(p[.good]!), 4, accuracy: 0.01)
        XCTAssertEqual(days(p[.easy]!), 14, accuracy: 0.01)
    }

    func testIntervalEqualsStabilityAt90() {
        XCTAssertEqual(fsrs.interval(stability: 10), 10)
        XCTAssertEqual(fsrs.retrievability(days: 10, stability: 10), 0.9, accuracy: 1e-9)
    }

    func testGoodAnswersGrowIntervals() {
        var c = Card(front: "q", back: "a", created: now)
        var t = now
        var last = 0.0
        for _ in 0..<5 {
            c = fsrs.schedule(c, rating: .good, now: t)
            let gap = c.due.timeIntervalSince(t)
            XCTAssertGreaterThan(gap, last)
            last = gap
            t = c.due
        }
        XCTAssertGreaterThan(last / 86400, 60)
    }

    func testLapseGoesToRelearningAndCounts() {
        var c = fsrs.schedule(Card(front: "q", back: "a", created: now), rating: .good, now: now)
        let s = c.stability
        c = fsrs.schedule(c, rating: .again, now: c.due)
        XCTAssertEqual(c.state, .relearning)
        XCTAssertEqual(c.lapses, 1)
        XCTAssertLessThan(c.stability, s)
    }

    func testButtonsStayOrdered() {
        var c = Card(front: "q", back: "a", created: now)
        var t = now
        for r in [Rating.good, .hard, .good, .easy, .again, .good, .hard] {
            c = fsrs.schedule(c, rating: r, now: t)
            t = c.due
            let p = fsrs.preview(c, now: t)
            if p[.good]!.state == .review {
                XCTAssertLessThan(p[.good]!.due, p[.easy]!.due)
                if p[.hard]!.state == .review { XCTAssertLessThan(p[.hard]!.due, p[.good]!.due) }
            }
        }
    }

    func testIntervalLabels() {
        XCTAssertEqual(intervalLabel(from: now, to: now.addingTimeInterval(60)), "1m")
        XCTAssertEqual(intervalLabel(from: now, to: now.addingTimeInterval(4 * 86400)), "4d")
        XCTAssertEqual(intervalLabel(from: now, to: now.addingTimeInterval(90 * 86400)), "3mo")
        XCTAssertEqual(intervalLabel(from: now, to: now.addingTimeInterval(730 * 86400)), "2y")
    }
}

final class StudyDataTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    // 2027-01-15 10:00 UTC
    let now = Date(timeIntervalSince1970: 1_800_007_200)

    func makeData(sources: Int, cardsEach: Int) -> StudyData {
        var d = StudyData()
        for s in 0..<sources {
            let src = Source(title: "S\(s)", kind: .deck, added: now)
            d.addSource(src)
            for i in 0..<cardsEach {
                d.addCard(Card(front: "S\(s) q\(i)", back: "a", sourceID: src.id, created: now.addingTimeInterval(Double(i))))
            }
        }
        return d
    }

    func testQueueRespectsNewLimitAndInterleaves() {
        var d = makeData(sources: 2, cardsEach: 15)
        d.settings.newCardsPerDay = 10
        let q = d.queue(now: now, calendar: cal)
        XCTAssertEqual(q.count, 10)
        // Alternates between the two sources.
        for i in 1..<q.count { XCTAssertNotEqual(q[i].sourceID, q[i - 1].sourceID) }
    }

    func testReviewUsesUpNewAllowance() {
        var d = makeData(sources: 1, cardsEach: 5)
        d.settings.newCardsPerDay = 3
        let first = d.queue(now: now, calendar: cal)[0]
        d.review(first.id, rating: .good, now: now)
        XCTAssertEqual(d.newAllowance(now: now, calendar: cal), 2)
        XCTAssertEqual(d.queue(now: now, calendar: cal).count, 2)
    }

    func testDueCardsComeBack() {
        var d = makeData(sources: 1, cardsEach: 1)
        let id = d.cards[0].id
        d.review(id, rating: .again, now: now)
        XCTAssertEqual(d.dueCount(now: now, calendar: cal), 0)   // 1-minute step not reached yet
        XCTAssertEqual(d.dueCount(now: now.addingTimeInterval(61), calendar: cal), 1)
        d.review(id, rating: .good, now: now.addingTimeInterval(61))
        XCTAssertEqual(d.cards[0].state, .review)
        // Due for the whole of its due day, even before the exact time.
        let due = d.cards[0].due
        let morning = cal.startOfDay(for: due).addingTimeInterval(60)
        XCTAssertTrue(StudyData.isDue(d.cards[0], now: morning, calendar: cal))
    }

    func testStreak() {
        var d = makeData(sources: 1, cardsEach: 3)
        for (i, back) in [2, 1, 0].enumerated() {
            d.review(d.cards[i].id, rating: .good, now: now.addingTimeInterval(-Double(back) * 86400))
        }
        XCTAssertEqual(d.streak(now: now, calendar: cal), 3)
        // Still 3 the next morning before reviewing; 0 after a missed day.
        XCTAssertEqual(d.streak(now: now.addingTimeInterval(86400), calendar: cal), 3)
        XCTAssertEqual(d.streak(now: now.addingTimeInterval(2 * 86400), calendar: cal), 0)
    }

    func testRetentionCountsOnlyGraduatedCards() {
        var d = makeData(sources: 1, cardsEach: 2)
        d.review(d.cards[0].id, rating: .good, now: now)
        XCTAssertNil(d.retention(now: now))
        let later = d.cards[0].due
        d.review(d.cards[0].id, rating: .again, now: later)
        XCTAssertEqual(d.retention(now: later)!, 0, accuracy: 1e-9)
    }

    func testRemoveSourceRemovesCardsAndLogs() {
        var d = makeData(sources: 2, cardsEach: 2)
        let s = d.sources[0]
        d.review(d.cards[0].id, rating: .good, now: now)
        d.removeSource(s.id)
        XCTAssertEqual(d.sources.count, 1)
        XCTAssertEqual(d.cards.count, 2)
        XCTAssertTrue(d.logs.isEmpty)
    }

    func testPageProgress() {
        var d = StudyData()
        let s = Source(title: "Book", kind: .pdf, fileName: "x.pdf", pageCount: 10, added: now)
        d.addSource(s)
        d.setPage(4, of: s.id, now: now)
        d.setPage(2, of: s.id, now: now)
        XCTAssertEqual(d.source(s.id)!.lastPage, 2)
        XCTAssertEqual(d.source(s.id)!.progress, 0.5, accuracy: 1e-9)
        d.setPage(99, of: s.id, now: now)
        XCTAssertEqual(d.source(s.id)!.progress, 1)
    }

    func testResetCardMakesItNew() {
        var d = makeData(sources: 1, cardsEach: 1)
        d.review(d.cards[0].id, rating: .good, now: now)
        d.resetCard(d.cards[0].id, now: now)
        XCTAssertEqual(d.cards[0].state, .new)
        XCTAssertTrue(d.logs.isEmpty)
    }

    func testSaveRoundTrip() throws {
        var d = makeData(sources: 1, cardsEach: 3)
        d.review(d.cards[0].id, rating: .good, now: now)
        let back = try StudyFile.decode(StudyFile.encode(d))
        XCTAssertEqual(back.cards, d.cards)
        XCTAssertEqual(back.logs, d.logs)
        XCTAssertEqual(back.sources, d.sources)
    }

    func testRejectsNewerSchema() {
        let json = #"{"schema": 99, "sources": [], "cards": [], "logs": [], "settings": {"newCardsPerDay": 20, "desiredRetention": 0.9}}"#
        XCTAssertThrowsError(try StudyFile.decode(Data(json.utf8)))
    }

    func testSampleDeck() {
        let (s, cards) = SampleDeck.make(now: now)
        XCTAssertEqual(cards.count, SampleDeck.cards.count)
        XCTAssertTrue(cards.allSatisfy { $0.sourceID == s.id && $0.state == .new })
    }
}
