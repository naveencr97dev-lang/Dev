import Foundation

/// A line of ingredients or method. Headings split a recipe into parts, such as "For the sauce".
public struct Line: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var isHeading: Bool
    public init(_ text: String, heading: Bool = false) { id = UUID(); self.text = text; isHeading = heading }
}

public struct Nutrition: Codable, Hashable, Sendable {
    public var kcal, protein, carbs, fat, fibre: Double
    public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0, fibre: Double = 0) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat; self.fibre = fibre
    }
    public static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        Nutrition(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat, fibre: a.fibre + b.fibre)
    }
    public static func * (a: Nutrition, f: Double) -> Nutrition {
        Nutrition(kcal: a.kcal * f, protein: a.protein * f, carbs: a.carbs * f, fat: a.fat * f, fibre: a.fibre * f)
    }
}

/// Nutrition worked out from the ingredients, with what it's based on.
public struct Estimate: Sendable {
    public var perServing: Nutrition
    public var counted: [(line: String, grams: Double, kcal: Double)]
    /// Lines left out, because the food or its weight isn't known.
    public var missed: [String]
    public var isUseful: Bool { !counted.isEmpty && missed.count <= counted.count }
}

public struct Recipe: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title = ""
    public var link: String?
    public var servings: Double = 4
    /// What the source calls it: "24 cookies".
    public var yield: String?
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var totalMinutes: Int?
    public var ingredients: [Line] = []
    public var steps: [Line] = []
    public var notes = ""
    public var rating = 0
    public var tags: [String] = []
    public var cookbooks: [UUID] = []
    public var photo: String?
    public var published: Nutrition?
    public var added = Date()
    public var cooked: [Date] = []

    public init(title: String = "") { self.title = title }

    // Older or hand-edited files may lack fields, which must never lose a recipe.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? d }
        id = get(.id, UUID()); title = get(.title, "Untitled"); link = get(.link, nil as String?)
        servings = max(0.5, get(.servings, 4)); yield = get(.yield, nil as String?)
        prepMinutes = get(.prepMinutes, nil as Int?); cookMinutes = get(.cookMinutes, nil as Int?); totalMinutes = get(.totalMinutes, nil as Int?)
        ingredients = get(.ingredients, []); steps = get(.steps, []); notes = get(.notes, ""); rating = get(.rating, 0)
        tags = get(.tags, []); cookbooks = get(.cookbooks, []); photo = get(.photo, nil as String?); published = get(.published, nil as Nutrition?)
        added = get(.added, Date()); cooked = get(.cooked, [])
    }

    public var minutes: Int? { totalMinutes ?? [prepMinutes, cookMinutes].compactMap { $0 }.reduce(nil) { ($0 ?? 0) + $1 } }
    public var site: String? {
        link.flatMap { URL(string: $0)?.host }.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }
    public var parsed: [Ingredient] { ingredients.filter { !$0.isHeading }.map { Ingredient($0.text) } }

    public var estimate: Estimate {
        var total = Nutrition(), counted: [(line: String, grams: Double, kcal: Double)] = [], missed: [String] = []
        for i in parsed {
            // "Salt to taste" and water add nothing worth flagging.
            if i.amount == nil, let f = i.food, f.isStaple || f.aisle == .spices || f.kcal < 50 { continue }
            if i.grams == nil, i.amount?.unit?.size == nil, i.food?.aisle == .spices { continue }
            guard let f = i.food, let g = i.grams else { missed.append(i.raw); continue }
            let n = Nutrition(kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat, fibre: f.fibre) * (g / 100)
            total = total + n
            counted.append((i.raw, g, n.kcal))
        }
        return Estimate(perServing: total * (1 / max(servings, 0.5)), counted: counted, missed: missed)
    }

    /// The recipe as plain text, for sharing.
    public func plainText(scale: Double = 1, system: UnitSystem = .original) -> String {
        var out = [title]
        var facts = ["Serves " + Amount(servings * scale).text]
        if let m = minutes { facts.append(Clock.text(minutes: m)) }
        out += [facts.joined(separator: " · "), "", "Ingredients"]
        out += ingredients.map { $0.isHeading ? "\n" + $0.text : "• " + Ingredient($0.text).text(scale: scale, system: system) }
        out += ["", "Method"]
        var n = 0
        for s in steps {
            if s.isHeading { out.append("\n" + s.text); continue }
            n += 1
            out.append("\(n). " + Measures.temperatures(s.text, system: system))
        }
        if !notes.isEmpty { out += ["", "Notes", notes] }
        if let link { out += ["", link] }
        return out.joined(separator: "\n")
    }
}

public enum Clock {
    public static func text(minutes m: Int) -> String {
        m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min"
    }
    public static func countdown(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// "PT1H30M", "P0DT0H45M"
    static func iso(_ s: String) -> Int? {
        guard let t = s.uppercased().range(of: "P") else { return nil }
        var n = "", total = 0.0, inTime = false
        for c in s.uppercased()[t.upperBound...] {
            switch c {
            case "0"..."9", ".": n.append(c)
            case "T": inTime = true; n = ""
            case "D": total += (Double(n) ?? 0) * 1440; n = ""
            case "H": total += (Double(n) ?? 0) * 60; n = ""
            case "M": total += inTime ? (Double(n) ?? 0) : 0; n = ""
            case "S": total += (Double(n) ?? 0) / 60; n = ""
            default: n = ""
            }
        }
        return total >= 0.5 && total < 20160 ? Int(total.rounded()) : nil
    }
}

public struct Cookbook: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public init(_ name: String) { self.name = name }
}

// MARK: Plan

public enum Meal: String, Codable, CaseIterable, Sendable { case breakfast = "Breakfast", lunch = "Lunch", dinner = "Dinner", snack = "Snack" }

public struct PlanItem: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    /// "2027-01-31", so a plan doesn't shift when the phone changes time zone.
    public var day: String
    public var meal: Meal
    public var recipe: UUID?
    /// For things without a recipe: "Leftovers", "Eat out".
    public var note: String
    public var servings: Double
    public init(day: String, meal: Meal, recipe: UUID? = nil, note: String = "", servings: Double = 4) {
        self.day = day; self.meal = meal; self.recipe = recipe; self.note = note; self.servings = servings
    }
}

public enum Day {
    public static func key(_ d: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public static func date(_ key: String, _ cal: Calendar = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
    }
    /// The seven days of the week a date is in.
    public static func week(of d: Date, _ cal: Calendar = .current) -> [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: d)!.start
        return (0..<7).map { cal.date(byAdding: DateComponents(day: $0, hour: 12), to: start)! }
    }
}

// MARK: Groceries

/// One thing to buy, for one recipe or added by hand. Equal things are joined when the list is shown.
public struct GroceryLine: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var scale: Double
    public var recipe: UUID?
    public var recipeTitle: String?
    public var done = false
    public var aisle: Aisle?
    public init(_ text: String, scale: Double = 1, recipe: UUID? = nil, title: String? = nil) {
        self.text = text; self.scale = scale; self.recipe = recipe; recipeTitle = title
    }
}

public struct GroceryItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var amount: String
    public var aisle: Aisle
    public var isStaple: Bool
    public var done: Bool
    public var lines: [UUID]
    public var recipes: [String]
    public var text: String { amount.isEmpty ? name : name + ", " + amount }
}

public enum Groceries {
    private static let drop: Set<String> = ["fresh", "freshly", "large", "small", "medium", "chopped", "diced", "minced", "sliced", "grated", "finely", "roughly", "thinly", "coarsely",
                                            "ripe", "peeled", "crushed", "cubed", "shredded", "softened", "melted", "cold", "warm", "room", "temperature", "organic", "good", "quality",
                                            "boneless", "skinless", "extra", "cooked", "toasted", "optional", "of", "the", "heaped", "packed", "lightly", "firmly", "each", "about", "plus",
                                            "ground", "dried", "unsalted", "salted", "halved", "quartered", "trimmed", "beaten", "big", "firm", "whole"]

    /// "basil leaf" as it may be written in a recipe: "basil leaves".
    private static func plurals(_ name: String) -> [String] {
        var all: [String] = [name + "es", name + "s"]
        if name.hasSuffix("leaf") { all.insert(String(name.dropLast()) + "ves", at: 0) }
        if name.hasSuffix("y") { all.append(String(name.dropLast()) + "ies") }
        return all
    }

    /// Words that decide whether two lines are the same thing to buy. "Ground beef" keeps "ground"; "chopped onion" is an onion.
    static func key(_ i: Ingredient) -> (String, String) {
        let w = Food.words(i.name.components(separatedBy: " or ")[0])
        if let f = i.food {
            // Foods sold under their own name, such as "red onion", stay apart from plain "onion".
            var best = ""
            for n in f.names where (" " + w.joined(separator: " ") + " ").contains(" " + Food.words(n).joined(separator: " ") + " ") && n.count > best.count { best = n }
            let extra = w.filter { !drop.contains($0) && !Food.words(best).contains($0) }
            if extra.isEmpty, !best.isEmpty { 
                let shown = plurals(best).first { $0 != best && i.name.lowercased().contains($0) } ?? best
                return (Food.words(best).joined(separator: " "), shown)
            }
        }
        let kept = w.filter { !drop.contains($0) }
        let shown = i.name.components(separatedBy: " or ")[0].split(separator: " ").filter { !drop.subtracting(["ground", "dried", "whole", "extra", "firm"]).contains($0.lowercased()) }.joined(separator: " ")
        return ((kept.isEmpty ? w : kept).joined(separator: " "), shown.isEmpty ? i.name : shown)
    }

    public static func items(_ lines: [GroceryLine], system: UnitSystem = .original) -> [GroceryItem] {
        struct Pot { var name: String; var lines: [(GroceryLine, Ingredient)] }
        var pots: [String: Pot] = [:], order: [String] = []
        for l in lines {
            let i = Ingredient(l.text)
            if i.food?.name == "water", l.recipe != nil { continue }
            let (k, name) = key(i)
            // Bought and still-to-buy parts of one thing are shown apart.
            let id = k + (l.done ? "|done" : "")
            if pots[id] == nil { pots[id] = Pot(name: name, lines: []); order.append(id) }
            pots[id]!.lines.append((l, i))
        }
        return order.map { id in
            let p = pots[id]!, food = p.lines[0].1.food
            return GroceryItem(id: id, name: p.name.prefix(1).uppercased() + p.name.dropFirst(), amount: total(p.lines.map { ($0.1, $0.0.scale) }, system),
                               aisle: p.lines.compactMap { $0.0.aisle }.first ?? food?.aisle ?? .other,
                               isStaple: (food?.isStaple ?? false) && p.lines.allSatisfy { $0.0.recipe != nil }, done: id.hasSuffix("|done"),
                               lines: p.lines.map { $0.0.id }, recipes: p.lines.compactMap { $0.0.recipeTitle }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
        }
    }

    /// Adds amounts that can be added (cups to tablespoons, grams to pounds) and lists the rest: "250 g + 2 cans".
    static func total(_ lines: [(Ingredient, Double)], _ system: UnitSystem) -> String {
        var sums: [(String, Amount)] = [], packs: [String: String] = [:]
        func add(_ key: String, _ a: Amount) {
            let v = a.high ?? a.low
            guard let n = sums.firstIndex(where: { $0.0 == key }) else { sums.append((key, Amount(v, a.unit))); return }
            if let from = a.unit?.size, let to = sums[n].1.unit?.size { sums[n].1.low += v * from / to } else { sums[n].1.low += v }
        }
        for (i, f) in lines {
            guard var a = i.amount?.scaled(f) else { continue }
            if system != .original { a = a.converted(to: system, food: i.food) }
            let kind: String
            switch a.unit?.kind { case .volume?: kind = "v"; case .mass?: kind = "m"; default: kind = (a.unit?.rawValue ?? "") + (i.pack ?? "") }
            add(kind, a)
            if let p = i.pack { packs[kind] = p }
        }
        return sums.map { k, a in
            let t = a.unit?.size == nil ? Amount((a.low * 4).rounded(.up) / 4, a.unit) : a.tidy()
            guard let p = packs[k] else { return t.text }
            return t.text + " (" + p + ")"
        }.joined(separator: " + ")
    }
}
