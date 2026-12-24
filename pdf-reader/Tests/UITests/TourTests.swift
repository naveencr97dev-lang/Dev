import XCTest

/// Uses the app the way a reader would, and keeps a screenshot of each screen.
final class TourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func launch(library: String, importing: Bool) {
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = library
        app.launchEnvironment["FOLIO_TEST_IMPORT"] = nil
        if importing {
            let dir = Bundle(for: Self.self).url(forResource: "Samples", withExtension: nil)!
            app.launchEnvironment["FOLIO_TEST_IMPORT"] = ["sample.epub", "sample.pdf", "book.pdf"].map { dir.appendingPathComponent($0).path }.joined(separator: "|")
        }
        app.launch()
    }

    private func book(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }

    private func tap(_ e: XCUIElement, _ line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), "\(e)", line: line)
        e.tap()
    }

    /// Beside the card, where the page shows.
    private func closeCard() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.78)).tap(); usleep(600_000) }

    private func middle(_ x: Double = 0.5) { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap() }

    func testReadBothBooks() {
        launch(library: "empty-" + UUID().uuidString, importing: false)
        XCTAssertTrue(app.staticTexts["No books yet"].waitForExistence(timeout: 15))
        shot("01 empty")
        app.terminate()

        let library = "tour-" + UUID().uuidString
        launch(library: library, importing: true)
        XCTAssertTrue(book("Lighthouse").waitForExistence(timeout: 20))
        XCTAssertTrue(book("Learn").waitForExistence(timeout: 20))
        shot("02 library")

        // PDF: go to a page, lock, leave, come back to it after a restart.
        tap(book("Lighthouse"))
        let place = app.staticTexts["place"]
        XCTAssertTrue(place.waitForExistence(timeout: 15))
        sleep(1)
        shot("03 pdf")
        tap(app.buttons["Contents"])
        tap(app.staticTexts["Part 2"])
        XCTAssertTrue(app.staticTexts["Page 11 of 30"].waitForExistence(timeout: 10))
        shot("03 pdf after a jump")
        tap(app.buttons["More"])
        shot("03 more")
        tap(app.buttons["Add bookmark"])
        tap(app.buttons["More"])
        XCTAssertTrue(app.buttons["Remove bookmark"].waitForExistence(timeout: 5))
        closeCard()
        tap(app.buttons["Display"])
        tap(app.switches["Trim margins"].switches.firstMatch)
        sleep(2)
        shot("04 pdf display")
        for colour in ["Black", "Sepia", "Automatic"] {
            tap(app.buttons[colour])
            sleep(1)
            if colour != "Automatic" { shot("04 pdf \(colour)") }
        }
        closeCard()
        tap(app.buttons["More"])
        tap(app.buttons["Lock page"])
        app.swipeUp()
        shot("05 pdf locked")
        tap(app.buttons["Unlock page"])
        let label = place.label
        tap(app.buttons["Library"])
        app.terminate()
        launch(library: library, importing: false)
        tap(book("Lighthouse"))
        XCTAssertTrue(place.waitForExistence(timeout: 15))
        sleep(1)
        XCTAssertEqual(place.label, label, "same page after a restart")

        // Select a word and highlight it.
        middle()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1.2)
        tap(app.buttons["Highlight Yellow"])
        sleep(1)
        shot("06 pdf highlight")
        if !app.buttons["Notes and bookmarks"].exists { middle() }
        tap(app.buttons["Notes and bookmarks"])
        sleep(1)
        shot("07 highlights list")
        app.swipeDown(velocity: .fast)
        sleep(1)
        if !app.buttons["Library"].isHittable { middle() }
        tap(app.buttons["Library"])

        // EPUB: turn pages by swiping and tapping, into the next chapter.
        tap(book("Learn"))
        XCTAssertTrue(place.waitForExistence(timeout: 15))
        sleep(1)
        shot("08 epub")
        let start = place.label
        middle()
        for _ in 0..<4 { app.swipeLeft(); usleep(700_000) }
        for _ in 0..<3 { middle(0.92); usleep(700_000) }
        shot("09 epub page")
        middle()
        XCTAssertTrue(place.waitForExistence(timeout: 5))
        XCTAssertNotEqual(place.label, start)
        tap(app.buttons["Display"])
        sleep(1)
        shot("10 epub display")
        closeCard()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shot("11 epub landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        if !app.buttons["Library"].isHittable { middle() }
        tap(app.buttons["Library"])
        tap(app.buttons["Settings"])
        sleep(1)
        shot("12 settings")
    }

    func testFilePickerAppears() {
        launch(library: "files-" + UUID().uuidString, importing: true)
        XCTAssertTrue(book("Lighthouse").waitForExistence(timeout: 30))
        XCTAssertTrue(book("Learn").waitForExistence(timeout: 30))
        // XCTest can't press a toolbar menu directly ("failed to scroll to visible"), so tap where it is.
        app.buttons["Add books"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tap(app.buttons["Choose Files"])
        let browse = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Browse' OR label == 'Recents'")).firstMatch
        let appeared = browse.waitForExistence(timeout: 60)
        if !appeared { shot("13 no file picker") }
        XCTAssertTrue(appeared, "the file picker appears")
        sleep(2)
        shot("13 file picker")
    }

    func testBackupFileCanBeSaved() {
        launch(library: "backup-" + UUID().uuidString, importing: true)
        XCTAssertTrue(book("Lighthouse").waitForExistence(timeout: 30))
        tap(app.buttons["Settings"])
        tap(app.buttons["Save a Backup File"])
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch
        let began = Date()
        let appeared = save.waitForExistence(timeout: 90)
        print("Share screen after \(Date().timeIntervalSince(began)) s")
        shot("14 backup file")
        XCTAssertTrue(appeared, "the share screen offers Save to Files")
    }

    /// A printed book opens as text that fits the phone, and the original pages are one tap away.
    func testReadAPrintedBook() {
        launch(library: "print-" + UUID().uuidString, importing: true)
        tap(book("Printed Lamp"))
        let place = app.staticTexts["place"]
        XCTAssertTrue(place.waitForExistence(timeout: 30))
        sleep(2)
        shot("20 text with bars")
        tap(app.buttons["Contents"])
        tap(app.staticTexts["Chapter 3"])
        sleep(2)
        shot("21 text after a jump")
        tap(app.buttons["Display"])
        sleep(1)
        shot("22 text display")
        tap(app.buttons["Black"])
        sleep(1)
        shot("23 text black display")
        closeCard()
        middle()
        sleep(1)
        shot("24 text black")
        for _ in 0..<4 { app.swipeLeft(); usleep(700_000) }
        shot("25 text further on")
        tap(app.buttons["Add bookmark"])
        sleep(1)
        shot("26 text bookmarked")
        middle()
        tap(app.buttons["Display"])
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shot("27 text display landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        tap(app.buttons["Sepia"])
        let before = place.label
        tap(app.buttons["Original pages"])
        sleep(3)
        shot("28 original pages")
        XCTAssertEqual(place.label, before, "the same page in both views")
    }

    func testFolders() {
        launch(library: "folders-" + UUID().uuidString, importing: true)
        XCTAssertTrue(book("Printed Lamp").waitForExistence(timeout: 30))
        for name in ["Productivity", "AI Engineering"] {
            tap(app.buttons["New Folder"])
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.typeText(name)
            tap(app.buttons["Save"])
            sleep(1)
        }
        tap(book("Productivity"))
        tap(app.buttons["Choose Books"].firstMatch)
        sleep(1)
        shot("30 folder books")
        tap(book("Printed Lamp"))
        tap(app.buttons["Done"])
        sleep(1)
        shot("31 folder")
        XCTAssertTrue(book("Printed Lamp").exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        shot("32 library with folders")
    }
}
