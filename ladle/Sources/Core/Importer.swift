import Foundation

/// A recipe found in a web page or a piece of text, with its photo's address.
public struct Found: Sendable {
    public var recipe: Recipe
    public var image: String?
    /// Nothing to check: the page spelled the recipe out for machines.
    public var isExact: Bool
    /// The source doesn't say how many it feeds, so 4 is a guess.
    public var servingsGuessed = false
    public var isComplete: Bool { !recipe.ingredients.isEmpty && !recipe.steps.isEmpty }
}

public enum Importer {
    // MARK: Web pages

    public static func page(_ html: String, url: String?) -> Found? {
        var best: Found?
        func offer(_ f: Found?) {
            guard var f, !f.recipe.ingredients.isEmpty || !f.recipe.steps.isEmpty else { return }
            f.recipe.link = url
            if best == nil || (f.isComplete && !best!.isComplete) { best = f }
        }
        for block in scripts(html) {
            for r in recipes(in: block) { offer(read(r)) }
            if best?.isComplete == true { break }
        }
        if best?.isComplete != true { offer(microdata(html)) }
        if var b = best {
            if b.image == nil { b.image = meta(html, ["og:image", "twitter:image"]) }
            if b.recipe.title.isEmpty { b.recipe.title = pageTitle(html) }
            return b
        }
        return nil
    }

    /// The writing on a social media page: the caption under a post or video.
    public static func caption(_ html: String) -> (text: String, image: String?)? {
        // Instagram's embed page, which it offers to other sites, has the caption in full.
        if let a = html.range(of: "<div class=\"Caption\">"), let b = html.range(of: "<div class=\"CaptionComments\"", range: a.upperBound..<html.endIndex) ?? html.range(of: "</div>", range: a.upperBound..<html.endIndex) {
            var inside = String(html[a.upperBound..<b.lowerBound])
            if let name = inside.range(of: "</a>"), inside.contains("CaptionUsername") { inside = String(inside[name.upperBound...]) }
            let text = HTML.lines(inside).joined(separator: "\n")
            if !text.isEmpty { return (text, first("<img[^>]*class=\"EmbeddedMediaImage\"[^>]*?src=\"([^\"]+)\"", html).map(HTML.entities)) }
        }
        // YouTube keeps the full description in its page data.
        if let r = html.range(of: "\"shortDescription\":\""), let text = jsonString(html[r.upperBound...]), !text.trimmed.isEmpty {
            return (pageTitle(html) + "\n" + text, meta(html, ["og:image"]))
        }
        // TikTok: the same, under "desc".
        if let r = html.range(of: "\"itemStruct\""), let d = html.range(of: "\"desc\":\"", range: r.upperBound..<html.endIndex), let text = jsonString(html[d.upperBound...]), text.count > 20 {
            return (text, meta(html, ["og:image"]))
        }
        guard var t = meta(html, ["og:description", "description", "twitter:description"]), t.count > 20 else { return nil }
        // Instagram: 1,234 likes, 56 comments - name on May 1, 2026: "caption".
        if let q = t.range(of: ": \""), t[..<q.lowerBound].contains(" likes") || t[..<q.lowerBound].contains(" comments") {
            t = String(t[q.upperBound...]).trimmed
            while let c = t.last, "\". ".contains(c) { t.removeLast() }
        }
        return (t, meta(html, ["og:image"]))
    }

    /// The embed page of an Instagram post, reel or video.
    public static func instagramEmbed(_ url: String) -> String? {
        guard let host = URL(string: url)?.host?.lowercased(), host == "instagram.com" || host.hasSuffix(".instagram.com") else { return nil }
        return first("/(?:p|reel|reels|tv)/([A-Za-z0-9_-]{5,})", url).map { "https://www.instagram.com/p/\($0)/embed/captioned/" }
    }

    /// Links in a caption that may lead to the written recipe, without the ones to social media and shops.
    public static func links(_ text: String) -> [String] {
        all("(https?://[^\\s\"<>)]+)", text).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?")) }.filter { l in
            guard let h = URL(string: l)?.host?.lowercased() else { return false }
            return !["instagram.", "tiktok.", "facebook.", "fb.", "youtube.", "youtu.be", "twitter.", "x.com", "pinterest.", "amazon.", "amzn.", "patreon.", "spotify.", "threads.", "discord.", "snapchat."].contains { h.hasPrefix($0) || h.contains("." + $0) }
        }
    }

    public static func pageTitle(_ html: String) -> String {
        let t = meta(html, ["og:title"]) ?? first("<title[^>]*>(.*?)</title>", html).map(HTML.plain) ?? ""
        for end in [" - YouTube", " | TikTok"] where t.hasSuffix(end) { return String(t.dropLast(end.count)) }
        return t
    }

    private static func jsonString(_ s: Substring) -> String? {
        var out = "", escaped = false
        for c in s {
            if escaped { out += "\\" + String(c); escaped = false; continue }
            if c == "\\" { escaped = true; continue }
            if c == "\"" { return try? JSONDecoder().decode(String.self, from: Data(("\"" + out + "\"").utf8)) }
            out.append(c)
        }
        return nil
    }

    static func first(_ pattern: String, _ s: String) -> String? { all(pattern, s).first }

    static func all(_ pattern: String, _ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }
    }

    static func meta(_ html: String, _ names: [String]) -> String? {
        for n in names {
            let q = NSRegularExpression.escapedPattern(for: n)
            for p in ["<meta[^>]*?(?:property|name)\\s*=\\s*[\"']\(q)[\"'][^>]*?content\\s*=\\s*\"([^\"]*)\"", "<meta[^>]*?content\\s*=\\s*\"([^\"]*)\"[^>]*?(?:property|name)\\s*=\\s*[\"']\(q)[\"']",
                      "<meta[^>]*?(?:property|name)\\s*=\\s*[\"']\(q)[\"'][^>]*?content\\s*=\\s*'([^']*)'"] {
                if let v = first(p, html).map({ HTML.entities($0).trimmed }), !v.isEmpty { return v }
            }
        }
        return nil
    }

    static func scripts(_ html: String) -> [String] { all("<script[^>]*application/ld\\+json[^>]*>(.*?)</script>", html) }

    static func recipes(in json: String) -> [[String: Any]] {
        func parse(_ s: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(s.utf8), options: [.fragmentsAllowed]) }
        var t = json.trimmed
        for (a, b) in [("<!--", "-->"), ("//<![CDATA[", "//]]>"), ("<![CDATA[", "]]>")] where t.hasPrefix(a) {
            t = String(t.dropFirst(a.count))
            if t.hasSuffix(b) { t = String(t.dropLast(b.count)) }
        }
        // Many sites leave raw line breaks inside their text, or a comma too many.
        let root = parse(t) ?? parse(String(t.unicodeScalars.map { $0.value < 32 ? " " : Character($0) }))
            ?? parse(t.components(separatedBy: .controlCharacters).joined(separator: " ").replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression))
        var out: [[String: Any]] = []
        func walk(_ v: Any, _ depth: Int) {
            guard depth < 8 else { return }
            if let a = v as? [Any] { for x in a { walk(x, depth + 1) } }
            guard let d = v as? [String: Any] else { return }
            let type = (d["@type"] as? [Any])?.compactMap { $0 as? String } ?? [d["@type"] as? String ?? ""]
            if type.contains(where: { $0.hasSuffix("Recipe") }) { out.append(d); return }
            for x in d.values where x is [Any] || x is [String: Any] { walk(x, depth + 1) }
        }
        if let root { walk(root, 0) }
        return out
    }

    static func strings(_ v: Any?) -> [String] {
        switch v {
        case let s as String: return [s]
        case let n as NSNumber: return [n.stringValue]
        case let a as [Any]: return a.flatMap { (x: Any) -> [String] in strings(x) }
        case let d as [String: Any]: return strings(d["text"] ?? d["name"] ?? d["url"] ?? d["@id"])
        default: return []
        }
    }

    static func read(_ d: [String: Any]) -> Found {
        var r = Recipe(title: tidyTitle(strings(d["name"]).first.map(HTML.plain) ?? ""))
        r.ingredients = strings(d["recipeIngredient"] ?? d["ingredients"]).flatMap { HTML.lines($0) }.filter { !$0.isEmpty }.map(ingredient)
        r.steps = steps(d["recipeInstructions"])
        // The same recipe given twice in the page data.
        let half = r.steps.count / 2
        if half > 0, r.steps.count % 2 == 0, r.steps[..<half].map(\.text) == r.steps[half...].map(\.text) { r.steps.removeLast(half) }
        r.prepMinutes = strings(d["prepTime"]).first.flatMap(Clock.iso)
        r.cookMinutes = strings(d["cookTime"]).first.flatMap(Clock.iso)
        r.totalMinutes = strings(d["totalTime"]).first.flatMap(Clock.iso)
        // Of "4" and "4 servings", the one with words says what it counts.
        let yields = strings(d["recipeYield"] ?? d["yield"]).map(HTML.plain).filter { !$0.isEmpty }
        let feeds = setYield(&r, yields.first { $0.contains { $0.isLetter } } ?? yields.first)
        let words = (strings(d["recipeCategory"]) + strings(d["recipeCuisine"])).flatMap { $0.components(separatedBy: ",") }.map { HTML.plain($0) }
        r.tags = words.filter { !$0.isEmpty && $0.count < 24 }.reduce(into: []) { a, w in
            if a.count < 4, !a.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) { a.append(w.prefix(1).uppercased() + w.dropFirst()) }
        }
        if let n = (d["nutrition"] as? [String: Any]) ?? (d["nutrition"] as? [Any])?.first as? [String: Any] {
            func g(_ k: String) -> Double? { strings(n[k]).first.flatMap { first("(\\d+(?:[.,]\\d+)?)", $0) }.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }
            // Calories alone say little, so wait for the rest.
            if let k = g("calories"), k > 0, let p = g("proteinContent"), let c = g("carbohydrateContent"), let f = g("fatContent") {
                r.published = Nutrition(kcal: k, protein: p, carbs: c, fat: f, fibre: g("fiberContent") ?? 0)
            }
        }
        var image: String?
        for v in (d["image"] as? [Any]) ?? [d["image"] as Any] {
            image = (v as? String) ?? strings((v as? [String: Any])?["url"] ?? (v as? [String: Any])?["contentUrl"]).first
            if image?.hasPrefix("http") == true { break }
        }
        return Found(recipe: r, image: image?.hasPrefix("//") == true ? "https:" + image! : image, isExact: true, servingsGuessed: !feeds)
    }

    /// "One-Pot Pasta Recipe by Tasty" is called One-Pot Pasta.
    static func tidyTitle(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "\\s+recipe(\\s+by\\s.*)?$", with: "", options: [.regularExpression, .caseInsensitive])
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func setYield(_ r: inout Recipe, _ text: String?) -> Bool {
        guard let text, let n = first("(\\d+(?:\\.\\d+)?)", text).flatMap({ Double($0) }), n >= 1, n <= 200 else { return false }
        r.servings = n
        let word = text.lowercased()
        // "24 cookies" is worth showing; "4 servings" isn't.
        r.yield = ["serv", "people", "person", "portion"].contains(where: word.contains) || !word.contains(where: { $0.isLetter }) ? nil : text
        return true
    }

    static func ingredient(_ s: String) -> Line {
        let t = Ingredient.clean(s)
        return Line(t.hasSuffix(":") ? String(t.dropLast()) : t, heading: t.hasSuffix(":") && t.count < 50)
    }

    static func steps(_ value: Any?) -> [Line] {
        guard let v = value else { return [] }
        switch v {
        case let s as String:
            let parts = HTML.lines(s).map(unnumbered).filter { !$0.isEmpty }
            // One long paragraph is hard to follow at the stove.
            return (parts.count == 1 ? split(parts[0]) : parts).map { Line($0) }
        case let a as [Any]: return a.flatMap { (x: Any) -> [Line] in steps(x) }
        case let d as [String: Any]:
            if let inner = d["itemListElement"] {
                let name = strings(d["name"]).first.map(HTML.plain) ?? "", kids = steps(inner)
                let isSection = ((d["@type"] as? String) ?? "").hasSuffix("Section")
                return (isSection && !name.isEmpty && !kids.isEmpty && name.count < 60 ? [Line(name, heading: true)] : []) + kids
            }
            return strings(d["text"] ?? d["name"]).flatMap { HTML.lines($0) }.map(unnumbered).filter { !$0.isEmpty }.map { Line($0) }
        default: return []
        }
    }

    static func unnumbered(_ s: String) -> String {
        Ingredient.clean(s).replacingOccurrences(of: "^(?:step\\s*\\d+\\s*[.):-]?|\\d{1,2}\\s*[.):](?!\\d))\\s*", with: "", options: [.regularExpression, .caseInsensitive]).trimmed
    }

    /// Breaks a long paragraph after every second or so sentence.
    static func split(_ s: String) -> [String] {
        guard s.count > 260 else { return [s] }
        var out: [String] = [], now = ""
        for sentence in s.replacingOccurrences(of: "(?<=[a-z)][.!]) (?=[A-Z])", with: "\n", options: .regularExpression).split(separator: "\n") {
            if !now.isEmpty, now.count + sentence.count > 180 { out.append(now); now = "" }
            now += (now.isEmpty ? "" : " ") + sentence
        }
        return out + (now.isEmpty ? [] : [now])
    }

    private static func microdata(_ html: String) -> Found? {
        func items(_ name: String) -> [String] { all("<(?:li|span|p|div|ol|ul|td|h1|h2)[^>]*itemprop\\s*=\\s*[\"']?\(name)[\"']?[^>]*>(.*?)</(?:li|span|p|div|ol|ul|td|h1|h2)>", html) }
        var r = Recipe(title: "")
        let ing = items("recipeIngredient")
        r.ingredients = (ing.isEmpty ? items("ingredients") : ing).map(HTML.plain).filter { !$0.isEmpty }.map(ingredient)
        r.steps = items("recipeInstructions").flatMap { HTML.lines($0) }.map(unnumbered).filter { !$0.isEmpty }.map { Line($0) }
        guard r.ingredients.count > 1 else { return nil }
        return Found(recipe: r, image: nil, isExact: false, servingsGuessed: true)
    }

    // MARK: Text

    private enum Part { case intro, ingredients, steps, notes }

    private static func heading(_ line: String) -> (Part, rest: String)? {
        let t = line.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
        for (part, words) in [(Part.ingredients, ["ingredients", "ingredient", "you will need", "you'll need", "what you need", "what you'll need", "shopping list", "suroviny", "ingredience", "potřebujeme", "zutaten", "ingrédients", "ingredientes", "ingredienti"]),
                              (.steps, ["instructions", "instruction", "directions", "direction", "method", "preparation", "steps", "how to make it", "how to make", "how to", "procedure", "recipe steps", "postup", "postup přípravy", "příprava", "zubereitung", "préparation", "preparación", "elaboración", "preparazione", "procedimento"]),
                              (.notes, ["notes", "note", "tips", "tip", "recipe notes", "nutrition", "macros", "nutrition facts", "poznámka", "poznámky", "tip na závěr"])] {
            for w in words {
                if t == w { return (part, "") }
                // "Ingredients (serves 4)", "Ingredients: 2 eggs, flour"
                if t.hasPrefix(w), let c = t.dropFirst(w.count).first, ":(-–".contains(c) || (c == " " && t.hasPrefix(w + " (")) || (w == "ingredients" && t.hasPrefix("ingredients for") && line.count < 60),
                   let cut = line.range(of: w, options: .caseInsensitive) {
                    return (part, String(line[cut.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " :-–")))
                }
            }
        }
        return nil
    }

    static func looksLikeIngredient(_ s: String) -> Bool {
        guard s.count < 110 else { return false }
        // "1. Brown beef with onion" is a step; "1. 2 eggs" isn't.
        if let r = s.range(of: "^\\d{1,2}[.)]\\s+(?=\\p{L})", options: .regularExpression), s[r.upperBound...].split(separator: " ").count > 3 { return false }
        let i = Ingredient(s)
        guard let a = i.amount, !i.name.isEmpty else { return false }
        // "10 minutes later" and "350 degrees" aren't food.
        if let w = Food.words(i.name).first, ["minute", "min", "hour", "hr", "degree", "second", "day", "serving", "people", "step", "calory", "like", "comment", "follower"].contains(w) { return false }
        return a.unit != nil || i.food != nil
    }

    private static let verbs: Set<String> = ["add", "mix", "stir", "bake", "cook", "heat", "preheat", "combine", "whisk", "pour", "place", "put", "serve", "chop", "slice", "cut", "boil", "simmer", "fry", "roast", "drain", "season",
                                             "remove", "fold", "blend", "melt", "bring", "cover", "let", "leave", "transfer", "sprinkle", "toss", "spread", "roll", "knead", "grill", "marinate", "rinse", "wash", "beat", "in", "once", "when",
                                             "then", "meanwhile", "set", "make", "repeat", "garnish", "top", "prepare", "line", "grease", "turn", "reduce", "allow", "divide", "use", "start", "first", "finally", "next", "sear", "saute", "take", "crack", "using", "rub", "press", "brown", "soften", "warm", "toast", "steam", "peel", "grate", "mash", "drizzle", "assemble", "enjoy", "shape", "dip", "coat", "strain", "cool", "chill", "freeze", "rest", "soak", "stuff", "wrap", "flip", "arrange", "layer", "brush", "dissolve", "sift", "cream", "scoop", "drop", "after", "while", "if", "microwave", "deglaze", "broil", "poach", "crush"]

    static func looksLikeStep(_ s: String) -> Bool {
        let bare = unnumbered(s), first = Food.words(bare).first ?? ""
        return verbs.contains(first) && bare.contains(" ") || (bare != Ingredient.clean(s) && bare.count > 25) || (bare.count > 80 && !looksLikeIngredient(s))
    }

    /// Reads a caption, a note, an email or a photographed page.
    public static func text(_ raw: String) -> Found? {
        var lines = raw.replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n").map { Ingredient.clean($0) }
            .map { $0.replacingOccurrences(of: "(?:^|\\s)[#@][\\w.]+", with: "", options: .regularExpression).trimmed }.filter { !$0.isEmpty && $0.contains { $0.isLetter || $0.isNumber } }
        // A caption squeezed onto one line: break it where parts and numbered steps begin.
        if lines.count < 4, let joined = lines.nilIfNone?.joined(separator: "\n"), joined.count > 80 {
            lines = joined.replacingOccurrences(of: "\\s*(?<![\\w])((?:ingredients|instructions|directions|method)\\s*[-:])", with: "\n$1\n", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "\\s+(?=\\d{1,2}[.)]\\s+[A-Z])", with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "\\s+[•▪◦●✅✔]\\s*", with: "\n", options: .regularExpression).components(separatedBy: "\n").map(\.trimmed).filter { !$0.isEmpty }
        }
        var r = Recipe(), saidServings = false, part = Part.intro, intro: [String] = [], notes: [String] = [], sawHeading = false
        for line in lines {
            if let (p, rest) = heading(line) {
                part = p
                sawHeading = true
                facts(&r, rest, &saidServings)
                if rest.count > 2, !rest.hasSuffix(")") {
                    if p == .ingredients { r.ingredients += list(rest).map { Line($0) } } else if p == .steps { r.steps += split(unnumbered(rest)).map { Line($0) } } else { notes.append(rest) }
                }
                continue
            }
            if facts(&r, line, &saidServings) || nutrition(&r, line) { continue }
            switch part {
            case .ingredients:
                // Without a "Method" heading, the first long instruction starts the steps.
                if looksLikeStep(line), !looksLikeIngredient(line), line.count > 30 { part = .steps; r.steps.append(Line(unnumbered(line))); continue }
                let list = self.list(line)
                if list.count > 2 { r.ingredients += list.map { Line($0) } } else { r.ingredients.append(subheading(line) ? Line(bare(line), heading: true) : ingredient(line)) }
            case .steps:
                let t = unnumbered(line)
                if t.isEmpty { continue }
                // A photographed line that carries on from the one before.
                if let last = r.steps.last, !last.isHeading, t == line, let c = t.first, c.isLowercase, let e = last.text.last, !".!?:".contains(e) { r.steps[r.steps.count - 1].text += " " + t }
                else { r.steps.append(subheading(line) ? Line(bare(line), heading: true) : Line(t)) }
            case .notes: notes.append(line)
            case .intro:
                if looksLikeIngredient(line) { r.ingredients.append(Line(line)) }
                else if !r.ingredients.isEmpty, subheading(line) { r.ingredients.append(Line(bare(line), heading: true)) }
                else if r.ingredients.count > 1, looksLikeStep(line) || (line.split(separator: " ").count > 3 && Ingredient(line).amount == nil) { part = .steps; r.steps.append(Line(unnumbered(line))) }
                // Under a list without headings, short food words are ingredients too: "Salt and pepper".
                else if r.ingredients.count > 1, line.count < 40, Food.find(line) != nil { r.ingredients.append(Line(line)) }
                else if r.ingredients.isEmpty { intro.append(line) }
                // What can't be placed is kept where the cook will see it.
                else { notes.append(line) }
            }
        }
        if r.ingredients.isEmpty, r.steps.isEmpty, let all = lines.nilIfNone?.joined(separator: " ") { sentence(all, &r, &intro) }
        // A heading with nothing under it is an ordinary line.
        r.ingredients = r.ingredients.enumerated().map { n, l in l.isHeading && n == r.ingredients.count - 1 ? Line(l.text) : l }
        guard !r.ingredients.isEmpty || (sawHeading && !r.steps.isEmpty) else { return nil }
        if r.steps.count == 1 { r.steps = split(r.steps[0].text).map { Line($0) } }
        r.title = title(intro.first ?? "")
        r.notes = notes.joined(separator: "\n")
        return Found(recipe: r, image: nil, isExact: false, servingsGuessed: !saidServings)
    }

    /// "Feta pasta 1 block feta, 2 pints tomatoes, basil. Bake at 400F…": everything in one breath.
    private static func sentence(_ s: String, _ r: inout Recipe, _ intro: inout [String]) {
        let parts = s.replacingOccurrences(of: "([.!?]+)\\s+(?=\\p{Lu})", with: "$1\n", options: .regularExpression).components(separatedBy: "\n")
        guard let n = parts.firstIndex(where: { p in let c = p.components(separatedBy: ","); return c.count > 2 && c.dropFirst().filter { Ingredient($0).amount != nil }.count * 2 >= c.count - 1 }) else { return }
        var list = parts[n].components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .!")) }.filter { !$0.isEmpty }
        // The first entry still has the dish's name in front of its amount.
        if let cut = list[0].range(of: "(?<=\\s)[\\d½¼¾⅓⅔]", options: .regularExpression) {
            let name = String(list[0][..<cut.lowerBound]).trimmed
            list[0] = String(list[0][cut.lowerBound...])
            intro = [parts[..<n].first ?? name]
        }
        if let last = list.last, last.lowercased().hasPrefix("and ") { list[list.count - 1] = String(last.dropFirst(4)) }
        r.ingredients = list.map { Line($0) }
        r.steps = parts[(n + 1)...].map { unnumbered($0) }.filter { !$0.isEmpty }.map { Line($0) }
    }

    /// "520 cals | 45P 52C 12F per serving"
    private static func nutrition(_ r: inout Recipe, _ line: String) -> Bool {
        func n(_ p: String) -> Double? { first(p, line).flatMap(Double.init) }
        guard line.count < 100, let k = n("(\\d{2,4})\\s*(?:k?cals?|calories)\\b") ?? n("(?:k?cals?|calories)\\s*:?\\s*(\\d{2,4})"),
              let p = n("(\\d{1,3})\\s*g?\\s*(?:p|protein)\\b") ?? n("protein\\s*:?\\s*(\\d{1,3})"), let c = n("(\\d{1,3})\\s*g?\\s*(?:c|carbs?)\\b") ?? n("carbs?\\s*:?\\s*(\\d{1,3})"),
              let f = n("(\\d{1,3})\\s*g?\\s*(?:f|fats?)\\b") ?? n("fats?\\s*:?\\s*(\\d{1,3})") else { return false }
        // Only if the figures fit each other.
        guard abs(p * 4 + c * 4 + f * 9 - k) < k * 0.25 else { return false }
        r.published = Nutrition(kcal: k, protein: p, carbs: c, fat: f)
        return true
    }

    static func title(_ s: String) -> String {
        var t = String(s.unicodeScalars.filter { !$0.properties.isEmojiPresentation && $0.value != 0xFE0F && $0.value != 0x200D }).collapsed
        // A caption's first sentence is often all there is.
        if t.count > 60, let stop = t.firstIndex(where: { ".!?|".contains($0) }), t.distance(from: t.startIndex, to: stop) > 5 { t = String(t[..<stop]) }
        if t.count > 80 { t = t.prefix(80).split(separator: " ").dropLast().joined(separator: " ") + "…" }
        if t == t.uppercased(), t.count > 3 { t = t.capitalized }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " :-–*!"))
    }

    private static func bare(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " :*-")) }

    private static func subheading(_ s: String) -> Bool {
        s.count < 45 && !s.contains(where: \.isNumber) && (s.hasSuffix(":") || s.lowercased().hasPrefix("for the ") || (s.hasPrefix("*") && s.hasSuffix("*")))
    }

    /// "2 eggs, 1 cup flour, salt" on one line. Commas inside one ingredient don't count.
    static func list(_ s: String) -> [String] {
        let p = s.components(separatedBy: CharacterSet(charactersIn: ",;•")).map(\.trimmed).filter { !$0.isEmpty }
        let good = p.filter { Ingredient($0).amount != nil || Food.find($0) != nil }
        return p.count > 2 && good.count * 3 >= p.count * 2 && p.filter { Ingredient($0).amount != nil }.count > 1 ? p : [s]
    }

    /// Picks servings and times out of a line. True when that was all the line said.
    @discardableResult
    private static func facts(_ r: inout Recipe, _ line: String, _ saidServings: inout Bool) -> Bool {
        var hit = false
        if let n = first("(?:serves|servings|serving|makes|yields?|portions|porce|porcí|portionen|raciones)\\s*:?\\s*(?:about\\s*)?(\\d{1,3})", line) ?? first("(\\d{1,2})(?:\\s?-\\s?\\d+)?\\s+(?:servings|portions|people|porce|porcí|osoby|osob)\\b", line), let v = Double(n), v > 0 {
            r.servings = v
            saidServings = true
            hit = true
        }
        for (word, key) in [("prep(?:aration)?", \Recipe.prepMinutes), ("cook(?:ing)?|bake|baking", \Recipe.cookMinutes), ("total", \Recipe.totalMinutes)] {
            if let t = first("\\b(?:\(word))(?:\\s+time)?\\s*[-:]\\s*(\\d+[^|,•]*)", line), let s = Measures.timers(t).first { r[keyPath: key] = s.seconds / 60; hit = true }
        }
        return hit && line.count < 70
    }
}

extension Array { var nilIfNone: Self? { isEmpty ? nil : self } }

public enum HTML {
    /// Visible text on one line.
    public static func plain(_ s: String) -> String { lines(s).joined(separator: " ").collapsed }

    /// Visible text, one line per block.
    public static func lines(_ s: String) -> [String] {
        // Some sites escape their tags, and some escape them twice.
        var t = s
        if t.contains("&lt;") { t = entities(t) }
        t = t.replacingOccurrences(of: "<(script|style|noscript|svg)[^>]*>.*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "</?(?:p|div|br|li|ul|ol|h[1-6]|tr|section|article)\\b[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[/a-zA-Z!][^>]*>", with: "", options: .regularExpression)
        t = entities(t)
        if t.contains("&") { t = entities(t) }
        return t.components(separatedBy: .newlines).map(\.collapsed).filter { !$0.isEmpty }
    }

    private static let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "frac12": "½", "frac14": "¼", "frac34": "¾", "frac13": "⅓", "frac23": "⅔", "frac18": "⅛", "deg": "°",
                                                  "ndash": "–", "mdash": "—", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”", "hellip": "…", "eacute": "é", "egrave": "è", "ecirc": "ê", "agrave": "à", "acirc": "â", "aacute": "á",
                                                  "ntilde": "ñ", "ccedil": "ç", "ouml": "ö", "uuml": "ü", "auml": "ä", "icirc": "î", "oacute": "ó", "iacute": "í", "uacute": "ú", "times": "×", "frasl": "/", "reg": "®", "trade": "™", "bull": "•"]

    public static func entities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", rest = Substring(s)
        while let a = rest.firstIndex(of: "&") {
            out += rest[..<a]
            rest = rest[a...]
            let body = rest.dropFirst().prefix(10)
            guard let semi = body.firstIndex(of: ";") else { out.append("&"); rest = rest.dropFirst(); continue }
            let name = String(body[..<semi])
            var new = named[name]
            if name.hasPrefix("#") {
                let hex = name.lowercased().hasPrefix("#x")
                new = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10).flatMap { Unicode.Scalar($0) }.map { String($0) }
            }
            guard let new else { out.append("&"); rest = rest.dropFirst(); continue }
            out += new
            rest = rest[rest.index(after: semi)...]
        }
        return out + rest
    }
}
