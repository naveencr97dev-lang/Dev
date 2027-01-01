import XCTest
@testable import LadleCore

final class AmountTests: XCTestCase {
    private func show(_ s: String, _ f: Double = 1, _ u: UnitSystem = .original) -> String { Ingredient(s).text(scale: f, system: u) }

    func testReading() {
        let cases: [(String, Double?, LadleCore.Unit?, String)] = [
            ("2 eggs", 2, nil, "eggs"), ("1 1/2 cups flour, sifted", 1.5, .cup, "flour"), ("1½ tsp. salt", 1.5, .tsp, "salt"), ("½ cup milk", 0.5, .cup, "milk"),
            ("200g spaghetti", 200, .g, "spaghetti"), ("1,5 dl cream", 1.5, .dl, "cream"), ("1,000 g beef", 1000, .g, "beef"), ("2 T olive oil", 2, .tbsp, "olive oil"),
            ("1 t sugar", 1, .tsp, "sugar"), ("a pinch of salt", 1, .pinch, "salt"), ("3 cloves garlic", 3, .clove, "garlic"), ("3 garlic cloves, crushed", 3, nil, "garlic cloves"),
            ("Salt and pepper to taste", nil, nil, "Salt and pepper to taste"), ("21/2 cups flour", 2.5, .cup, "flour"), ("3/4 cup flour", 0.75, .cup, "flour"), ("half an onion", 0.5, nil, "onion"), ("• 2 fl oz lime juice", 2, .flOz, "lime juice"),
            ("1 (14 oz) can chickpeas", 1, .can, "chickpeas"), ("2 x 400g tins chopped tomatoes", 2, .can, "chopped tomatoes"), ("one large onion", 1, nil, "large onion"), ("1 cup of rice", 1, .cup, "rice"),
        ]
        for (line, low, unit, name) in cases {
            let i = Ingredient(line)
            XCTAssertEqual(i.amount?.low, low, line)
            XCTAssertEqual(i.amount?.unit, unit, line)
            XCTAssertEqual(i.name, name, line)
        }
        XCTAssertEqual(Ingredient("2-3 tbsp soy sauce").amount, Amount(2, .tbsp, high: 3))
        XCTAssertEqual(Ingredient("540g to 600g flour").amount, Amount(540, .g, high: 600))
        XCTAssertEqual(Ingredient("2 x 400g tins chopped tomatoes").pack, "400g")
    }

    /// A ReciMe review: "When I adjust the serving size, the cups change, the metric units do not."
    func testEveryAmountInALineScales() {
        XCTAssertEqual(show("1 cup (240 ml) milk", 2), "2 cups (480 ml) milk")
        XCTAssertEqual(show("1/2 c. (1 stick) unsalted butter", 2), "1 cup (2 sticks) unsalted butter")
        XCTAssertEqual(show("1 cup (130 grams) plus 1/4 cup (35 grams) flour", 2), "2 cups + ½ cup (330 g) flour")
        XCTAssertEqual(show("225g/8oz plain flour", 2), "450 g (1 lb) plain flour")
        XCTAssertEqual(show("2 (400 g) cans chickpeas", 2), "4 (400 g) cans chickpeas")
        XCTAssertEqual(show("1 cup sugar, plus 2 tbsp for dusting", 2), "2 cups sugar, plus ¼ cup for dusting")
    }

    func testScaledAmountsCanBeMeasured() {
        XCTAssertEqual(show("3 tbsp tomato paste", 2), "¼ cup + 2 tbsp tomato paste")
        XCTAssertEqual(show("2 tsp vanilla", 2), "1 tbsp + 1 tsp vanilla")
        XCTAssertEqual(show("15 oz corn", 2), "1 lb 14 oz corn")
        XCTAssertEqual(show("1 cup milk", 1.0 / 3), "⅓ cup milk")
        XCTAssertEqual(show("1 tbsp honey", 0.5), "1½ tsp honey")
        XCTAssertEqual(show("750g beef mince", 2), "1.5 kg beef mince")
        XCTAssertEqual(show("2 eggs", 0.5), "1 egg")
        XCTAssertEqual(show("3/4 cup flour", 1), "3/4 cup flour", "unscaled lines stay as written")
    }

    func testWordsFollowTheAmount() {
        XCTAssertEqual(show("1 large onion, diced", 3), "3 large onions, diced")
        XCTAssertEqual(show("1 avocado", 2), "2 avocados")
        XCTAssertEqual(show("1 tomato", 2), "2 tomatoes")
        XCTAssertEqual(show("2 ripe tomatoes", 0.5), "1 ripe tomato")
        XCTAssertEqual(show("Juice of 1 lime", 3), "Juice of 3 limes")
        XCTAssertEqual(show("2-3 tbsp chili powder", 3), "6–9 tbsp chili powder")
    }

    func testConverting() {
        XCTAssertEqual(show("2 cups flour", 1, .metric), "250 g flour")
        XCTAssertEqual(show("1 cup milk", 1, .metric), "235 ml milk")
        XCTAssertEqual(show("1 cup (240 ml) milk", 1, .metric), "240 ml milk", "the recipe's own figure wins")
        XCTAssertEqual(show("1 lb ground beef", 1, .metric), "455 g ground beef")
        XCTAssertEqual(show("250 g flour", 1, .us), "2 cups flour")
        XCTAssertEqual(show("500 g chicken breast", 1, .us), "1 lb 2 oz chicken breast")
        XCTAssertEqual(show("1 tsp salt", 1, .metric), "1 tsp salt")
        XCTAssertEqual(show("8 tablespoons butter", 1, .metric), "115 g butter")
        XCTAssertEqual(Measures.temperatures("Bake at 350°F for 20 minutes.", system: .metric), "Bake at 175°C for 20 minutes.")
        XCTAssertEqual(Measures.temperatures("Heat to 200 C.", system: .us), "Heat to 390°F.")
        XCTAssertEqual(Measures.temperatures("Bake at 180°C (350°F).", system: .metric), "Bake at 180°C (350°F).")
    }

    func testTimers() {
        XCTAssertEqual(Measures.timers("Simmer for 20 minutes, then rest 1 hour 15 minutes.").map(\.seconds), [1200, 4500])
        XCTAssertEqual(Measures.timers("Cook 5-7 mins each side").map(\.seconds), [300])
        XCTAssertEqual(Measures.timers("Fry for 30 seconds").map(\.seconds), [30])
        XCTAssertTrue(Measures.timers("Add 2 minced shallots").isEmpty)
    }

    func testFoods() {
        for (s, f) in ["peanut butter": "peanut butter", "whole-milk mozzarella": "mozzarella", "lemon chicken thighs": "chicken thigh", "low-sodium chicken stock": "chicken stock", "ripe tomatoes": "tomato",
                       "red chilli powder": "paprika", "butter or oil": "butter", "tomatoes with green chilies": "tomato", "crème fraîche": "sour cream", "spring onions": "spring onion"] {
            XCTAssertEqual(Food.find(s)?.name, f, s)
        }
        XCTAssertNil(Food.find("star fruit compote"))
        XCTAssertGreaterThan(Food.all.count, 170)
        XCTAssertTrue(Food.all.allSatisfy { $0.protein + $0.carbs + $0.fat <= 101 && $0.kcal <= 900 }, "no food has more in it than it weighs")
        // Calories must follow from the rest, which catches typing errors. Alcohol, acids and fibre explain the gaps.
        for f in Food.all where f.kcal > 60 && !f.names.contains(where: { ["white wine", "beer", "vanilla extract", "cocoa powder"].contains($0) }) {
            let k = f.protein * 4 + f.carbs * 4 + f.fat * 9
            XCTAssertEqual(f.kcal / k, 1, accuracy: 0.35, f.name)
        }
    }

    /// A ReciMe review: "86g of protein for one serving of a meatless pasta dish."
    func testNutritionIsSane() {
        var r = Recipe(title: "Tomato pasta")
        r.servings = 2
        r.ingredients = ["200 g spaghetti", "1 (400 g) can chopped tomatoes", "2 tbsp olive oil", "2 cloves garlic", "Salt", "1 cup dragon scales"].map { Line($0) }
        let e = r.estimate
        XCTAssertEqual(e.perServing.kcal, 560, accuracy: 60)
        XCTAssertEqual(e.perServing.protein, 16, accuracy: 3)
        XCTAssertEqual(e.perServing.fibre, 6, accuracy: 2)
        XCTAssertEqual(e.missed, ["1 cup dragon scales"], "what isn't known is said, not guessed")
    }
}

final class ImportTests: XCTestCase {
    func testPageData() throws {
        let html = #"""
        <html><head><meta property="og:image" content="https://x.test/og.jpg"><script type='application/ld+json'>{"@context":"https://schema.org","@graph":[{"@type":"WebPage"},{"@type":["Recipe","NewsArticle"],
        "name":"Tom&#8217;s Soup Recipe","recipeYield":["6","6 bowls"],"prepTime":"PT10M","cookTime":"PT1H5M","image":[{"@type":"ImageObject","url":"https://x.test/a.jpg"}],
        "recipeIngredient":["2 cups stock ((warm))","1 onion &amp; 1 leek",""],"recipeInstructions":[{"@type":"HowToSection","name":"Soup","itemListElement":[{"@type":"HowToStep","text":"<p>1. Chop.</p>"},{"@type":"HowToStep","text":"Boil
        it."}]},{"@type":"HowToStep","text":"Serve."}],"nutrition":{"calories":"120 kcal","proteinContent":"4 g","carbohydrateContent":"10,5 g","fatContent":"3g","fiberContent":"2 g"},"recipeCuisine":"French",}]}</script></head></html>
        """#
        let f = try XCTUnwrap(Importer.page(html, url: "https://www.x.test/soup")), r = f.recipe
        XCTAssertEqual(r.title, "Tom’s Soup")
        XCTAssertEqual(r.servings, 6)
        XCTAssertEqual(r.yield, "6 bowls")
        XCTAssertEqual(r.minutes, 75)
        XCTAssertEqual(r.ingredients.map(\.text), ["2 cups stock (warm)", "1 onion & 1 leek"])
        XCTAssertEqual(r.steps.map(\.text), ["Soup", "Chop.", "Boil it.", "Serve."])
        XCTAssertEqual(r.steps.map(\.isHeading), [true, false, false, false])
        XCTAssertEqual(f.image, "https://x.test/a.jpg")
        XCTAssertEqual(r.published, Nutrition(kcal: 120, protein: 4, carbs: 10.5, fat: 3, fibre: 2))
        XCTAssertEqual(r.site, "x.test")
        XCTAssertFalse(f.servingsGuessed)
        XCTAssertNil(Importer.page("<html><title>News</title></html>", url: nil))
    }

    func testCaption() throws {
        let post = """
        CREAMY GARLIC CHICKEN 🔥🍗 Save this for later!

        Serves 4 | Prep: 10 mins | Cook: 25 mins

        Ingredients:
        ▪️ 4 chicken thighs
        ▪️ 1 tbsp olive oil
        ▪️ 5 cloves garlic, minced
        For the sauce:
        ▪️ 250ml double cream
        ▪️ Salt & pepper

        Method
        1️⃣ Season the chicken and sear for 5 minutes each side.
        2. Add garlic and cream, then simmer for 15 minutes.
        #chicken #easydinner @somebody
        """
        let f = try XCTUnwrap(Importer.text(post)), r = f.recipe
        XCTAssertEqual(r.title, "CREAMY GARLIC CHICKEN Save this for later")
        XCTAssertEqual(r.servings, 4)
        XCTAssertEqual(r.prepMinutes, 10)
        XCTAssertEqual(r.cookMinutes, 25)
        XCTAssertEqual(r.ingredients.map(\.text), ["4 chicken thighs", "1 tbsp olive oil", "5 cloves garlic, minced", "For the sauce", "250ml double cream", "Salt & pepper"])
        XCTAssertEqual(r.steps.map(\.text), ["Season the chicken and sear for 5 minutes each side.", "Add garlic and cream, then simmer for 15 minutes."])
    }

    func testTextWithoutHeadings() throws {
        let f = try XCTUnwrap(Importer.text("Date Nut Bread\n1 cup chopped pecans\n1 cup chopped dates\n2 1/2 cups flour\n1 egg\nsalt\nPour boiling water over the dates and let cool.\nAdd everything else and bake about 45 min."))
        XCTAssertEqual(f.recipe.title, "Date Nut Bread")
        XCTAssertEqual(f.recipe.ingredients.count, 5)
        XCTAssertEqual(f.recipe.steps.count, 2)
        XCTAssertTrue(f.servingsGuessed)
        XCTAssertNil(Importer.text("Had a lovely day at the beach with 3 friends!"))
    }

    func testOneLineCaption() throws {
        let f = try XCTUnwrap(Importer.text("Easy pancakes! Ingredients: 1 cup flour, 2 eggs, 1 cup milk, pinch of salt Method: 1. Whisk everything together. 2. Fry for 2 minutes each side. #pancakes"))
        XCTAssertEqual(f.recipe.ingredients.map(\.text), ["1 cup flour", "2 eggs", "1 cup milk", "pinch of salt"])
        XCTAssertEqual(f.recipe.steps.count, 2)
    }

    /// Every line of the source ends up somewhere the cook can see it.
    func testNoLineIsLost() throws {
        let r = try XCTUnwrap(Importer.text("Gran's Shortbread\n8 oz plain flour\n4oz caster sugar\n8oz butter\npinch salt\nRub butter into flour, sugar & salt. Press into tin.\nBake 300F 45-50 mins till pale gold.\nCut while warm.")).recipe
        XCTAssertEqual(r.ingredients.count, 4)
        XCTAssertEqual(r.steps.map(\.text), ["Rub butter into flour, sugar & salt. Press into tin.", "Bake 300F 45-50 mins till pale gold.", "Cut while warm."])
        let n = try XCTUnwrap(Importer.text("Chili\n2 lbs. ground beef\n1 large onion, diced\n1. Brown beef with onion over medium heat, about 8 minutes.\n2. Simmer, covered, 1 hour.")).recipe
        XCTAssertEqual([n.ingredients.count, n.steps.count], [2, 2])
    }

    func testOneBreath() throws {
        let r = try XCTUnwrap(Importer.text("Viral feta pasta 🍝 1 block feta, 2 pints cherry tomatoes, 1/2 cup olive oil, 8 oz pasta, 3 garlic cloves, basil. Bake feta & tomatoes at 400F for 30 min then mix with pasta!! #fetapasta #fyp")).recipe
        XCTAssertEqual(r.title, "Viral feta pasta")
        XCTAssertEqual(r.ingredients.map(\.text), ["1 block feta", "2 pints cherry tomatoes", "1/2 cup olive oil", "8 oz pasta", "3 garlic cloves", "basil"])
        XCTAssertEqual(r.steps.count, 1)
    }

    func testCaptionNutrition() throws {
        let r = try XCTUnwrap(Importer.text("Bowl\nIngredients:\n500g chicken breast\n200g rice\nMethod:\nCook rice.\n520 cals | 45P 52C 12F per serving")).recipe
        XCTAssertEqual(r.published, Nutrition(kcal: 520, protein: 45, carbs: 52, fat: 12))
        XCTAssertEqual(r.steps.count, 1)
    }

    func testCzech() throws {
        let f = try XCTUnwrap(Importer.text("Bramborák\nPro 4 osoby\nSuroviny:\n1 kg brambor\n2 vejce\n10 dkg hladké mouky\n3 stroužky česneku\n1 lžíce majoránky\nsůl, pepř\nPostup:\nBrambory oloupeme a nastrouháme.\nPřidáme vejce, mouku, česnek a koření.\nSmažíme na oleji 4 minuty z každé strany.")), r = f.recipe
        XCTAssertEqual(r.ingredients.count, 6)
        XCTAssertEqual(r.steps.count, 3)
        XCTAssertFalse(f.servingsGuessed)
        XCTAssertEqual(r.estimate.missed, [])
        XCTAssertEqual(r.estimate.perServing.kcal, 320, accuracy: 60)
        XCTAssertEqual(Ingredient("3 stroužky česneku").amount, Amount(3, .clove))
        XCTAssertEqual(Ingredient("3 stroužky česneku").text(scale: 2), "6 stroužky česneku", "no English words in a Czech line")
        XCTAssertEqual(Measures.timers("Smažíme 4 minuty, pečeme 1 hodinu").map(\.seconds), [240, 3600])
        XCTAssertEqual(Groceries.items([GroceryLine("10 dkg hladké mouky"), GroceryLine("200 g hladké mouky")]).map(\.amount), ["300 g"])
    }

    func testSocialPages() throws {
        let yt = #"<title>Best Dal - YouTube</title><script>var x = {"shortDescription":"Ingredients:\n1 cup lentils\n2 tsp \"hot\" cumin\n\nMethod:\nBoil for 20 minutes."}</script>"#
        XCTAssertEqual(Importer.caption(yt)?.text, "Best Dal\nIngredients:\n1 cup lentils\n2 tsp \"hot\" cumin\n\nMethod:\nBoil for 20 minutes.")
        let ig = #"<meta property="og:description" content="1,024 likes, 12 comments - cook on May 1, 2026: &quot;Lemon pasta. 200g pasta, 1 lemon&quot;. " />"#
        XCTAssertEqual(Importer.caption(ig)?.text, "Lemon pasta. 200g pasta, 1 lemon")
        let embed = #"<img class="EmbeddedMediaImage" alt="x" src="https://cdn.test/a.jpg?a=1&amp;b=2"><div class="Caption"><a class="CaptionUsername" href="x">cook</a><br /><br />Lemon pasta<br />Ingredients:<br />200g pasta<br />1 lemon<br />Method:<br />Boil &amp; mix. <a href="/t/">&#064;friend</a><div class="CaptionComments"><a>View all 9 comments</a></div></div>"#
        XCTAssertEqual(Importer.caption(embed)?.text, "Lemon pasta\nIngredients:\n200g pasta\n1 lemon\nMethod:\nBoil & mix. @friend")
        XCTAssertEqual(Importer.caption(embed)?.image, "https://cdn.test/a.jpg?a=1&b=2")
        XCTAssertEqual(Importer.instagramEmbed("https://www.instagram.com/reel/CuE2WNQs6vH/?igsh=abc"), "https://www.instagram.com/p/CuE2WNQs6vH/embed/captioned/")
        XCTAssertEqual(Importer.instagramEmbed("https://www.instagram.com/cook/reel/CuE2WNQs6vH/"), "https://www.instagram.com/p/CuE2WNQs6vH/embed/captioned/")
        XCTAssertNil(Importer.instagramEmbed("https://notinstagram.com/p/CuE2WNQs6vH/"))
        XCTAssertEqual(Importer.links("Recipe: https://cook.test/pie. Me: https://www.instagram.com/cook https://amzn.to/x"), ["https://cook.test/pie"])
    }
}

final class KitchenTests: XCTestCase {
    private func recipe(_ t: String, _ i: [String]) -> Recipe { var r = Recipe(title: t); r.ingredients = i.map { Line($0) }; r.steps = [Line("Cook.")]; return r }

    func testGroceriesJoin() {
        let a = UUID(), b = UUID()
        var l = ["1 onion, chopped", "2 tbsp olive oil", "500 g ground beef", "1 (400 g) can chopped tomatoes", "2 cups water"].map { GroceryLine($0, recipe: a, title: "A") }
        l += ["2 large onions", "¼ cup olive oil", "1 lb ground beef", "1 red onion", "2 (400 g) cans chopped tomatoes"].map { GroceryLine($0, scale: 2, recipe: b, title: "B") }
        l.append(GroceryLine("Toilet paper"))
        let g = Dictionary(uniqueKeysWithValues: Groceries.items(l).map { ($0.name, $0) })
        XCTAssertEqual(g["Onion"]?.amount, "5")
        XCTAssertEqual(g["Red onion"]?.amount, "2")
        XCTAssertEqual(g["Olive oil"]?.amount, "½ cup + 2 tbsp")
        XCTAssertEqual(g["Ground beef"]?.amount, "1.4 kg")
        XCTAssertEqual(g["Chopped tomatoes"]?.amount, "5 cans (400 g)")
        XCTAssertEqual(g["Toilet paper"]?.aisle, .other)
        XCTAssertNil(g["Water"])
        XCTAssertEqual(Groceries.items([GroceryLine("1 handful basil leaves"), GroceryLine("2 cups strawberries"), GroceryLine("120 ml milk")]).map(\.name), ["Basil leaves", "Strawberries", "Milk"])
        XCTAssertEqual(g["Onion"]?.recipes, ["A", "B"])
        XCTAssertTrue(g["Olive oil"]!.isStaple)
        // Buying one recipe's onion doesn't tick off the other's.
        l[0].done = true
        XCTAssertEqual(Groceries.items(l).filter { $0.name.hasPrefix("Onion") }.map { [$0.amount, String($0.done)] }, [["1", "true"], ["4", "false"]])
    }

    /// A ReciMe review: "I selected minced beef, and it proceeds to give me a bunch of recipes for chicken meals."
    func testIngredientSearch() {
        let beef = recipe("Chilli", ["500 g ground beef", "1 onion"]), chicken = recipe("Chicken with beef stock", ["4 chicken thighs", "1 cup beef stock", "2 scallions"])
        XCTAssertTrue(Kitchen.uses(beef, "minced beef"))
        XCTAssertTrue(Kitchen.uses(beef, "beef"))
        XCTAssertFalse(Kitchen.uses(chicken, "minced beef"))
        XCTAssertFalse(Kitchen.uses(chicken, "beef"), "stock isn't beef")
        XCTAssertTrue(Kitchen.uses(chicken, "spring onion"))
        XCTAssertTrue(Kitchen.uses(chicken, "chicken"))
        XCTAssertEqual(Kitchen.search([chicken, beef], "chilli").map(\.title), ["Chilli"])
        XCTAssertEqual(Kitchen.search([beef, chicken], "thighs").map(\.title), ["Chicken with beef stock"])
        var k = Kitchen()
        k.recipes = [chicken, beef]
        k.pantry = ["Onions", "minced beef"]
        XCTAssertEqual(k.cookable().map(\.recipe.title), ["Chilli"])
        XCTAssertEqual(k.cookable()[0].missing, [])
    }

    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    /// ReciMe reviews: "I updated it and lost everything", "Bought a new phone, all recipes were gone".
    func testNothingIsLost() throws {
        let f = folder(), s = try Store(folder: f)
        var k = Kitchen()
        k.recipes = [recipe("One", ["1 egg"])]
        try s.save(k, today: "2027-01-01")
        k.recipes.append(recipe("Two", ["2 eggs"]))
        try s.save(k, today: "2027-01-02")
        XCTAssertEqual(s.load().0.recipes.count, 2)
        try Data("{ broken".utf8).write(to: f.appendingPathComponent("recipes.json"))
        let back = s.load()
        XCTAssertTrue(back.recovered)
        XCTAssertEqual(back.0.recipes.map(\.title), ["One"], "the save before")
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: f.path).contains { $0.hasPrefix("recipes-damaged") })
        try Data("x".utf8).write(to: f.appendingPathComponent("recipes-previous.json"))
        XCTAssertEqual(s.load().0.recipes.count, 2, "the newest daily copy")
        // Only a week of copies stays.
        for d in 10...20 { try s.save(k, today: "2027-01-\(d)") }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.appendingPathComponent("Daily copies").path).count, 7)
    }

    func testBackupMovesEverything() throws {
        let a = try Store(folder: folder()), b = try Store(folder: folder())
        var k = Kitchen(), r = recipe("Pie <best>", ["1 apple"])
        r.photo = "p.jpg"
        k.recipes = [r]
        k.cookbooks = [Cookbook("Sweet")]
        k.plan = [PlanItem(day: "2027-01-01", meal: .dinner, recipe: r.id)]
        try Data("photo".utf8).write(to: a.photos.appendingPathComponent("p.jpg"))
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try a.export(k, to: zip)
        var new = Kitchen()
        XCTAssertEqual(new.merge(try b.restore(from: zip)), 1)
        XCTAssertEqual(new.merge(try b.restore(from: zip)), 0, "twice adds nothing")
        XCTAssertEqual(new.plan.count, 1)
        XCTAssertEqual(new.cookbooks.count, 1)
        XCTAssertEqual(try Data(contentsOf: b.photos.appendingPathComponent("p.jpg")), Data("photo".utf8))
        XCTAssertTrue(String(decoding: try ZipArchive(url: zip).data("Cookbook.html"), as: UTF8.self).contains("Pie &lt;best>"))
    }

    func testOldFilesStillOpen() throws {
        let k = try Store.decode(Data(#"{"recipes":[{"title":"Old","rating":"x"}]}"#.utf8))
        XCTAssertEqual(k.recipes.map(\.title), ["Old"])
        XCTAssertEqual(k.recipes[0].servings, 4)
    }

    func testDays() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Prague")!
        c.firstWeekday = 2
        let w = Day.week(of: Day.date("2027-03-28", c)!, c).map { Day.key($0, c) }
        XCTAssertEqual(w.first, "2027-03-22")
        XCTAssertEqual(w.last, "2027-03-28", "the week the clocks change")
    }
}
