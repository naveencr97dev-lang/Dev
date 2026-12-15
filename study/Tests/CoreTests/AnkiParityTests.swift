import XCTest
@testable import RecallCore

/// Behaviour modelled on Anki's open-source scheduler (fuzz ranges, leech rule, sibling burying, undo).
final class AnkiParityTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    let now = Date(timeIntervalSince1970: 1_800_007_200)

    func testFuzzRangesMatchAnki() {
        // (interval, lowest, middle, highest) for factors 0, 0.5, 0.99.
        for (ivl, lo, mid, hi) in [(1.0, 1, 1, 1), (2.49, 2, 2, 2), (2.5, 2, 3, 4), (7.0, 5, 7, 9), (17.0, 14, 17, 20)] {
            XCTAssertEqual(FSRS.fuzzed(ivl, factor: 0, maximum: 36500), lo, "\(ivl)")
            XCTAssertEqual(FSRS.fuzzed(ivl, factor: 0.5, maximum: 36500), mid, "\(ivl)")
            XCTAssertEqual(FSRS.fuzzed(ivl, factor: 0.99, maximum: 36500), hi, "\(ivl)")
        }
        XCTAssertEqual(FSRS.fuzzed(101, factor: 0.99, maximum: 100), 100)
        XCTAssertEqual(FSRS.fuzzed(101, factor: 0.5, maximum: 100), 97)   // clamped to 100, then fuzzed within 93...100
    }

    func testFuzzIsStableAndSpreadsCards() {
        var f = FSRS()
        f.fuzz = true
        // Preview and the real answer agree.
        let card = Card(front: "q", back: "a", created: now)
        XCTAssertEqual(f.preview(card, now: now)[.easy]!.due, f.schedule(card, rating: .easy, now: now).due)
        // 50 cards learned together don't all land on the same day.
        let days = Set((0..<50).map { _ in
            Int(f.schedule(Card(front: "q", back: "a", created: now), rating: .easy, now: now).due.timeIntervalSince(now) / 86400)
        })
        XCTAssertGreaterThan(days.count, 2)
        XCTAssertTrue(days.allSatisfy { (11...17).contains($0) })
    }

    func testLeechRule() {
        let s = StudySettings()
        XCTAssertEqual((0...20).filter { s.isLeechLapse($0) }, [8, 12, 16, 20])
        var off = s
        off.leechThreshold = 0
        XCTAssertFalse(off.isLeechLapse(8))
    }

    func testLeechGetsSuspended() {
        var d = StudyData()
        d.settings.leechThreshold = 2
        d.addCard(Card(front: "q", back: "a", created: now))
        let id = d.cards[0].id
        var t = now
        // Graduate, then forget twice from review.
        for r in [Rating.good, .again, .good, .again] {
            d.review(id, rating: r, now: t)
            t = d.cards[0].due.addingTimeInterval(1)
        }
        XCTAssertEqual(d.cards[0].lapses, 2)
        XCTAssertTrue(d.cards[0].isLeech)
        XCTAssertTrue(d.cards[0].isSuspended)
        XCTAssertTrue(d.queue(now: t.addingTimeInterval(86400 * 30), calendar: cal).isEmpty)
        d.setSuspended(id, false)
        XCTAssertFalse(d.queue(now: t.addingTimeInterval(86400 * 30), calendar: cal).isEmpty)
    }

    func testUndoRestoresCardAndLog() {
        var d = StudyData()
        d.addCard(Card(front: "q", back: "a", created: now))
        let before = d.cards[0]
        d.review(before.id, rating: .good, now: now)
        XCTAssertEqual(d.logs.count, 1)
        d.undoReview(restoring: before)
        XCTAssertEqual(d.cards[0], before)
        XCTAssertTrue(d.logs.isEmpty)
        XCTAssertEqual(d.newAllowance(now: now, calendar: cal), d.settings.newCardsPerDay)
    }

    func testClozeParsing() {
        let s = "The {{c1::forgetting curve}} was found by {{c2::Ebbinghaus::a German}} in {{c2::1885}}."
        XCTAssertEqual(Cloze.indices(s), [1, 2])
        XCTAssertEqual(Cloze.question(s, index: 1), "The [\u{2026}] was found by Ebbinghaus in 1885.")
        XCTAssertEqual(Cloze.question(s, index: 2), "The forgetting curve was found by [a German] in [\u{2026}].")
        XCTAssertEqual(Cloze.plain(s), "The forgetting curve was found by Ebbinghaus in 1885.")
        XCTAssertEqual(Cloze.indices("no blanks"), [])
        XCTAssertEqual(Cloze.plain("broken {{c1:: marker"), "broken {{c1:: marker")
    }

    func testClozeMakeAndEditRoundTrip() {
        let words = "Spaced repetition beats cramming every time".split(separator: " ").map(String.init)
        let one = Cloze.make(words: words, hidden: [0, 1, 3], separate: true)
        XCTAssertEqual(one, "{{c1::Spaced repetition}} beats {{c2::cramming}} every time")
        XCTAssertEqual(Cloze.make(words: words, hidden: [0, 3], separate: false),
                       "{{c1::Spaced}} repetition beats {{c1::cramming}} every time")
        let back = Cloze.hiddenWords(one)
        XCTAssertEqual(back.words, words)
        XCTAssertEqual(back.hidden, [0, 1, 3])
        XCTAssertTrue(back.separate)
    }

    func testSaveClozeKeepsHistoryAndBuriesSiblings() {
        var d = StudyData()
        let note = UUID()
        d.saveCloze("{{c1::A}} and {{c2::B}}", noteID: note, sourceID: nil, page: nil, now: now)
        XCTAssertEqual(d.cards.count, 2)
        XCTAssertEqual(d.cards.map(\.question).sorted(), ["A and [\u{2026}]", "[\u{2026}] and B"])
        // Only one sibling per day.
        let q = d.queue(now: now, calendar: cal)
        XCTAssertEqual(q.count, 1)
        d.review(q[0].id, rating: .good, now: now)
        XCTAssertTrue(d.queue(now: now, calendar: cal).isEmpty)
        XCTAssertEqual(d.queue(now: now.addingTimeInterval(86400), calendar: cal).count, 1)
        // Editing keeps the reviewed blank's history, adds c3, drops c2.
        let reviewed = d.cards.first { $0.id == q[0].id }!
        let text = reviewed.clozeIndex == 1 ? "{{c1::A}} or {{c3::C}}" : "{{c2::B}} or {{c3::C}}"
        d.saveCloze(text, noteID: note, sourceID: nil, page: nil, now: now)
        XCTAssertEqual(d.cards.count, 2)
        XCTAssertEqual(d.cards.first { $0.id == reviewed.id }?.reps, 1)
        XCTAssertTrue(d.cards.allSatisfy { $0.cloze == text })
    }

    func testOldSettingsDecodeWithDefaults() throws {
        let json = #"{"newCardsPerDay": 30, "desiredRetention": 0.85}"#
        let s = try JSONDecoder().decode(StudySettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.newCardsPerDay, 30)
        XCTAssertEqual(s.leechThreshold, 8)
        XCTAssertTrue(s.fuzz)
    }
}
