import Foundation

/// One line of a recipe's ingredients, split into what can be scaled and what can't.
public struct Ingredient: Hashable, Sendable {
    public var raw: String
    public var amount: Amount?
    /// The same amount in the other system, as in "1 cup (240 ml)". Scales with the first.
    public var second: Amount?
    /// The size of one can or packet, as in "2 (400 g) cans". Doesn't scale.
    public var pack: String?
    /// "1 cup plus 2 tbsp": the 2 tbsp.
    public var extra: Amount?
    /// A unit word in another language, such as "lžíce", kept when the amount changes.
    public var unitWord: String?
    /// Words before the amount: "Juice of" in "Juice of 1 lime".
    public var before = ""
    /// A bracket before the name: "(packed) brown sugar".
    public var lead = ""
    public var name: String
    /// Everything after the name: "sifted", "to serve".
    public var note: String

    public var food: Food? { Food.find(name) }

    // MARK: Reading

    public init(_ line: String) {
        let text = Self.clean(line)
        raw = text
        var rest = Substring(text)
        for opening in ["juice and zest of ", "zest and juice of ", "juice of ", "zest of ", "juice from ", "zest from "] where text.lowercased().hasPrefix(opening) {
            var r = text.dropFirst(opening.count)
            if case let start = r, Self.amount(&r) != nil { before = String(text.prefix(opening.count)); rest = start }
        }
        var first = Self.amount(&rest)
        if let u = first?.unit {
            let w = String(text[..<rest.startIndex].split(separator: " ").last ?? "")
            if Unit.czech.contains(Food.plain(w)), Unit(word: w) == u { unitWord = w }
        }
        // "about", "a" and "an" in front.
        if first == nil {
            var r = rest
            for lead in ["about ", "approx. ", "approximately ", "roughly ", "scant ", "heaped ", "heaping ", "generous ", "a few ", "a ", "an "] where r.lowercased().hasPrefix(lead) {
                r = r.dropFirst(lead.count)
                if let a = Self.amount(&r) { first = a; rest = r; break }
                // "a pinch of salt"
                if lead == "a " || lead == "an " || lead == "generous ", let u = Self.unit(&r) { first = Amount(1, u); rest = r; break }
                r = rest
            }
            if first == nil, let u = Self.unit(&r), [.pinch, .dash, .handful, .knob].contains(u) { first = Amount(1, u); rest = r }
        }
        if first != nil {
            // "2 x 400g cans"
            var r = rest.drop { $0 == " " }
            if let x = r.first, "x×".contains(x), r.dropFirst().first.map({ $0 == " " || $0.isNumber }) ?? false {
                r = r.dropFirst().drop { $0 == " " }
                let before = r
                if let each = Self.amount(&r), each.unit?.size != nil {
                    pack = before[..<r.startIndex].trimmingCharacters(in: .whitespaces)
                    rest = r
                    if let u = Self.unit(&rest) { first?.unit = u }
                }
            }
            // "1 (14 oz) can", "1 cup (240 ml)", "1 14-oz can", "200 g / 7 oz"
            if first?.unit == nil, pack == nil {
                var q = rest.drop { $0 == " " || $0 == "(" }
                let start = q.startIndex
                if let each = Self.amount(&q), each.unit?.size != nil {
                    let word = text[start..<q.startIndex].trimmingCharacters(in: .whitespaces)
                    q = q.drop { $0 == ")" || $0 == " " }
                    if let u = Self.unit(&q) { first?.unit = u; pack = word; rest = q }
                    else if rest.drop(while: { $0 == " " }).first == "(" { pack = word; rest = q }
                }
            } else if let u = first?.unit {
                let opened = rest.drop { $0 == " " }
                if let c = opened.first, c == "(" || c == "/" || c == "|" {
                    var q = opened.dropFirst()
                    let start = q.startIndex
                    if let other = Self.amount(&q), other.unit?.size != nil {
                        let inside = text[start..<q.startIndex].trimmingCharacters(in: .whitespaces), after = q.drop { $0 == " " }
                        if c != "(" || after.first == ")" {
                            if u.size == nil { pack = inside } else { second = other }
                            rest = c == "(" ? after.dropFirst() : q
                        }
                    }
                }
            }
            // "1 cup (130 g) plus ¼ cup (35 g) flour"
            var p = rest.drop { $0 == " " }
            if let u = first?.unit, u.size != nil, let join = ["plus ", "+ "].first(where: { p.lowercased().hasPrefix($0) }) {
                p = p.dropFirst(join.count)
                if let more = Self.amount(&p), more.unit?.kind == u.kind {
                    extra = more
                    rest = p
                    var q = p.drop { $0 == " " }
                    if q.first == "(", case _ = q.removeFirst(), let other = Self.amount(&q), let size = other.unit?.size, q.first == ")" {
                        if let s = second, let was = s.unit?.size { second = Amount(s.low + other.low * size / was, s.unit) } else if second == nil { second = other }
                        rest = q.dropFirst()
                    } else { second = nil }
                }
            }
            var r2 = rest.drop { $0 == " " }
            if r2.lowercased().hasPrefix("of ") { r2 = r2.dropFirst(3) }
            rest = r2
        }
        amount = first
        var body = rest.trimmingCharacters(in: .whitespaces)
        if first != nil, body.first == "(", let end = body.firstIndex(of: ")"), case let after = body[body.index(after: end)...].trimmingCharacters(in: .whitespaces), !after.isEmpty {
            lead = String(body[...end]) + " "
            body = after
        }
        // The note starts at the first comma or bracket that isn't at the very start.
        if let cut = body.firstIndex(where: { ",(;".contains($0) }), cut > body.startIndex, first != nil || body[cut] != "(" || body.hasSuffix(")") {
            name = body[..<cut].trimmingCharacters(in: .whitespaces)
            note = String(body[cut...])
        } else if let dash = body.range(of: " - ") ?? body.range(of: " – "), dash.lowerBound > body.startIndex {
            name = String(body[..<dash.lowerBound])
            note = String(body[dash.lowerBound...])
        } else {
            name = body
            note = ""
        }
    }

    static func clean(_ s: String) -> String {
        // "1️⃣" is a drawn "1."
        var t = s.replacingOccurrences(of: "(\\d)\u{FE0F}?\u{20E3}", with: "$1. ", options: .regularExpression).collapsed
        while let c = t.unicodeScalars.first, "•*-–—·▢□☐✓✔▪◦●○‣>".unicodeScalars.contains(c) || (c.properties.isEmojiPresentation) || c.value == 0xFE0F || c.value == 0x200D {
            t.unicodeScalars.removeFirst()
            t = t.trimmed
        }
        // Recipe plugins put brackets in brackets: "salt ((Note 1))", "yoghurt (, full fat)".
        t = t.replacingOccurrences(of: "⁄", with: "/").replacingOccurrences(of: "\\(\\(([^()]*)\\)\\)", with: "($1)", options: .regularExpression)
            .replacingOccurrences(of: "\\s*\\(\\s*,\\s*([^()]*)\\)", with: ", $1", options: .regularExpression)
            // Photos lose the gap in "2 1/2". Nobody means twenty-one halves.
            .replacingOccurrences(of: "(?<![\\d/.,])([1-9])(1/[2348]|2/3|3/[48]|5/8|7/8)(?![\\d/])", with: "$1 $2", options: .regularExpression)
        return t.replacingOccurrences(of: "\\s+([,)])", with: "$1", options: .regularExpression).collapsed
    }

    private static let marks: [Character: Double] = ["½": 0.5, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 0.25, "¾": 0.75, "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8,
                                                     "⅙": 1.0 / 6, "⅚": 5.0 / 6, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875]
    private static let words: [String: Double] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "eight": 8, "ten": 10, "twelve": 12, "half": 0.5, "dozen": 12]

    /// Reads "1", "1.5", "1,5", "1/2", "1 1/2", "1½" or "two" from the front.
    static func number(_ s: inout Substring) -> Double? {
        var r = s.drop { $0 == " " }
        if let f = r.first, let v = marks[f] { s = r.dropFirst(); return v }
        let digits = r.prefix { $0.isASCII && $0.isNumber }
        if digits.isEmpty {
            let w = r.prefix { $0.isLetter }
            guard let v = words[w.lowercased()], r.dropFirst(w.count).first == " " else { return nil }
            r = r.dropFirst(w.count)
            if w.lowercased() == "half", r.lowercased().hasPrefix(" a ") { r = r.dropFirst(2) }
            if w.lowercased() == "half", r.lowercased().hasPrefix(" an ") { r = r.dropFirst(3) }
            s = r
            return v
        }
        guard var v = Double(digits) else { return nil }
        r = r.dropFirst(digits.count)
        if let c = r.first, c == "." || c == ",", case let d = r.dropFirst().prefix(while: { $0.isASCII && $0.isNumber }), !d.isEmpty {
            // "1,000 g" is a thousand; "1,5 dl" is one and a half.
            if c == ",", d.count == 3 { v = v * 1000 + Double(d)! } else { v += Double("0." + d)! }
            s = r.dropFirst(1 + d.count)
            return v
        }
        if r.first == "/", let d = Double(r.dropFirst().prefix { $0.isASCII && $0.isNumber }), d > 0 {
            s = r.dropFirst().drop { $0.isASCII && $0.isNumber }
            return v / d
        }
        // "1 1/2", "1½", "1 ½", "1 and 1/2"
        var q = r.drop { $0 == " " }
        if q.hasPrefix("and ") { q = q.dropFirst(4) } else if q.hasPrefix("& ") { q = q.dropFirst(2) }
        if let f = q.first, let m = marks[f] { s = q.dropFirst(); return v + m }
        let n = q.prefix { $0.isASCII && $0.isNumber }
        if r.first == " " || r.first == "-", !n.isEmpty, n.count < 3, q.dropFirst(n.count).first == "/" {
            let d = q.dropFirst(n.count + 1).prefix { $0.isASCII && $0.isNumber }
            if let a = Double(n), let b = Double(d), b > a { s = q.dropFirst(n.count + 1 + d.count); return v + a / b }
        }
        s = r
        return v
    }

    static func unit(_ s: inout Substring) -> Unit? {
        var r = s.drop { $0 == " " || $0 == "-" }
        // "fl oz", "fluid ounces"
        for lead in ["fl. oz.", "fl. oz", "fl oz", "fluid ounces", "fluid ounce"] where r.lowercased().hasPrefix(lead) {
            s = r.dropFirst(lead.count)
            return .flOz
        }
        for size in ["small ", "medium ", "large ", "heaped ", "heaping ", "level ", "scant ", "big ", "rounded "] where r.lowercased().hasPrefix(size) {
            // "1 large bunch" but not "2 large eggs".
            let after = r.dropFirst(size.count), w = after.prefix { $0.isLetter }
            if Unit(word: String(w)) != nil { r = after }
        }
        let w = r.prefix { $0.isLetter }
        let next = r.dropFirst(w.count).first
        guard !w.isEmpty, let u = Unit(word: String(w)), next == nil || !(next!.isLetter || next! == "'") else { return nil }
        r = r.dropFirst(w.count)
        if r.first == "." { r = r.dropFirst() }
        // "clove" alone is a spice; "cloves garlic" is a unit.
        if u == .clove, r.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        s = r
        return u
    }

    static func amount(_ s: inout Substring) -> Amount? {
        var r = s
        guard let low = number(&r) else { return nil }
        var high: Double?
        var q = r.drop { $0 == " " }
        for join in ["to ", "or ", "-", "–", "—"] where q.hasPrefix(join) {
            q = q.dropFirst(join.count)
            if let h = number(&q), h > low { high = h; r = q }
            break
        }
        // "2g–3g" and plain "2 g"
        let u = unit(&r)
        // "540g to 600g"
        if high == nil, u?.size != nil {
            var q = r.drop { $0 == " " }
            for join in ["to ", "-", "–"] where q.hasPrefix(join) {
                q = q.dropFirst(join.count)
                if let h = number(&q), h > low, unit(&q) == u { high = h; r = q }
                break
            }
        }
        s = r
        return Amount(low, u, high: high)
    }

    // MARK: Showing

    /// The line for a number of servings, in the cook's own units. Both amounts in "1 cup (240 ml)" scale.
    public func text(scale: Double = 1, system: UnitSystem = .original) -> String {
        let (a, rest) = parts(scale: scale, system: system)
        return a.isEmpty ? rest : a + " " + rest
    }

    /// The amount and the rest apart, so the amount can stand out.
    public func parts(scale f: Double = 1, system: UnitSystem = .original) -> (String, String) {
        guard let amount else { return ("", raw) }
        if abs(f - 1) < 0.0001, system == .original {
            // Nothing to change, so show exactly what the recipe says.
            let tail = lead + name + joined(note)
            guard let cut = raw.range(of: tail, options: .backwards), !tail.isEmpty else { return (amount.text, tail) }
            return (String(raw[..<cut.lowerBound]).trimmed, String(raw[cut.lowerBound...]))
        }
        var head: String
        if system == .original {
            head = amount.scaled(f).tidied(from: amount).text + (extra.map { " + " + $0.scaled(f).tidied(from: $0).text } ?? "")
            if let second { head += " (" + second.scaled(f).tidied(from: second).text + ")" }
        } else {
            // A line that already gives the wanted system keeps its own figure.
            let wanted = [amount, second].compactMap { $0 }.first { $0.unit.map { $0.size != nil && $0.isMetric == (system == .metric) } ?? false }
            var all = amount
            if let extra { all.low += extra.low * extra.unit!.size! / amount.unit!.size! }
            if let wanted, wanted != amount || extra == nil { head = wanted.scaled(f).tidied(from: wanted).text } else {
                let new = all.scaled(f).converted(to: system, food: food)
                head = new.unit == amount.unit ? amount.scaled(f).tidied(from: amount, spoonsOnly: system == .metric).text + (extra.map { " + " + $0.scaled(f).text } ?? "") : new.tidy().text
            }
        }
        if system == .original, let unitWord, let u = amount.unit, second == nil, extra == nil, amount.scaled(f).tidied(from: amount).unit == u {
            head = Amount(amount.low * f, nil, high: amount.high.map { $0 * f }).text + " " + unitWord
        }
        if let pack {
            if let u = amount.unit, u.size == nil { head = Amount(amount.low * f, nil, high: amount.high.map { $0 * f }).text + " (" + pack + ") " + u.name(for: amount.low * f) }
            else { head += " (" + pack + ")" }
        }
        return (before + head, Measures.scale(lead, by: f) + inflected(f) + joined(Measures.scale(note, by: f)))
    }

    /// "1 large onion" times three is "3 large onions".
    private func inflected(_ f: Double) -> String {
        guard let amount, amount.unit == nil, pack == nil, let food, let word = name.split(separator: " ").last.map(String.init), word.allSatisfy(\.isLetter) else { return name }
        let was = (amount.high ?? amount.low) > 1, now = (amount.high ?? amount.low) * f > 1.01, one = Food.singular(word.lowercased())
        guard was != now, food.names.contains(where: { Food.words($0).last == one }) else { return name }
        let front = String(name.dropLast(word.count))
        if was {
            // Keeps the cook's capitals: "Ripe Tomatoes" becomes "Ripe Tomato".
            return word.lowercased().hasSuffix("ies") && one.hasSuffix("y") ? front + word.dropLast(3) + "y" : front + word.prefix(one.count)
        }
        if one != word.lowercased() { return name }
        if one.hasSuffix("y"), let c = one.dropLast().last, !"aeiou".contains(c) { return front + word.dropLast() + "ies" }
        let es = one != "avocado" && ["o", "ch", "sh"].contains(where: one.hasSuffix)
        return front + word + (es ? "es" : "s")
    }

    private func joined(_ note: String) -> String { note.isEmpty || ",;".contains(note.first!) ? note : " " + note.trimmed }

    /// Grams, when they can be worked out. Counted things need a usual weight.
    public var grams: Double? {
        guard let amount else { return nil }
        let many = ((amount.high ?? amount.low) + amount.low) / 2
        if let u = [amount, second].compactMap({ $0 }).first(where: { $0.unit?.kind == .mass }) { return u.base }
        if let pack {
            var s = Substring(pack)
            if let each = Self.amount(&s), let b = each.base { return b * many * (each.unit?.kind == .volume ? (food?.density ?? 1) : 1) }
        }
        if let b = amount.base { return food.map { $0.density * (b + (extra?.base ?? 0)) } }
        guard let food else { return nil }
        switch amount.unit {
        case nil, .piece, .fillet, .head, .clove, .slice, .stalk, .stick, .bunch, .can, .jar, .packet, .sheet, .cube, .block:
            return food.weight(of: amount.unit).map { $0 * many }
        case .pinch, .dash: return 0.4 * many
        case .sprig: return 1 * many
        case .handful: return 30 * many
        case .knob: return 15 * many
        default: return nil
        }
    }
}

extension Amount {
    /// Only changes the unit when scaling made the old one awkward.
    func tidied(from old: Amount, spoonsOnly: Bool = false) -> Amount {
        guard let u = unit, !spoonsOnly || u == .tsp else { return self }
        let t = tidy()
        switch u {
        // "6–9 tbsp" is easier than "⅜–⅝ cup".
        case .tbsp where high != nil: return self
        case .tsp where low >= 3, .tbsp where low >= 4, .g where low >= 1000, .ml where low >= 1000, .oz where low >= 16: return t
        case .cup where low < 0.24, .tbsp where low < 0.9, .kg where low < 1, .l where low < 1, .lb where low < 0.24: return t
        default: return self
        }
    }

    /// Spoons stay spoons: cooks everywhere use them.
    func converted(to system: UnitSystem, food: Food?) -> Amount {
        guard let u = unit, let size = u.size, system != .original, u.isMetric != (system == .metric), u != .tsp, u != .tbsp || (system == .metric && size * low >= 59) else { return self }
        func make(_ v: Unit, _ factor: Double) -> Amount { Amount(low * factor, v, high: high.map { $0 * factor }) }
        if system == .metric {
            if u.kind == .mass { return make(.g, size) }
            // Dry things are weighed, liquids measured.
            if let food, !food.isLiquid, food.perCup > 0 { return make(.g, size * food.density) }
            return make(.ml, size)
        }
        if u.kind == .volume { return make(size * low < 59 ? .tbsp : .cup, size / (size * low < 59 ? Unit.tbsp.size! : Unit.cup.size!)) }
        if let food, food.measuresInCups { return make(.cup, size / (food.density * Unit.cup.size!)) }
        return make(.oz, size / Unit.oz.size!)
    }
}

/// Amounts inside running text.
public enum Measures {
    private static let pattern = try! NSRegularExpression(pattern: "(?<![\\w./])((?:\\d+\\s+)?\\d+/\\d+|\\d+(?:\\.\\d+)?\\s?[½⅓⅔¼¾⅛]?|[½⅓⅔¼¾⅛])\\s*-?(tsp|tbsp|teaspoons?|tablespoons?|cups?|ml|g|grams?|kg|oz|ounces?|lbs?|pounds?|sticks?)\\b", options: .caseInsensitive)

    /// "plus 2 tbsp for dusting" doubles with the rest of the line.
    public static func scale(_ text: String, by f: Double) -> String {
        guard abs(f - 1) > 0.0001 else { return text }
        var out = text
        for m in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let r = Range(m.range, in: text) else { continue }
            var s = text[r]
            if let a = Ingredient.amount(&s), a.unit != nil { out.replaceSubrange(Range(m.range, in: out)!, with: a.scaled(f).tidied(from: a).text) }
        }
        return out
    }

    private static let heat = try! NSRegularExpression(pattern: "(\\d{2,3})(?:\\s?(?:to|-|–)\\s?(\\d{2,3}))?\\s?(?:°|º|degrees?|deg)?\\s?(F|C|Fahrenheit|Celsius)\\b")

    /// Oven temperatures in the wanted system. Left alone when the text already gives both.
    public static func temperatures(_ text: String, system: UnitSystem) -> String {
        guard system != .original else { return text }
        let found = heat.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let kinds = Set(found.compactMap { Range($0.range(at: 3), in: text).map { text[$0].prefix(1) } })
        guard kinds.count == 1, kinds.first == (system == .metric ? "F" : "C") else { return text }
        var out = text
        for m in found.reversed() {
            func value(_ i: Int) -> Int? { Range(m.range(at: i), in: text).flatMap { Int(text[$0]) } }
            guard let a = value(1), a >= (system == .metric ? 90 : 30) else { continue }
            func turn(_ v: Int) -> String {
                let t = system == .metric ? Double(v - 32) / 1.8 : Double(v) * 1.8 + 32
                return String(Int((t / 5).rounded()) * 5)
            }
            let b = value(2).map { "–" + turn($0) } ?? ""
            out.replaceSubrange(Range(m.range, in: out)!, with: turn(a) + b + (system == .metric ? "°C" : "°F"))
        }
        return out
    }

    public struct Timer: Hashable, Sendable { public var seconds: Int; public var label: String }

    private static let time = try! NSRegularExpression(pattern: "(\\d+(?:\\.\\d+)?|½)(?:\\s?(?:to|-|–)\\s?(\\d+(?:\\.\\d+)?))?[\\s-]?(hours?|hrs?|hodin[auy]?|hod|minutes?|mins?|minut[auy]?|seconds?|secs?|sekund[auy]?)\\b(?:\\s(?:and\\s)?(\\d+)\\s?(?:minutes?|mins?))?", options: .caseInsensitive)

    /// Times in a step, each of which can be started as a timer. A range uses its shorter end.
    public static func timers(_ text: String) -> [Timer] {
        time.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            func part(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
            guard let n = part(1), let u = part(3)?.lowercased(), let whole = part(0) else { return nil }
            let v = n == "½" ? 0.5 : Double(n) ?? 0
            let each = u.hasPrefix("h") ? 3600.0 : u.hasPrefix("m") ? 60 : 1
            let s = Int(v * each) + (Int(part(4) ?? "") ?? 0) * 60
            return s > 0 && s <= 86400 ? Timer(seconds: s, label: whole) : nil
        }
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var nilIfEmpty: String? { isEmpty ? nil : self }
    public var collapsed: String { split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
}
