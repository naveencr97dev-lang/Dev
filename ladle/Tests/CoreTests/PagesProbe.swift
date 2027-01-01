import XCTest
@testable import LadleCore

/// Prints what Ladle makes of saved web pages. Runs only when asked:  LADLE_PAGES=/folder swift test --filter PagesProbe
final class PagesProbe: XCTestCase {
    func testPages() throws {
        guard let dir = ProcessInfo.processInfo.environment["LADLE_PAGES"] else { throw XCTSkip("no pages given") }
        let full = ProcessInfo.processInfo.environment["LADLE_FULL"] != nil
        for f in try FileManager.default.contentsOfDirectory(atPath: dir).sorted() where f.hasSuffix(".html") {
            let html = String(decoding: try Data(contentsOf: URL(fileURLWithPath: dir + "/" + f)), as: UTF8.self), t = Date()
            guard let p = Importer.page(html, url: nil) else { print("##", f, "NOTHING"); continue }
            let r = p.recipe, e = r.estimate
            print("##", f, r.title, "| serves", r.servings, r.yield ?? "-", "| min", r.minutes ?? 0, "| ingr", r.ingredients.count, "steps", r.steps.count, "| photo", p.image != nil, "| tags", r.tags,
                  "| est \(Int(e.perServing.kcal)) kcal \(Int(e.perServing.protein))p \(Int(e.perServing.carbs))c \(Int(e.perServing.fat))f", "site", r.published.map { "\(Int($0.kcal)) \(Int($0.protein))p \(Int($0.carbs))c \(Int($0.fat))f" } ?? "-",
                  "missed", e.missed, String(format: "%.2fs", Date().timeIntervalSince(t)))
            guard full else { continue }
            for i in r.ingredients { let x = Ingredient(i.text); print(i.isHeading ? "  [\(i.text)]" : "  \(i.text)\n      => 2x: \(x.text(scale: 2)) | metric: \(x.text(system: .metric)) | us: \(x.text(system: .us)) | \(x.food?.name ?? "?") \(x.grams.map { String(Int($0)) } ?? "-")g") }
        }
    }
}
