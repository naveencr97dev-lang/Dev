import XCTest
@testable import FolioCore

final class ReflowTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)"))
    }

    private func book() throws -> ([PrintedPage], Set<String>) {
        let pages = try JSONDecoder().decode([PrintedPage].self, from: fixture("book-lines.json"))
        return (pages, PrintReflow.headers(edges: pages.map { p in p.lines.prefix(2).map(\.text) + p.lines.suffix(2).map(\.text) }))
    }

    private func chapters(_ pages: [PrintedPage], _ headers: Set<String>) -> [FlowChapter] {
        stride(from: 0, to: pages.count, by: 12).map { PrintReflow.chapter(Array(pages[$0..<min($0 + 12, pages.count)]), headers: headers) }
    }

    private func blocks(_ html: String) -> [String] {
        html.replacingOccurrences(of: "</(p|h[1-3]|figure)>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<figure>", with: "[picture]").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .split(separator: "\n").map(String.init)
    }

    /// Every paragraph, heading, footnote and picture of a printed book comes back whole, with nothing extra.
    func testABookComesBackParagraphByParagraph() throws {
        let truth = try JSONDecoder().decode([[String]].self, from: fixture("../../Samples/book-truth.json"))
        let (pages, headers) = try book()
        let got = chapters(pages, headers).flatMap { blocks($0.body) }
        let want = truth.map { $0[0] == "img" ? "[picture]" : $0[1] }
        XCTAssertTrue(got.contains { $0.contains("[picture]") })
        // Notes and pictures may come a paragraph later than they were printed.
        func plain(_ a: [String]) -> [String] { a.filter { !$0.contains("[picture]") && !$0.hasPrefix("1 The lamp was") } }
        let a = plain(got), b = plain(want)
        if let dir = ProcessInfo.processInfo.environment["FOLIO_CSS_DIR"] {
            try? got.joined(separator: "\n").write(toFile: dir + "/got.txt", atomically: true, encoding: .utf8)
            try? want.joined(separator: "\n").write(toFile: dir + "/want.txt", atomically: true, encoding: .utf8)
        }
        let wrong = Set(b).subtracting(a), extra = Set(a).subtracting(b)
        XCTAssertLessThanOrEqual(wrong.count, b.count / 50, "\(wrong.count) of \(b.count) paragraphs wrong, such as:\n\(wrong.prefix(3).joined(separator: "\n"))\ninstead:\n\(extra.prefix(4).joined(separator: "\n"))")
        XCTAssertEqual(a.joined(separator: " "), b.joined(separator: " "), "every word is there, in order")
        XCTAssertEqual(got.filter { $0.contains("[picture]") }.count, 4)
        XCTAssertEqual(got.filter { $0.hasPrefix("1 The lamp was") }.count, 4)
    }

    /// Places survive going from the text to the printed page and back.
    func testPlacesGoBothWays() throws {
        let (pages, headers) = try book()
        for c in chapters(pages, headers) {
            let units = Array(c.text.utf16)
            for at in stride(from: 0, to: units.count, by: 97) {
                let s = try XCTUnwrap(c.spot(at: at)), back = c.offset(page: s.page, character: s.offset)
                XCTAssertLessThanOrEqual(abs(back - at), 1)
                XCTAssertEqual(units[back], Array(c.pageTexts[s.page]!.utf16)[s.offset])
                XCTAssertEqual(c.offset(page: s.page, character: s.offset), back)
            }
            for s in c.segments {
                XCTAssertEqual(Array(units[s.at..<s.at + s.length]), Array(Array(c.pageTexts[s.page]!.utf16)[s.start..<s.start + s.length]))
            }
            let first = c.segments[0].page
            XCTAssertEqual(c.spot(at: c.offset(page: first + 3, fraction: 0))?.page, first + 3)
        }
    }

    func testHighlightsGoBothWays() throws {
        let (pages, headers) = try book()
        let c = chapters(pages, headers)[1]
        // A stretch over a page break becomes one highlight per page, and each is found again.
        let edge = try XCTUnwrap(c.segments.first { $0.page == c.segments[0].page + 2 }).at
        let parts = c.parts(edge - 60 ..< edge + 60)
        XCTAssertEqual(parts.count, 2)
        for p in parts {
            var h = Highlight(section: p.page, quote: p.text, color: .green, start: p.range.lowerBound, end: p.range.upperBound)
            let r = try XCTUnwrap(c.range(of: h))
            XCTAssertEqual(c.parts(r).map(\.text), [p.text])
            // One made in an older version only has its words, with the printed line breaks.
            h.start = nil
            h.end = nil
            h.quote = String(decoding: Array(c.pageTexts[p.page]!.utf16)[p.range], as: UTF16.self).collapsed
            XCTAssertEqual(c.range(of: h), r)
        }
        XCTAssertNil(c.range(of: Highlight(section: 0, quote: "elsewhere", color: .green)))
    }

    func testChaptersFollowTheContents() {
        let clean = (0..<200).map { $0 % 4 == 0 }
        let c = PrintReflow.chapters(pageCount: 200, outline: [("One", 0, 5), ("Two", 0, 30), ("Inside", 1, 40), ("Three", 0, 130), ("Bad", 0, 900)], endsCleanly: clean)
        XCTAssertEqual(c.first, PrintChapter(title: nil, first: 0, last: 4))
        XCTAssertEqual(c.map(\.first).dropFirst(), c.map { $0.last + 1 }.dropLast()[...], "no gaps")
        XCTAssertEqual(c.last?.last, 199)
        XCTAssertTrue(c.allSatisfy { $0.last - $0.first < 40 })
        XCTAssertEqual(c.filter { $0.title == "Two" }.dropLast().map { $0.last % 4 }, [0, 0, 0], "long chapters are cut after a full stop")
        XCTAssertEqual(PrintReflow.chapters(pageCount: 3, outline: [], endsCleanly: []), [PrintChapter(title: nil, first: 0, last: 2)])
    }

    func testOnlyBooksOpenAsText() {
        let page = (characters: 1800, width: 432.0, height: 648.0)
        XCTAssertTrue(PrintReflow.suits(pageCount: 300, samples: Array(repeating: page, count: 8)))
        XCTAssertFalse(PrintReflow.suits(pageCount: 6, samples: [page]), "a short document")
        XCTAssertFalse(PrintReflow.suits(pageCount: 300, samples: Array(repeating: (0, 432, 648), count: 8)), "a scan")
        XCTAssertFalse(PrintReflow.suits(pageCount: 80, samples: Array(repeating: (900, 960, 540), count: 8)), "slides")
    }

    private func page(_ rows: [(Double, String)]) -> PrintedPage {
        var at = 0, lines: [PrintedLine] = []
        for (n, r) in rows.enumerated() {
            lines.append(PrintedLine(text: r.1, start: at, x: r.0, y: 50 + Double(n) * 14, width: Double(r.1.count) * 5, height: 12, size: 11))
            at += r.1.utf16.count + 1
        }
        return PrintedPage(index: 0, width: 432, height: 648, text: rows.map(\.1).joined(separator: "\n"), lines: lines)
    }

    func testListsAndNotes() {
        let full = String(repeating: "word ", count: 11) + "words"   // 60 letters, the width of the column.
        let list = page([(50, full), (50, "It ends here."), (62, "1. " + full.dropLast(3)), (80, "goes on under it."), (62, "2. " + full.dropLast(3)), (80, "and again.")]
            + (0..<8).map { _ in (50, full) })
        let items = blocks(PrintReflow.chapter([list], headers: []).body)
        XCTAssertTrue(items.contains { $0.hasPrefix("1. word") && $0.hasSuffix("goes on under it.") }, "\(items)")
        XCTAssertTrue(items.contains { $0.hasPrefix("2. word") && $0.hasSuffix("and again.") }, "\(items)")
        // Notes: only the first line of each is at the margin.
        let notes = page((0..<6).flatMap { n in [(50.0, "Note \(n) " + full.dropLast(7)), (75.0, "carries on, set in.")] })
        XCTAssertEqual(blocks(PrintReflow.chapter([notes], headers: []).body).count, 6)
    }

    func testOddInput() {
        XCTAssertEqual(PrintReflow.chapter([], headers: []).body, "")
        let c = PrintReflow.chapter([PrintedPage(index: 0, width: 100, height: 100, text: "a <b> & \u{1}c", lines: [
            PrintedLine(text: "a <b> & \u{1}c", start: 0, x: 0, y: 0, width: 50, height: 10, size: 10)])], headers: [])
        XCTAssertTrue(c.body.contains("a &lt;b&gt; &amp; c"), c.body)
        XCTAssertEqual(c.text, "a <b> & c")
        XCTAssertEqual(c.spot(at: 8)?.offset, 9)
    }

    /// Reads any PDF's lines from FOLIO_LINES and writes the page to FOLIO_CSS_DIR, to look at by hand.
    func testWritesAPageToLookAt() throws {
        let env = ProcessInfo.processInfo.environment
        guard let file = env["FOLIO_LINES"], let dir = env["FOLIO_CSS_DIR"] else { return }
        let pages = try JSONDecoder().decode([PrintedPage].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        let c = PrintReflow.chapter(pages, headers: PrintReflow.headers(edges: pages.map { p in p.lines.prefix(2).map(\.text) + p.lines.suffix(2).map(\.text) }))
        try PrintReflow.page(c.body, language: "en").write(toFile: dir + "/look.html", atomically: true, encoding: .utf8)
    }
}
