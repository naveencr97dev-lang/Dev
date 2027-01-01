import Foundation

/// Everything Ladle keeps.
public struct Kitchen: Codable, Sendable {
    public var version = 1
    public var recipes: [Recipe] = []
    public var cookbooks: [Cookbook] = []
    public var plan: [PlanItem] = []
    public var groceries: [GroceryLine] = []
    /// What's at home, for "what can I cook".
    public var pantry: [String] = []
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        recipes = try c.decode([Recipe].self, forKey: .recipes)
        cookbooks = ((try? c.decodeIfPresent([Cookbook].self, forKey: .cookbooks)) ?? nil) ?? []
        plan = ((try? c.decodeIfPresent([PlanItem].self, forKey: .plan)) ?? nil) ?? []
        groceries = ((try? c.decodeIfPresent([GroceryLine].self, forKey: .groceries)) ?? nil) ?? []
        pantry = ((try? c.decodeIfPresent([String].self, forKey: .pantry)) ?? nil) ?? []
    }

    /// Adds what another kitchen has and this one lacks. Nothing here is changed or removed.
    public mutating func merge(_ o: Kitchen) -> Int {
        let have = Set(recipes.map(\.id)), new = o.recipes.filter { !have.contains($0.id) }
        recipes += new
        for b in o.cookbooks where !cookbooks.contains(where: { $0.id == b.id }) { cookbooks.append(b) }
        for p in o.plan where !plan.contains(where: { $0.id == p.id }) { plan.append(p) }
        for g in o.groceries where !groceries.contains(where: { $0.id == g.id }) { groceries.append(g) }
        for p in o.pantry where !pantry.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { pantry.append(p) }
        return new.count
    }

    // MARK: Searching

    /// Every word must appear in the title, tags or ingredients. Title matches come first.
    public static func search(_ recipes: [Recipe], _ query: String) -> [Recipe] {
        let want = Food.words(query)
        guard !want.isEmpty else { return recipes }
        func has(_ words: [String], _ w: String) -> Bool { words.contains { $0.hasPrefix(w) } }
        return recipes.compactMap { r -> (Int, Recipe)? in
            let title = Food.words(r.title)
            if want.allSatisfy({ has(title, $0) }) { return (0, r) }
            let rest = title + Food.words(r.tags.joined(separator: " ")) + Food.words(r.site ?? "") + r.parsed.flatMap { Food.words($0.name) }
            return want.allSatisfy { has(rest, $0) } ? (1, r) : nil
        }.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }

    /// Whether a recipe uses something, by the ingredient and never by the title. "Beef" finds "minced beef" but not "chicken" or "beef stock".
    public static func uses(_ r: Recipe, _ thing: String) -> Bool {
        let want = Food.words(thing), food = Food.find(thing)
        return r.parsed.contains { match($0, want, food) }
    }

    private static func match(_ i: Ingredient, _ want: [String], _ food: Food?) -> Bool {
        let w = Food.words(i.name)
        if !want.isEmpty, want.allSatisfy(w.contains) {
            // All the words are there, but the line may be about something else: stock, oil, sauce, powder.
            guard let mine = i.food, let food, mine != food else { return true }
            return mine.aisle == food.aisle
        }
        // "Scallion" finds "spring onion", and "prawns" finds "shrimp".
        guard let food, let mine = i.food, want.joined(separator: " ") != "onion" else { return false }
        return mine == food && (food.names.prefix(1).map { Food.words($0) }.contains(want) || food.names.contains { Food.words($0) == want } && narrow.contains(food.name))
    }
    /// Foods whose names all mean the same thing.
    private static let narrow: Set<String> = ["spring onion", "zucchini", "eggplant", "cilantro", "shrimp", "chickpea", "corn", "cornstarch", "ground beef", "powdered sugar", "baking soda", "heavy cream", "beet", "bok choy"]

    public struct Match: Identifiable, Sendable { public var recipe: Recipe; public var missing: [String]; public var id: UUID { recipe.id } }

    /// Recipes that use something at home, fewest missing ingredients first. Salt, oil, flour and other basics count as there.
    public func cookable() -> [Match] {
        let have = pantry.map { (Food.words($0), Food.find($0)) }
        guard !have.isEmpty else { return [] }
        return recipes.compactMap { r in
            var used = 0, missing: [String] = []
            for i in r.parsed {
                if have.contains(where: { Self.match(i, $0.0, $0.1) }) { used += 1; continue }
                if i.food?.isStaple == true || i.note.lowercased().contains("optional") { continue }
                missing.append(Groceries.key(i).1)
            }
            return used > 0 ? (used, Match(recipe: r, missing: missing)) : nil
        }.sorted { a, b in (a.1.missing.count, -a.0) < (b.1.missing.count, -b.0) }.map(\.1)
    }
}

/// Keeps the kitchen in one JSON file, with the save before it and a week of daily copies, so a bad write or update can't lose recipes.
public final class Store: @unchecked Sendable {
    public let folder: URL
    public var photos: URL { folder.appendingPathComponent("Photos", isDirectory: true) }
    private var copies: URL { folder.appendingPathComponent("Daily copies", isDirectory: true) }
    private var file: URL { folder.appendingPathComponent("recipes.json") }
    private var previous: URL { folder.appendingPathComponent("recipes-previous.json") }
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(folder: URL) throws {
        self.folder = folder
        for f in [folder, photos, copies] { try fm.createDirectory(at: f, withIntermediateDirectories: true) }
    }

    static func encode(_ k: Kitchen) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(k)
    }
    static func decode(_ d: Data) throws -> Kitchen {
        let x = JSONDecoder()
        x.dateDecodingStrategy = .iso8601
        return try x.decode(Kitchen.self, from: d)
    }

    /// Falls back to the save before, then to the newest daily copy. A damaged file is set aside, never deleted.
    public func load() -> (Kitchen, recovered: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let days = ((try? fm.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for (n, f) in ([file, previous] + days).enumerated() {
            guard let d = try? Data(contentsOf: f) else { continue }
            if let k = try? Self.decode(d) { return (k, n > 0) }
            if n == 0 {
                try? fm.moveItem(at: f, to: folder.appendingPathComponent("recipes-damaged-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
        return (Kitchen(), false)
    }

    public func save(_ k: Kitchen, today: String = Day.key(Date())) throws {
        lock.lock()
        defer { lock.unlock() }
        let d = try Self.encode(k)
        if let old = try? Data(contentsOf: file), !old.isEmpty { try old.write(to: previous, options: .atomic) }
        try d.write(to: file, options: .atomic)
        // A kitchen that suddenly went empty must not push out the good copies.
        guard !k.recipes.isEmpty else { return }
        let copy = copies.appendingPathComponent(today + ".json")
        if !fm.fileExists(atPath: copy.path) {
            try d.write(to: copy, options: .atomic)
            let all = try fm.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in all.dropFirst(7) { try? fm.removeItem(at: old) }
        }
    }

    /// One ZIP: everything Ladle can read back, and a cookbook page anyone can open and print.
    public func export(_ k: Kitchen, to url: URL) throws {
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try? fm.removeItem(at: url)
        let zip = try ZipWriter(url: url)
        let json = tmp.appendingPathComponent("recipes.json"), page = tmp.appendingPathComponent("Cookbook.html")
        try Self.encode(k).write(to: json)
        try zip.add(json, as: "recipes.json")
        try Data(Self.cookbookPage(k).utf8).write(to: page)
        try zip.add(page, as: "Cookbook.html")
        for p in Set(k.recipes.compactMap(\.photo)).sorted() {
            let f = photos.appendingPathComponent(p)
            if fm.fileExists(atPath: f.path) { try zip.add(f, as: "Photos/" + p) }
        }
        try zip.finish()
    }

    public struct NotABackup: Error { public init() {} }

    /// Reads a backup and its photos. Photos already here are kept.
    public func restore(from url: URL) throws -> Kitchen {
        let zip = try ZipArchive(url: url)
        guard zip.entry("recipes.json") != nil else { throw NotABackup() }
        let k = try Self.decode(try zip.data("recipes.json"))
        for p in Set(k.recipes.compactMap(\.photo)) where !p.contains("/") && !p.contains("..") {
            let f = photos.appendingPathComponent(p)
            if !fm.fileExists(atPath: f.path), let d = try? zip.data("Photos/" + p) { try d.write(to: f, options: .atomic) }
        }
        return k
    }

    static func cookbookPage(_ k: Kitchen) -> String {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;") }
        let body = k.recipes.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }.map { r in
            var h = "<article><h2>\(esc(r.title))</h2>"
            if let p = r.photo { h += "<img src=\"Photos/\(esc(p))\" alt=\"\">" }
            h += "<p>Serves \(Amount(r.servings).text)\(r.minutes.map { " · " + Clock.text(minutes: $0) } ?? "")</p><h3>Ingredients</h3><ul>"
            h += r.ingredients.map { $0.isHeading ? "</ul><h4>\(esc($0.text))</h4><ul>" : "<li>\(esc($0.text))</li>" }.joined() + "</ul><h3>Method</h3><ol>"
            h += r.steps.filter { !$0.isHeading }.map { "<li>\(esc($0.text))</li>" }.joined() + "</ol>"
            if !r.notes.isEmpty { h += "<h3>Notes</h3><p>\(esc(r.notes))</p>" }
            if let l = r.link { h += "<p>\(esc(l))</p>" }
            return h + "</article>"
        }.joined()
        return "<!doctype html><meta charset=\"utf-8\"><title>My cookbook</title><style>body{font:16px/1.5 Georgia,serif;max-width:40em;margin:2em auto;padding:0 1em}img{max-width:100%;max-height:20em}article{page-break-after:always}</style><h1>My cookbook</h1>" + body
    }
}
