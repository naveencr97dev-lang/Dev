import XCTest
@testable import FolioCore

final class BookTests: XCTestCase {
    func fixture(_ name: String) -> URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent(name)
    }

    func temp(_ bytes: Data) throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: u)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    func testInflateMatchesPlainText() throws {
        let plain = [UInt8](try Data(contentsOf: fixture("plain.txt")))
        for kind in ["stored", "fixed", "dynamic"] {
            XCTAssertEqual(try Inflate.inflate([UInt8](Data(contentsOf: fixture("deflate-\(kind).bin")))), plain, kind)
        }
    }

    func testBothEPUBVersionsParse() throws {
        for name in ["epub2.epub", "epub3.epub"] {
            let zip = try ZipArchive(url: fixture(name))
            XCTAssertFalse(EPUBParser.isProtected(zip))
            let book = try EPUBParser.parse(zip)
            XCTAssertNotNil(book.title, name)
            XCTAssertFalse(book.info.spine.isEmpty, name)
            XCTAssertFalse(book.info.toc.isEmpty, name)
            for path in book.info.spine { XCTAssertFalse(try zip.data(path).isEmpty, path) }
        }
    }

    func testDamagedZipsThrowInsteadOfCrashing() throws {
        let good = try Data(contentsOf: fixture("epub3.epub"))
        for cut in stride(from: 0, to: good.count, by: 97) {
            if let zip = try? ZipArchive(data: good.prefix(cut)) { _ = try? EPUBParser.parse(zip) }
        }
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var bad = good
            for _ in 0..<6 { bad[Int.random(in: 0..<bad.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng) }
            guard let zip = try? ZipArchive(data: bad) else { continue }
            for e in zip.entries { _ = try? zip.data(for: e) }
            _ = try? EPUBParser.parse(zip)
        }
    }

    func testSniffsRealTypeNotTheName() throws {
        XCTAssertEqual(try BookSniffer.format(of: temp(Data("\n\n%PDF-1.7 ...".utf8))), .pdf)
        XCTAssertEqual(try BookSniffer.format(of: fixture("epub3.epub")), .epub)
        for bad in ["<!DOCTYPE html><html>", "hello", ""] {
            XCTAssertThrowsError(try BookSniffer.format(of: temp(Data(bad.utf8))), bad)
        }
        do {
            _ = try BookSniffer.format(of: temp(Data("<!DOCTYPE html><html>".utf8)))
        } catch { XCTAssertTrue(error.localizedDescription.contains("web page")) }
    }

    func testHashDependsOnContent() throws {
        let a = try BookSniffer.hash(of: temp(Data("a".utf8)))
        XCTAssertEqual(a, try BookSniffer.hash(of: temp(Data("a".utf8))))
        XCTAssertNotEqual(a, try BookSniffer.hash(of: temp(Data("b".utf8))))
    }

    func testDownloadAddresses() {
        XCTAssertEqual(BookSniffer.downloadURL(from: " http://example.org/a%20b.epub ")?.absoluteString, "https://example.org/a%20b.epub")
        XCTAssertEqual(BookSniffer.downloadURL(from: "example.org/x.pdf?d=1")?.absoluteString, "https://example.org/x.pdf?d=1")
        for bad in ["", "hello", "two words.com", "file:///etc/passwd", "ftp://example.org/x"] {
            XCTAssertNil(BookSniffer.downloadURL(from: bad), bad)
        }
    }

    func testTitles() {
        XCTAssertEqual(BookSniffer.title(fromFileName: "the_great%20gatsby.pdf"), "the great gatsby")
        XCTAssertEqual(BookSniffer.usefulTitle("  Dracula "), "Dracula")
        for junk in ["Microsoft Word - draft3", "untitled", "book.indd", "", nil] { XCTAssertNil(BookSniffer.usefulTitle(junk)) }
    }

    func testSearch() {
        let text = "A café by the sea. The CAFE closed."
        let hits = BookSearch.find("cafe", in: text, section: 2)
        XCTAssertEqual(hits.map(\.match), ["café", "CAFE"])
        XCTAssertEqual(hits.map(\.occurrence), [0, 1])
        XCTAssertGreaterThan(hits[1].fraction, 0.5)
        XCTAssertEqual(BookSearch.find("c", in: text, section: 0), [])
    }

    func testProgress() {
        var b = Book(format: .pdf, title: "T", originalName: "", fileHash: "", sectionCount: 11)
        XCTAssertEqual(b.progress, 0)
        b.lastOpened = Date()
        b.position.section = 5
        XCTAssertEqual(b.progress, 0.5)
        b.position.section = 10
        XCTAssertEqual(b.progress, 1)
        b.position.section = 2
        b.finished = Date()
        XCTAssertEqual(b.progress, 1)
    }

    func testProgressAndPlaceAgree() {
        let info = EPUBInfo(spine: ["a", "b", "c"], spineSizes: [10, 70, 20], toc: [], coverPath: nil)
        for s in [0, 0.05, 0.1, 0.5, 0.79, 0.95, 1] {
            let p = info.place(at: s)
            XCTAssertEqual(info.progress(chapter: p.section, fraction: p.fraction), s, accuracy: 1e-9)
        }
        XCTAssertEqual(info.place(at: 0.5).section, 1)
    }

    func testNotebookIsInReadingOrder() {
        var b = Book(format: .pdf, title: "T", author: "A", originalName: "", fileHash: "", sectionCount: 11)
        func h(_ page: Int, _ q: String, y: Double) -> Highlight {
            Highlight(section: page, quote: q, color: .yellow, rects: [PageRect(x: 0, y: y, width: 9, height: 9)])
        }
        b.highlights = [h(3, "low", y: 10), h(3, "high", y: 500), h(1, "first", y: 0)]
        b.highlights[0].note = "my note"
        XCTAssertEqual(b.notebookMarkdown(), "# T\n\nA\n\n## Page 2\n\n> first\n\n## Page 4\n\n> high\n\n> low\n\nmy note\n")
    }

    func testMarginTrim() throws {
        var g = [UInt8](repeating: 255, count: 100 * 200)
        for y in 40..<160 { for x in 20..<90 { g[y * 100 + x] = 0 } }
        let i = try XCTUnwrap(MarginTrim.insets(gray: g, width: 100, height: 200))
        XCTAssertEqual(i, .init(left: 0.2, top: 0.2, right: 0.1, bottom: 0.2))
        XCTAssertNil(MarginTrim.insets(gray: [UInt8](repeating: 250, count: 20_000), width: 100, height: 200))
        let c = MarginTrim.combine([i, .init(left: 0.05, top: 0.3, right: 0.3, bottom: 0)], keep: 0)
        XCTAssertEqual(c, .init(left: 0.05, top: 0.2, right: 0.1, bottom: 0))
        XCTAssertEqual(MarginTrim.combine([]), .none)
    }
}
