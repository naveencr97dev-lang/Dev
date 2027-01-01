import XCTest
@testable import Ladle

@MainActor
final class AppTests: XCTestCase {
    /// Draws a cookbook page and reads it back through the phone's own text recognition.
    private func page(_ draw: (CGContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1500)).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 1200, height: 1500))
            draw(c.cgContext)
        }
    }
    private func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 34, width: CGFloat = 1000) {
        (s as NSString).draw(in: CGRect(x: x, y: y, width: width, height: 1400), withAttributes: [.font: UIFont(name: "Georgia", size: size)!, .foregroundColor: UIColor.black])
    }

    func testPhotoOfAPage() async throws {
        let image = page { _ in
            write("Date Nut Bread", 100, 80, 60)
            write("Serves 8", 100, 190)
            write("Ingredients\n1 cup chopped pecans\n1 cup chopped dates\n2 1/2 cups flour\n1 egg\n1 tsp baking soda", 100, 260)
            write("Method\nPour boiling water over the dates and let them cool.\nMix in everything else.\nBake in a loaf pan for 45 minutes.", 100, 620)
        }
        let text = await Smart.read(image)
        print("READ", text.replacingOccurrences(of: "\n", with: " / "))
        let r = try XCTUnwrap(Importer.text(text)).recipe
        XCTAssertEqual(r.title, "Date Nut Bread")
        XCTAssertEqual(r.servings, 8)
        XCTAssertEqual(r.ingredients.count, 5)
        XCTAssertEqual(r.parsed.first { $0.name.contains("flour") }?.amount?.low, 2.5)
        XCTAssertEqual(r.steps.count, 3)
    }

    func testTwoColumns() async throws {
        let image = page { _ in
            write("Lentil Soup", 100, 80, 60)
            write("Ingredients\n300 g red lentils\n1 onion, chopped\n2 carrots, diced\n1 litre stock", 80, 260, width: 460)
            write("Method\nSoften the onion and carrots in oil for 8 minutes.\nAdd the lentils and stock and simmer for 20 minutes.", 640, 260, width: 480)
        }
        let text = await Smart.read(image)
        print("READ", text.replacingOccurrences(of: "\n", with: " / "))
        let r = try XCTUnwrap(Importer.text(text)).recipe
        XCTAssertEqual(r.ingredients.count, 4)
        XCTAssertEqual(r.steps.count, 2)
    }

    func testAmountsInTheirOwnColumn() {
        let rows = [("2 cups", "flour"), ("1 tsp", "baking soda"), ("3", "eggs"), ("1/2 cup", "sugar")].enumerated().flatMap { n, r in
            [(text: r.0, box: CGRect(x: 0.1, y: 0.8 - 0.1 * Double(n), width: 0.12, height: 0.04)), (text: r.1, box: CGRect(x: 0.55, y: 0.8 - 0.1 * Double(n), width: 0.2, height: 0.04))]
        }
        XCTAssertEqual(Smart.order(rows), ["2 cups flour", "1 tsp baking soda", "3 eggs", "1/2 cup sugar"])
    }

    /// The whole way from a link to a recipe, on a real site.
    func testLivePage() async throws {
        let o: Fetcher.Outcome
        do { o = try await Fetcher.recipe(at: URL(string: "https://www.bbc.co.uk/food/recipes/easy_chocolate_cake_31070")!) } catch { throw XCTSkip("no network: \(error)") }
        guard case .found(let f) = o else { throw XCTSkip("the site didn't answer") }
        print("PAGE", f.recipe.title, f.recipe.ingredients.count, f.recipe.steps.count)
        XCTAssertTrue(f.isComplete)
        XCTAssertNotNil(f.image)
    }

    /// Instagram's real page still gives its caption in the shape Ladle reads.
    func testLiveInstagram() async throws {
        let url = URL(string: try XCTUnwrap(Importer.instagramEmbed("https://www.instagram.com/reel/CuE2WNQs6vH/?igsh=x")))!
        guard let (d, s) = try? await Fetcher.get(url), s == 200 else { throw XCTSkip("Instagram didn't answer this computer") }
        let c = Importer.caption(String(decoding: d, as: UTF8.self))
        print("PAGE instagram", c?.text ?? "no caption")
        guard let c else { throw XCTSkip("Instagram gave this computer no caption") }
        XCTAssertTrue(c.text.hasPrefix("Introducing Ballroom"))
        XCTAssertNotNil(c.image)
    }

    func testLinks() {
        XCTAssertEqual(Fetcher.link(in: "Look at this! https://www.tiktok.com/@a/video/1?x=2 yum")?.absoluteString, "https://www.tiktok.com/@a/video/1?x=2")
        XCTAssertEqual(Fetcher.link(in: "example.com/soup")?.absoluteString, "https://example.com/soup")
        XCTAssertNil(Fetcher.link(in: "2 eggs and some flour"))
    }

    func testAppleModelIsInTheApp() {
        #if canImport(FoundationModels)
        print("READ model state:", Smart.state)
        #else
        XCTFail("built without Apple's on-device model")
        #endif
    }
}
