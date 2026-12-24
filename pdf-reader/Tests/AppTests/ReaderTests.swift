import PDFKit
import WebKit
import XCTest
@testable import Folio

/// Runs both readers for real, in a window, on the simulator.
@MainActor
final class ReaderTests: XCTestCase {
    private var root: URL!
    private var library: Library!
    private var window: UIWindow!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("test-" + UUID().uuidString)
        library = Library(root: root)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 740)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
    }

    override func tearDown() async throws {
        window.isHidden = true
        try? FileManager.default.removeItem(at: root)
    }

    private func sample(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Samples", withExtension: nil)).appendingPathComponent(name)
    }

    private func wait(_ what: String, _ seconds: Double = 15, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { return XCTFail("Timed out: \(what)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func add(_ name: String) async throws -> Book {
        library.importFiles([try sample(name)])
        let began = Date()
        try await wait("import", 60) { library.jobs.isEmpty }
        print("Import took \(Date().timeIntervalSince(began)) s: \(name)")
        XCTAssertNil(library.notice, library.notice?.text ?? "")
        return try XCTUnwrap(library.books.last)
    }

    private func open<R: Reader>(_ reader: R, paged: Bool = false) async throws -> R {
        library.updateSettings { $0.pagedPDF = paged; $0.pagedEPUB = paged }
        let view = reader.makeView(), host = window.rootViewController!.view!
        host.subviews.forEach { $0.removeFromSuperview() }
        view.frame = host.bounds
        host.addSubview(view)
        reader.apply(library.settings, dark: false)
        try await wait("open", 60) { !reader.isLoading }
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertNil(reader.failure)
        return reader
    }

    /// Waits for the page to come to rest, then reads the place from the screen itself.
    private func settle(_ r: PDFReader) async throws {
        try await wait("settle") { !r.isPlacing }
        r.capture()
    }

    private func close(_ reader: Reader) {
        reader.capture()
        reader.close()
        library.flush()
    }

    // MARK: Import

    func testImportReadsDetailsAndSpotsDuplicates() async throws {
        let pdf = try await add("sample.pdf")
        XCTAssertEqual(pdf.title, "The Lighthouse Notes")
        XCTAssertEqual(pdf.author, "Folio Tests")
        XCTAssertEqual(pdf.sectionCount, 30)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.shelf!.coverURL(pdf.id).path))
        let epub = try await add("sample.epub")
        XCTAssertEqual(epub.format, .epub)
        library.importFiles([try sample("sample.pdf")])
        try await wait("duplicate") { library.jobs.isEmpty }
        XCTAssertEqual(library.books.count, 2)
        XCTAssertEqual(library.notice?.title, "Already in your library")
        // Everything is still there after a restart.
        XCTAssertEqual(Set(Library(root: root).books.map(\.id)), [pdf.id, epub.id])
    }

    func testDeletedBookComesBackWithItsNotes() async throws {
        let b = try await add("sample.pdf")
        library.update(b.id) { $0.highlights = [Highlight(section: 0, quote: "q", color: .blue)] }
        library.delete(b.id)
        XCTAssertTrue(library.books.isEmpty)
        library.importFiles([try sample("sample.pdf")])
        try await wait("re-import") { library.jobs.isEmpty }
        XCTAssertEqual(library.books.first?.highlights.count, 1)
    }

    func testBackupFileRestoresIntoAnEmptyLibrary() async throws {
        let b = try await add("sample.pdf")
        library.update(b.id) { $0.highlights = [Highlight(section: 3, quote: "q", color: .blue)] }
        let made = await library.makeBackupFile()
        let file = try XCTUnwrap(made)
        XCTAssertNil(library.notice)
        let other = root.appendingPathComponent("other")
        let fresh = Library(root: other)
        fresh.restoreBackup(from: file)
        try await wait("restore", 60) { !fresh.isBackingUp }
        XCTAssertEqual(fresh.notice?.title, "Restore finished")
        XCTAssertEqual(fresh.books, library.books)
    }

    // MARK: PDF

    func testPDFReopensAtTheExactPlace() async throws {
        let b = try await add("sample.pdf")
        for paged in [false, true] {
            for place in [Position(section: 7, fraction: paged ? 0 : 0.4), Position(section: 29), Position(section: 0)] {
                let r = try await open(PDFReader(book: library.book(b.id)!, library: library), paged: paged)
                r.move(to: place)
                try await settle(r)
                close(r)
                let saved = library.book(b.id)!.position
                XCTAssertEqual(saved.section, place.section, "paged \(paged)")
                XCTAssertEqual(saved.fraction, place.fraction, accuracy: 0.02, "paged \(paged) page \(place.section)")
                // Open and close again without moving: no drift.
                let again = try await open(PDFReader(book: library.book(b.id)!, library: library), paged: paged)
                try await settle(again)
                close(again)
                XCTAssertEqual(library.book(b.id)!.position.section, saved.section)
                XCTAssertEqual(library.book(b.id)!.position.fraction, saved.fraction, accuracy: 0.01, "drift, paged \(paged)")
            }
        }
        XCTAssertEqual(Library(root: root).books.first?.position, library.book(b.id)!.position, "saved to disk")
    }

    func testPDFKeepsPlaceThroughRotationAndTrim() async throws {
        let b = try await add("sample.pdf")
        let r = try await open(PDFReader(book: b, library: library))
        r.move(to: Position(section: 12, fraction: 0.3))
        try await settle(r)
        let view = r.makeView(), wide = r.pdf.scaleFactor
        view.frame = CGRect(x: 0, y: 0, width: 740, height: 402)
        try await Task.sleep(for: .milliseconds(300))
        try await settle(r)
        XCTAssertEqual(r.place.section, 12)
        XCTAssertEqual(r.place.fraction, 0.3, accuracy: 0.03)
        view.frame = CGRect(x: 0, y: 0, width: 402, height: 740)
        r.capture()   // Saving in the middle of a rotation must not record the wrong place.
        XCTAssertEqual(r.place.fraction, 0.3, accuracy: 0.03, "saved mid-rotation")
        try await Task.sleep(for: .milliseconds(300))
        try await settle(r)
        XCTAssertEqual(r.place.section, 12)
        XCTAssertEqual(r.place.fraction, 0.3, accuracy: 0.03, "rotated back")

        library.update(b.id) { $0.trimMargins = true }
        r.applyTrim()
        try await wait("trim") { r.pdf.document!.page(at: 3)!.bounds(for: .cropBox).width < 380 }
        try await Task.sleep(for: .milliseconds(300))
        try await settle(r)
        XCTAssertGreaterThan(r.pdf.scaleFactor, wide * 1.1, "text gets larger")
        XCTAssertEqual(r.place.section, 12)
        XCTAssertEqual(r.place.fraction, 0.3, accuracy: 0.03)
        library.update(b.id) { $0.trimMargins = false }
        r.applyTrim()
        try await Task.sleep(for: .milliseconds(300))
        try await settle(r)
        XCTAssertEqual(r.place.fraction, 0.3, accuracy: 0.03)
        close(r)
    }

    func testClosingEarlyKeepsThePlace() async throws {
        for (name, place) in [("sample.pdf", Position(section: 12, fraction: 0.3)), ("long.epub", Position(section: 1, fraction: 0.5, offset: 7000))] {
            let b = try await add(name)
            library.setPlace(place, in: b.id)
            for delay in [0, 100, 300, 700, 1500] {
                let book = library.book(b.id)!
                let r: Reader = book.format == .pdf ? PDFReader(book: book, library: library) : EPUBReader(book: book, library: library)
                let view = r.makeView(), host = window.rootViewController!.view!
                view.frame = host.bounds
                host.addSubview(view)
                r.apply(library.settings, dark: false)
                try await Task.sleep(for: .milliseconds(delay))
                close(r)
                view.removeFromSuperview()
                let now = library.book(b.id)!.position
                XCTAssertEqual(now.section, place.section, "\(name) closed after \(delay) ms")
                if place.offset != nil { XCTAssertEqual(now.offset, place.offset, "\(name) closed after \(delay) ms") }
                else { XCTAssertEqual(now.fraction, place.fraction, accuracy: 0.01, "\(name) closed after \(delay) ms") }
            }
        }
    }

    func testPDFHighlightSearchAndContents() async throws {
        let b = try await add("sample.pdf")
        let before = try Data(contentsOf: library.shelf!.fileURL(b))
        let r = try await open(PDFReader(book: b, library: library))
        XCTAssertEqual(r.contents().map(\.title), ["Part 1", "Part 2", "Part 3"])
        XCTAssertEqual(r.contents().map(\.section), [0, 10, 20])

        let hits = await r.search("keeper of page 17")
        XCTAssertEqual(hits.count, 28)
        let hit = try XCTUnwrap(hits.last)
        XCTAssertEqual(hit.section, 16)
        r.open(hit)
        try await Task.sleep(for: .milliseconds(600))
        let found = try XCTUnwrap(r.pdf.highlightedSelections?.first)
        XCTAssertEqual(found.string?.collapsed, "keeper of page 17")

        let page = r.pdf.document!.page(at: 16)!
        r.pdf.setCurrentSelection(found, animate: false)
        try await wait("selection") { r.hasSelection }
        let made = await r.highlight(.green)
        XCTAssertEqual(made?.quote, "keeper of page 17")
        XCTAssertEqual(made?.section, 16)
        XCTAssertEqual(page.annotations.filter { $0.type == "Highlight" }.count, 1)
        library.update(b.id) { $0.removeHighlight(made!.id) }
        r.drawHighlights()
        XCTAssertEqual(page.annotations.filter { $0.type == "Highlight" }.count, 0)
        close(r)
        XCTAssertEqual(try Data(contentsOf: library.shelf!.fileURL(b)), before, "the book file is never changed")
    }

    // MARK: EPUB

    private func js(_ r: EPUBReader, _ code: String) async throws -> Any? { try await r.web!.evaluateJavaScript(code) }

    func testEPUBReopensAtTheExactPlace() async throws {
        let b = try await add("long.epub")
        for paged in [true, false] {
            let r = try await open(EPUBReader(book: library.book(b.id)!, library: library), paged: paged)
            r.move(to: Position(section: 1, fraction: 0.5))
            try await wait("chapter 2") { r.place.section == 1 && r.place.offset != nil }
            try await Task.sleep(for: .milliseconds(900))
            close(r)
            let saved = library.book(b.id)!.position
            XCTAssertEqual(saved.section, 1)
            XCTAssertGreaterThan(saved.offset ?? 0, 3000)
            let again = try await open(EPUBReader(book: library.book(b.id)!, library: library), paged: paged)
            try await Task.sleep(for: .milliseconds(1500))
            let shown = try await js(again, "Folio.shows(\(saved.offset ?? -1))") as? Bool
            XCTAssertEqual(shown, true, "the saved text is on screen, paged \(paged)")
            close(again)
            let second = library.book(b.id)!.position
            XCTAssertEqual(second.section, 1)
            XCTAssertEqual(second.offset, saved.offset, "paged \(paged)")
        }
    }

    func testEPUBKeepsPlaceThroughFontAndRotation() async throws {
        let b = try await add("long.epub")
        for paged in [true, false, true, true] {
            let r = try await open(EPUBReader(book: library.book(b.id)!, library: library), paged: paged)
            r.move(to: Position(section: 1, fraction: 0.5))
            try await wait("chapter 2") { r.place.section == 1 && r.place.offset != nil }
            try await Task.sleep(for: .milliseconds(1500))
            let start = try XCTUnwrap(r.place.offset)
            XCTAssertGreaterThan(start, 3000)
            library.updateSettings { $0.fontSize = 180 }
            r.apply(library.settings, dark: false)
            try await Task.sleep(for: .milliseconds(900))
            r.makeView().frame = CGRect(x: 0, y: 0, width: 740, height: 402)
            try await Task.sleep(for: .milliseconds(900))
            r.makeView().frame = CGRect(x: 0, y: 0, width: 402, height: 740)
            library.updateSettings { $0.fontSize = 100 }
            r.apply(library.settings, dark: false)
            try await Task.sleep(for: .milliseconds(900))
            // A slow machine takes a while to redraw. The text must come back, and then stay.
            let began = Date()
            var shown = false
            while !shown, Date().timeIntervalSince(began) < 10 {
                try await Task.sleep(for: .milliseconds(100))
                shown = try await js(r, "Folio.shows(\(start))") as? Bool ?? false
            }
            print("Text back after \(Date().timeIntervalSince(began)) s")
            var state = try await js(r, "Folio.state()") as? String ?? ""
            XCTAssertTrue(shown, "the same text comes back, paged \(paged), start \(start): \(state)")
            try await Task.sleep(for: .milliseconds(3500))
            shown = try await js(r, "Folio.shows(\(start))") as? Bool ?? false
            state = try await js(r, "Folio.state()") as? String ?? ""
            XCTAssertTrue(shown, "and stays, paged \(paged), start \(start): \(state)")
            XCTAssertEqual(r.place.section, 1)
            XCTAssertEqual(r.place.offset, start, "paged \(paged): \(state)")
            close(r)
        }
    }

    func testEPUBRepairsBrokenTextAndKeepsThePlace() async throws {
        let b = try await add("scanned.epub")
        let r = try await open(EPUBReader(book: b, library: library), paged: true)
        func count(_ selector: String) async throws -> Int { try await js(r, "document.querySelectorAll('\(selector)').length") as? Int ?? -1 }
        var joined = try await count(".folio-p"), hidden = try await count("p.folio-gone")
        XCTAssertGreaterThan(joined, 5)
        XCTAssertEqual(hidden, 12, "every page header is hidden")
        let words = try await js(r, "(function () { getSelection().selectAllChildren(document.querySelector('.folio-p')); var s = getSelection().toString(); getSelection().removeAllRanges(); return s; })()") as? String
        XCTAssertTrue(words?.collapsed.hasPrefix("The keeper lit the lamp before the storm came in, and the old house shook while he sat watching the water with his extraordinary patience") == true, words ?? "")

        // Turning the repair off and on keeps the same words on screen.
        r.move(to: Position(section: 0, fraction: 0.5))
        try await wait("middle") { (r.place.offset ?? 0) > 1000 }
        let offset = try XCTUnwrap(r.place.offset)
        for on in [false, true] {
            library.update(b.id) { $0.repairText = on }
            r.applyRepair()
            try await Task.sleep(for: .milliseconds(1500))
            joined = try await count(".folio-p")
            XCTAssertEqual(joined > 0, on)
            XCTAssertEqual(r.place.offset, offset)
            let shown = try await js(r, "Folio.shows(\(offset))") as? Bool
            XCTAssertEqual(shown, true, "repair \(on)")
        }

        // A sound chapter is left alone.
        r.move(to: Position(section: 1))
        try await wait("chapter 2") { r.place.section == 1 }
        joined = try await count(".folio-p")
        hidden = try await count(".folio-gone")
        XCTAssertEqual(joined + hidden, 0)
        close(r)
    }

    func testEPUBTurnsThroughTheWholeBookAndBack() async throws {
        let b = try await add("long.epub")
        let r = try await open(EPUBReader(book: b, library: library), paged: true)
        r.move(to: .start)
        try await Task.sleep(for: .milliseconds(500))
        // Three times, as a wrong turn can be rare.
        for direction in [1, -1, 1, -1, 1, -1] {
            // Every turn must land on the very next page, or the first or last page of the next chapter.
            var steps = 0
            while steps < 400 {
                let section = r.place.section, page = r.page, pages = r.pages
                let atEnd = direction == 1 ? section == 3 && page == pages - 1 : section == 0 && page == 0
                r.turn(direction)
                if atEnd { break }
                try await wait("turn \(steps) from \(section):\(page)") { r.place.section != section || r.page != page }
                if r.place.section == section {
                    if r.page != page + direction {
                        let state = try await js(r, "Folio.state()") as? String ?? ""
                        print("Wrong turn from \(section):\(page) of \(pages): \(state)")
                    }
                    XCTAssertEqual(r.page, page + direction, "chapter \(section), \(pages) pages before, \(r.pages) after")
                } else {
                    XCTAssertEqual(page, direction == 1 ? pages - 1 : 0, "left the chapter early")
                    XCTAssertEqual(r.place.section, section + direction)
                    XCTAssertEqual(r.page, direction == 1 ? 0 : r.pages - 1)
                }
                steps += 1
            }
            XCTAssertGreaterThan(steps, 10)
            try await Task.sleep(for: .milliseconds(500))
            if direction == 1 {
                XCTAssertEqual(r.progress, 1, accuracy: 0.001)
            } else {
                XCTAssertEqual(r.place.section, 0)
                XCTAssertEqual(r.progress, 0, accuracy: 0.001)
            }
        }
        close(r)
    }

    func testEPUBHighlightAndSearch() async throws {
        let b = try await add("sample.epub")
        let r = try await open(EPUBReader(book: b, library: library), paged: true)
        XCTAssertFalse(r.contents().isEmpty)
        let hits = await r.search("the")
        let hit = try XCTUnwrap(hits.last)
        r.open(hit)
        // The mark fades after a moment, so look for it straight away.
        var marks: Int?
        for _ in 0..<100 where (marks ?? 0) == 0 {
            marks = try? await js(r, "document.querySelectorAll('mark.folio-find').length") as? Int
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertGreaterThan(marks ?? 0, 0)

        _ = try await js(r, "var p = document.querySelector('p'); var s = getSelection(); s.removeAllRanges(); var a = document.createRange(); a.selectNodeContents(p); s.addRange(a); 1")
        try await wait("selection") { r.hasSelection }
        let highlighted = await r.highlight(.pink)
        let made = try XCTUnwrap(highlighted)
        XCTAssertGreaterThan(made.quote.count, 3)
        try await Task.sleep(for: .milliseconds(300))
        let drawn = try await js(r, "[...document.querySelectorAll('mark.folio-hl')].map(m => m.textContent).join('').replace(/\\s+/g, ' ').trim()") as? String
        XCTAssertEqual(drawn, made.quote)
        close(r)
        let again = try await open(EPUBReader(book: library.book(b.id)!, library: library), paged: true)
        again.open(made)
        try await Task.sleep(for: .milliseconds(1000))
        let kept = try await js(again, "[...document.querySelectorAll('mark.folio-hl')].map(m => m.textContent).join('').replace(/\\s+/g, ' ').trim()") as? String
        XCTAssertEqual(kept, made.quote, "still marked after reopening")
        close(again)
    }
}
