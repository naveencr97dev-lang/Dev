import XCTest
@testable import RecallCore

final class EPUBTests: XCTestCase {
    func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: nil))
        return try Data(contentsOf: url)
    }

    func testInflateMatchesZlib() throws {
        let plain = [UInt8](try fixture("plain.txt"))
        for kind in ["stored", "fixed", "dynamic"] {
            let out = try Inflate.inflate([UInt8](try fixture("deflate-\(kind).bin")))
            XCTAssertEqual(out.count, plain.count, kind)
            XCTAssertTrue(out == plain, kind)
        }
    }

    func testInflateRejectsGarbage() {
        XCTAssertThrowsError(try Inflate.inflate([0xFF, 0xFF, 0xFF]))
    }

    func testParsesEPUB3() throws {
        let zip = try ZipArchive(data: try fixture("epub3.epub"))
        let book = try EPUBParser.parse(zip)
        XCTAssertEqual(book.title, "Test Book Three")
        XCTAssertEqual(book.author, "Ada Writer, Ben Editor")
        XCTAssertEqual(book.info.spine, ["OEBPS/text/chapter one.xhtml", "OEBPS/text/ch2.xhtml"])
        XCTAssertEqual(book.info.coverPath, "OEBPS/images/cover.png")
        XCTAssertEqual(book.info.toc.map(\.title), ["Chapter One", "Part Two", "Chapter Two"])
        XCTAssertEqual(book.info.toc.map(\.level), [0, 1, 0])
        XCTAssertEqual(book.info.toc[1].path, "OEBPS/text/chapter one.xhtml")
        XCTAssertEqual(book.info.toc[1].fragment, "part2")
        XCTAssertEqual(book.info.title(forChapter: 1), "Chapter Two")
        // Chapter one is much bigger, so being at the start of chapter two is well past halfway.
        XCTAssertGreaterThan(book.info.progress(chapter: 1, fraction: 0), 0.8)
        XCTAssertEqual(book.info.progress(chapter: 1, fraction: 1), 1, accuracy: 1e-9)
    }

    func testParsesEPUB2WithNCX() throws {
        let book = try EPUBParser.parse(try ZipArchive(data: try fixture("epub2.epub")))
        XCTAssertEqual(book.title, "Old Style Book")
        XCTAssertNil(book.author)
        XCTAssertEqual(book.info.coverPath, "OEBPS/cover.png")
        XCTAssertEqual(book.info.toc.map(\.title), ["First", "First, inner", "Second"])
        XCTAssertEqual(book.info.toc.map(\.level), [0, 1, 0])
    }

    func testExtractsFilesSafely() throws {
        let zip = try ZipArchive(data: try fixture("epub3.epub"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try zip.extractAll(to: dir)
        let ch = try String(contentsOf: dir.appendingPathComponent("OEBPS/text/chapter one.xhtml"), encoding: .utf8)
        XCTAssertTrue(ch.contains("Spaced <i>rep</i>etition"))
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("mimetype")), Data("application/epub+zip".utf8))
    }

    func testPlainTextAndSearch() throws {
        let zip = try ZipArchive(data: try fixture("epub3.epub"))
        let book = try EPUBParser.parse(zip)
        let texts = try book.info.spine.enumerated().map { i, p in
            (index: i, text: HTMLText.plain(String(decoding: try zip.data(p), as: UTF8.self)))
        }
        XCTAssertTrue(texts[0].text.hasPrefix("Chapter One Spaced repetition works."))
        XCTAssertFalse(texts[0].text.contains("text-indent"))
        XCTAssertTrue(texts[1].text.contains("Active recall & testing."))
        let hits = BookSearch.find("recall", chapters: texts, limit: 1000)
        XCTAssertEqual(BookSearch.find("recall", chapters: texts).count, 200)
        let inTwo = hits.filter { $0.chapter == 1 }
        XCTAssertEqual(inTwo.map(\.occurrence), [0, 1, 2])
        XCTAssertTrue(hits.contains { $0.chapter == 0 })
        XCTAssertTrue(BookSearch.find("r", chapters: texts).isEmpty)
    }

    func testResolvePaths() {
        XCTAssertEqual(EPUBParser.resolve("../text/a%20b.xhtml#x", from: "OEBPS/nav"), "OEBPS/text/a b.xhtml#x")
        XCTAssertEqual(EPUBParser.resolve("a.html", from: ""), "a.html")
    }

    func testBundledSampleBookParses() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/SampleBook.epub").standardized
        let book = try EPUBParser.parse(try ZipArchive(data: try Data(contentsOf: url)))
        XCTAssertEqual(book.title, "How to Learn Anything")
        XCTAssertEqual(book.info.spine.count, 5)
        XCTAssertEqual(book.info.toc.count, 5)
        XCTAssertNotNil(book.info.coverPath)
    }
}

final class ReadingTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    let now = Date(timeIntervalSince1970: 1_800_007_200)

    func testSchema1FileMigrates() throws {
        let v1 = #"{"schema":1,"sources":[{"id":"6F1C0C9E-1D4B-4C0A-9C59-1A2B3C4D5E6F","title":"Book","kind":"pdf","fileName":"x.pdf","pageCount":10,"lastPage":3,"furthestPage":5,"added":0}],"cards":[],"logs":[],"settings":{"newCardsPerDay":15,"desiredRetention":0.9}}"#
        let d = try StudyFile.decode(Data(v1.utf8))
        XCTAssertEqual(d.schema, 2)
        XCTAssertEqual(d.sources.first?.lastPage, 3)
        XCTAssertNil(d.sources.first?.epub)
        XCTAssertEqual(d.settings.newCardsPerDay, 15)
        XCTAssertTrue(d.highlights.isEmpty)
        XCTAssertEqual(d.reader, ReaderSettings())
    }

    func testBookmarksToggle() {
        var d = StudyData()
        let s = Source(title: "B", kind: .epub)
        d.addSource(s)
        XCTAssertTrue(d.toggleBookmark(in: s.id, at: 2, fraction: 0.5))
        XCTAssertNotNil(d.bookmark(in: s.id, at: 2, fraction: 0.51))
        XCTAssertNil(d.bookmark(in: s.id, at: 2, fraction: 0.6))
        XCTAssertFalse(d.toggleBookmark(in: s.id, at: 2, fraction: 0.52))
        XCTAssertTrue(d.bookmarks.isEmpty)
    }

    func testRemoveSourceClearsHighlightsAndReturnsFiles() {
        var d = StudyData()
        var s = Source(title: "B", kind: .epub, fileName: "folder")
        s.coverFile = "c.jpg"
        d.addSource(s)
        d.addHighlight(Highlight(sourceID: s.id, location: 0, text: "x"))
        d.toggleBookmark(in: s.id, at: 0)
        XCTAssertEqual(d.removeSource(s.id), ["folder", "c.jpg"])
        XCTAssertTrue(d.highlights.isEmpty && d.bookmarks.isEmpty)
    }

    func testReadingTimeAndStreak() {
        var d = StudyData()
        d.addReading(seconds: 300, now: now, calendar: cal)
        d.addReading(seconds: 120, now: now, calendar: cal)
        d.addReading(seconds: 600, now: now.addingTimeInterval(-86400), calendar: cal)
        XCTAssertEqual(d.readingToday(now: now, calendar: cal), 420)
        XCTAssertEqual(d.streak(now: now, calendar: cal), 2)
    }

    func testEPUBProgressAndChapter() {
        var d = StudyData()
        var s = Source(title: "B", kind: .epub, pageCount: 4)
        s.epub = EPUBInfo(spine: ["a", "b", "c", "d"], spineSizes: [100, 100, 100, 100], toc: [], coverPath: nil)
        d.addSource(s)
        d.setChapter(2, fraction: 0.5, of: s.id, now: now)
        XCTAssertEqual(d.source(s.id)!.progress, 0.625, accuracy: 1e-9)
        d.setChapter(9, fraction: 2, of: s.id, now: now)
        XCTAssertEqual(d.source(s.id)!.progress, 1, accuracy: 1e-9)
    }

    func testFontSizeSteps() {
        var r = ReaderSettings()
        r.biggerText(); XCTAssertEqual(r.fontSize, 110)
        r.fontSize = 200; r.biggerText(); XCTAssertEqual(r.fontSize, 200)
        r.fontSize = 70; r.smallerText(); XCTAssertEqual(r.fontSize, 70)
    }
}

final class ReaderCSSTests: XCTestCase {
    func testCSSFollowsSettings() {
        var r = ReaderSettings()
        r.theme = .sepia
        r.fontSize = 135
        r.font = .serif
        r.justify = true
        let css = ReaderCSS.css(r, systemDark: true)
        XCTAssertTrue(css.contains("#F8F1E3"))          // sepia wins over system dark
        XCTAssertTrue(css.contains("font-size: 135%"))
        XCTAssertTrue(css.contains("ui-serif"))
        XCTAssertTrue(css.contains("text-align: justify"))
        XCTAssertTrue(css.contains("mark.recall-hl.recall-purple"))
        XCTAssertFalse(ReaderCSS.css(ReaderSettings(), systemDark: false).contains("font-family: ui-"))
    }

    func testAutoThemeFollowsSystem() {
        XCTAssertEqual(ReaderCSS.palette(.auto, systemDark: true), ReaderCSS.palette(.dark, systemDark: true))
        XCTAssertEqual(ReaderCSS.palette(.auto, systemDark: false), ReaderCSS.palette(.light, systemDark: false))
    }
}
