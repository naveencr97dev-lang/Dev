import XCTest

/// Goes through the app the way a cook would, one task per test, taking pictures on the way.
final class TourTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func start(_ more: [String] = ["-samples"]) {
        app = XCUIApplication()
        app.launchArguments = ["-tour"] + more
        app.launch()
        addUIInterruptionMonitor(withDescription: "permission") { a in
            for n in ["Allow", "Don’t Allow"] where a.buttons[n].exists { a.buttons[n].tap(); return true }
            return false
        }
    }
    private func shot(_ name: String) {
        // Let pushes and sheets finish moving.
        Thread.sleep(forTimeInterval: 0.8)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    @discardableResult private func see(_ e: XCUIElement, _ s: TimeInterval = 20, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: s), "\(e)", line: line)
        return e
    }
    private func text(_ part: String) -> XCUIElement { app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch } // iOS 18 writes headings in capitals
    private func button(_ part: String) -> XCUIElement { app.buttons.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    /// By position: on iOS 18 a test can't tap a menu in the top bar directly.
    private func more() { see(app.buttons["More"].firstMatch).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    private func open(_ recipe: String) { see(app.buttons["recipe " + recipe]).tap() }
    private func scrollTo(_ e: XCUIElement) { for _ in 0..<8 where !e.isHittable { app.swipeUp(velocity: .slow) }; XCTAssertTrue(e.isHittable, "\(e)") }

    func testFirstRunAndCaption() {
        start([])
        shot("01-first-run")
        see(app.buttons["Add a recipe"]).tap()
        let field = see(app.descendants(matching: .any)["source"].firstMatch)
        shot("02-add")
        field.tap()
        field.typeText("Creamy garlic pasta\nIngredients:\n200g pasta\n3 cloves garlic\n100ml cream\nMethod:\nBoil the pasta for 9 minutes.\nStir everything together.")
        see(app.buttons["Get recipe"]).tap()
        see(text("Please check"))
        shot("03-check")
        app.buttons["Save"].tap()
        see(app.buttons["Start cooking"])
        XCTAssertTrue(text("Creamy garlic pasta").exists)
        shot("04-saved")
    }

    func testReadScaleAndCook() {
        start()
        see(app.buttons["recipe Banana bread"])
        shot("10-recipes")
        open("Beef and broccoli noodles")
        see(app.buttons["Start cooking"])
        shot("11-recipe")
        for _ in 0..<3 { app.buttons["More servings"].tap() }
        see(button("800 g"))
        app.buttons["units"].tap()
        app.buttons["US"].tap()
        see(button("1¾ lb"))
        shot("12-scaled-us")
        let why = button("How was this worked out")
        scrollTo(why)
        why.tap()
        shot("13-nutrition")
        for _ in 0..<5 where !app.buttons["Start cooking"].isHittable { app.swipeDown(velocity: .fast) }
        app.buttons["Start cooking"].tap()
        see(text("Step 1 of 4"))
        shot("14-cook")
        app.buttons["Next step"].tap()
        see(button("Start 4 minutes")).tap()
        app.tap()
        see(app.buttons["Stop timer"])
        shot("15-timer")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("16-cook-landscape")
        XCTAssertTrue(app.buttons["Next step"].isHittable)
        XCUIDevice.shared.orientation = .portrait
    }

    func testPlanAndShop() {
        start()
        open("Red lentil soup")
        see(app.buttons["plan"]).tap()
        see(app.buttons["day 0"])
        shot("20-plan-a-recipe")
        app.buttons["day 0"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        open("Tomato and basil spaghetti")
        see(app.buttons["shop"]).tap()
        see(app.buttons["Undo"]).tap()
        app.buttons["shop"].tap()
        see(app.buttons["Undo"])
        shot("205-undo")
        app.tabBars.buttons["Meal plan"].tap()
        see(text("Red lentil soup"))
        shot("21-plan")
        more()
        see(app.buttons["Add this week to groceries"]).tap()
        app.tabBars.buttons["Groceries"].tap()
        see(text("Carrots"))
        shot("22-groceries")
        button("Carrots").tap()
        let add = see(app.textFields["grocery"])
        add.tap()
        add.typeText("toilet paper, milk\n")
        see(text("Milk"))
        shot("23-groceries-added")
    }

    func testSearchAndAtHome() {
        start()
        let search = see(app.searchFields.firstMatch)
        search.tap()
        search.typeText("lentil")
        see(app.buttons["recipe Red lentil soup"])
        XCTAssertFalse(app.buttons["recipe Banana bread"].exists)
        shot("30-search")
        app.buttons["Close"].firstMatch.exists ? app.buttons["Close"].firstMatch.tap() : app.buttons["Cancel"].firstMatch.tap()
        see(app.tabBars.buttons["At home"]).tap()
        let have = see(app.textFields["have"])
        have.tap()
        have.typeText("bananas, eggs\n")
        see(text("You can cook"))
        shot("31-at-home")
    }

    func testEditBooksSettingsDark() {
        start()
        open("Lemon chicken with potatoes")
        more()
        see(app.buttons["Edit"]).tap()
        see(app.descendants(matching: .any)["ingredients"].firstMatch)
        shot("40-edit")
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        see(app.buttons["Cookbooks"]).tap()
        see(text("Weeknights"))
        shot("41-cookbooks")
        app.buttons["Settings"].tap()
        see(app.buttons["Back up everything"])
        shot("42-settings")
        app.buttons["Back up everything"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20) || app.navigationBars["UIActivityContentView"].waitForExistence(timeout: 5))
        shot("43-backup")
    }

    func testBigTextAndDark() {
        app = XCUIApplication()
        app.launchArguments = ["-tour", "-samples", "-dark", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        shot("50-big-dark")
        open("Banana bread")
        shot("51-big-dark-recipe")
    }

    /// Share, then Ladle, from a real app: Safari.
    func testShareFromSafari() {
        start([])
        see(app.buttons["Add a recipe"])
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        for b in ["Continue", "Not Now", "Close"] where safari.buttons[b].exists { safari.buttons[b].firstMatch.tap() }
        shot("69-safari-start")
        let bar = safari.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'TabBarItemTitle', 'URL', 'CapsuleNavigationBar?isSelected=true'} OR label == 'Address'")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Safari's address bar")
        bar.tap()
        Thread.sleep(forTimeInterval: 2)
        safari.typeText("https://www.bbc.co.uk/food/recipes/easy_chocolate_cake_31070\n")
        Thread.sleep(forTimeInterval: 10)
        shot("70-safari")
        let share = safari.buttons["ShareButton"].firstMatch
        if !share.exists || !share.isHittable { safari.buttons.matching(NSPredicate(format: "identifier == 'MoreMenuButton' OR label IN {'More', 'Page Menu'}")).firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); Thread.sleep(forTimeInterval: 1); shot("71-menu") }
        (share.exists ? share : safari.buttons["Share"].firstMatch).tap()
        Thread.sleep(forTimeInterval: 3)
        shot("72-share-menu")
        let ladle = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'Ladle' AND (elementType == %d OR elementType == %d)", XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.button.rawValue)).firstMatch
        XCTAssertTrue(ladle.waitForExistence(timeout: 20), "Ladle is in the Share menu")
        ladle.tap()
        Thread.sleep(forTimeInterval: 4)
        shot("73-after-ladle")
        // iOS asks "Open in Ladle?" first.
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let asks = [home, safari].map { $0.buttons["Open"].firstMatch }
        if let yes = asks.first(where: { $0.waitForExistence(timeout: 5) }) { print("READ iOS asked first"); yes.tap() }
        let opened = app.wait(for: .runningForeground, timeout: 15)
        print("READ Ladle opened by itself:", opened)
        if !opened {
            // iOS didn't open it: the link must wait on the clipboard.
            XCTAssertTrue(safari.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Link copied'")).firstMatch.waitForExistence(timeout: 5))
            app.activate()
            see(text("Import the link you copied"))
            shot("74-offer")
            return
        }
        see(app.buttons["Start cooking"], 60)
        shot("74-imported")
    }

    /// A link that can't be read can still be kept.
    func testKeepOnlyTheLink() {
        start([])
        see(app.buttons["Add a recipe"]).tap()
        let field = see(app.descendants(matching: .any)["source"].firstMatch)
        field.tap()
        field.typeText("https://example.com/video")
        see(app.buttons["Get recipe"]).tap()
        let keep = see(app.buttons["Save only the link"], 40)
        shot("60-no-recipe")
        keep.tap()
        see(text("Only the link is saved"))
        shot("61-link")
    }

    /// Recipes survive the app being closed at once.
    func testNothingIsLostOnQuit() {
        start()
        open("Banana bread")
        see(app.buttons["4 stars"]).tap()
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        app.launchArguments = ["-tour", "-keep"]
        app.launch()
        open("Banana bread")
        XCTAssertTrue(see(app.buttons["4 stars"]).isSelected)
    }
}
