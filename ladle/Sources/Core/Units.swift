import Foundation

public enum UnitSystem: String, Codable, CaseIterable, Sendable { case original, us, metric }

public enum Unit: String, Codable, CaseIterable, Sendable {
    case tsp, tbsp, cup, flOz, pint, quart, gallon, ml, cl, dl, l
    case g, dkg, kg, oz, lb
    case clove, can, jar, packet, slice, stick, bunch, sprig, stalk, head, pinch, dash, handful, sheet, fillet, knob, cube, block, piece

    public enum Kind: Sendable { case volume, mass, count }

    /// Millilitres, grams, or nothing for things you count.
    public var size: Double? {
        switch self {
        case .tsp: return 4.929; case .tbsp: return 14.787; case .cup: return 236.588; case .flOz: return 29.574
        case .pint: return 473.176; case .quart: return 946.353; case .gallon: return 3785.41
        case .ml: return 1; case .cl: return 10; case .dl: return 100; case .l: return 1000
        case .g: return 1; case .dkg: return 10; case .kg: return 1000; case .oz: return 28.3495; case .lb: return 453.592
        default: return nil
        }
    }

    public var kind: Kind {
        switch self {
        case .tsp, .tbsp, .cup, .flOz, .pint, .quart, .gallon, .ml, .cl, .dl, .l: return .volume
        case .g, .dkg, .kg, .oz, .lb: return .mass
        default: return .count
        }
    }

    var isMetric: Bool { [.ml, .cl, .dl, .l, .g, .dkg, .kg].contains(self) }

    static let names: [String: Unit] = {
        let all: [(Unit, String)] = [
            (.tsp, "tsp tsps teaspoon teaspoons ts lzicka lzicky lzicek lzicku"), (.tbsp, "tbsp tbsps tbs tbl tablespoon tablespoons lzice lzic lzici pl"), (.cup, "cup cups c hrnek hrnku hrnky sklenice"),
            (.flOz, "floz"), (.pint, "pint pints pt"), (.quart, "quart quarts qt"), (.gallon, "gallon gallons gal"),
            (.ml, "ml mls milliliter milliliters millilitre millilitres cc"), (.cl, "cl"), (.dl, "dl deciliter decilitre"),
            (.l, "l liter liters litre litres ltr litr litru litry"), (.g, "g gr gram grams gms gm gramu gramy"), (.dkg, "dkg dag deka"), (.kg, "kg kgs kilo kilos kilogram kilograms"),
            (.oz, "oz ounce ounces"), (.lb, "lb lbs pound pounds"), (.clove, "clove cloves strouzek strouzky strouzku"), (.can, "can cans tin tins plechovka plechovky konzerva"),
            (.jar, "jar jars"), (.packet, "packet packets pack packs package packages pkg sachet sachets bag bags box boxes balicek balicky balicku prasek baleni sacek"),
            (.slice, "slice slices rasher rashers platek platky platku"), (.stick, "stick sticks"), (.bunch, "bunch bunches svazek svazku"), (.sprig, "sprig sprigs snitka snitky"),
            (.stalk, "stalk stalks rib ribs"), (.head, "head heads"), (.pinch, "pinch pinches spetka spetku spetky"), (.dash, "dash dashes splash drizzle"),
            (.handful, "handful handfuls hrst hrsti"), (.sheet, "sheet sheets"), (.fillet, "fillet fillets filet filets"), (.knob, "knob knobs"),
            (.cube, "cube cubes"), (.block, "block blocks"), (.piece, "piece pieces pc pcs ks kus kusy kusu"),
        ]
        var out: [String: Unit] = [:]
        for (u, words) in all { for w in words.split(separator: " ") { out[String(w)] = u } }
        return out
    }()

    static let czech: Set<String> = ["lzicka", "lzicky", "lzicek", "lzicku", "lzice", "lzic", "lzici", "hrnek", "hrnku", "hrnky", "sklenice", "strouzek", "strouzky", "strouzku", "plechovka", "plechovky",
                                     "balicek", "balicky", "balicku", "prasek", "platek", "platky", "platku", "svazek", "svazku", "snitka", "snitky", "spetka", "spetku", "spetky", "hrst", "hrsti", "ks", "kus", "kusy", "kusu"]

    /// Reads a unit word. "T" and "t" differ: tablespoon and teaspoon.
    public init?(word: String) {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        if w == "T" { self = .tbsp; return }
        if w == "t" { self = .tsp; return }
        // "lžíce" and "lzice" are the same word.
        guard let u = Self.names[Food.plain(w)] else { return nil }
        self = u
    }

    public func name(for amount: Double) -> String {
        let many = amount > 1.0001
        switch self {
        case .tsp, .tbsp, .ml, .cl, .dl, .l, .g, .dkg, .kg, .oz, .lb: return rawValue
        case .flOz: return "fl oz"
        case .cup, .pint, .quart, .gallon, .clove, .can, .jar, .packet, .slice, .stick, .sprig, .stalk, .head, .handful, .sheet, .fillet, .knob, .cube, .block, .piece:
            return rawValue + (many ? "s" : "")
        case .bunch, .pinch, .dash: return rawValue + (many ? "es" : "")
        }
    }
}

/// An amount, or a range such as 2–3.
public struct Amount: Codable, Hashable, Sendable {
    public var low: Double
    public var high: Double?
    public var unit: Unit?

    public init(_ low: Double, _ unit: Unit? = nil, high: Double? = nil) { self.low = low; self.high = high; self.unit = unit }

    public func scaled(_ f: Double) -> Amount { Amount(low * f, unit, high: high.map { $0 * f }) }

    /// Millilitres or grams, using the top of a range.
    public var base: Double? { unit?.size.map { $0 * (high ?? low) } }

    /// The unit a cook would pick: 4 tbsp is ¼ cup, 1200 g is 1.2 kg.
    public func tidy() -> Amount {
        guard let u = unit, let size = u.size else { return self }
        func to(_ v: Unit) -> Amount { Amount(low * size / v.size!, v, high: high.map { $0 * size / v.size! }) }
        let b = low * size * 1.0005
        switch u {
        case .g, .dkg, .kg: return to(b >= 1000 ? .kg : .g)
        case .ml, .cl, .dl, .l: return to(b >= 1000 ? .l : .ml)
        case .oz, .lb: return to(b >= 453.5 ? .lb : .oz)
        case .tsp, .tbsp, .cup:
            if b >= 59 { return to(.cup) }
            return to(b >= 14.7 ? .tbsp : .tsp)
        default: return self
        }
    }

    public var text: String {
        if high == nil, let t = spoons { return t }
        let metric = unit?.isMetric ?? false
        func show(_ v: Double) -> String { metric ? Self.decimal(v, unit) : Self.fraction(v) }
        let a = show(low), n = high.map { b -> String in let t = show(b); return t == a ? a : a + "–" + t } ?? a
        guard let unit else { return n }
        return n + " " + unit.name(for: high ?? low)
    }

    /// What a measuring set can do: "¼ cup + 2 tbsp" instead of "⅜ cup", "1 lb 14 oz" instead of "1⅞ lb".
    private var spoons: String? {
        switch unit {
        case .cup?:
            let fits = [0, 0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75, 1]
            if low >= 4 || fits.contains(where: { abs(low - low.rounded(.down) - $0) < 0.03 }) { return nil }
            // The cup measure that leaves the roundest number of spoons.
            let whole = (low + 0.01).rounded(.down), parts: [Double] = [0, 0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75]
            var main = 0.0, least = Double.infinity
            for part in parts where whole + part > 0 && whole + part < low {
                let spoons = (low - whole - part) * 16
                let miss = abs(spoons - spoons.rounded()) * 4 + spoons * 0.05
                if miss < least { least = miss; main = whole + part }
            }
            let rest = ((low - main) * 16).rounded()
            return main > 0 && rest >= 1 ? Amount(main, .cup).text + " + " + Amount(rest, .tbsp).text : nil
        case .tbsp?:
            let whole = (low + 0.01).rounded(.down), rest = ((low - whole) * 3 * 4).rounded() / 4
            if whole == 0 || low >= 8 || rest < 0.5 || abs(low - whole - 0.5) < 0.02 { return nil }
            return rest >= 3 ? nil : Amount(whole, .tbsp).text + " + " + Amount(rest, .tsp).text
        case .lb?:
            let whole = (low + 0.01).rounded(.down), rest = ((low - whole) * 16).rounded()
            if rest < 1 || [4, 8, 12].contains(rest) { return nil }
            if rest == 16 { return Amount(whole + 1, .lb).text }
            return whole == 0 ? Amount(rest, .oz).text : "\(Int(whole)) lb \(Int(rest)) oz"
        case .oz? where low >= 3: return Amount.plain((low * 2).rounded() / 2).replacingOccurrences(of: ".5", with: "½") + " oz"
        default: return nil
        }
    }

    static func decimal(_ v: Double, _ unit: Unit? = nil) -> String {
        let big = unit == .kg || unit == .l
        let step: Double = big ? 0.05 : v >= 100 ? 5 : v >= 5 ? 1 : v >= 1 ? 0.5 : 0.25
        let r = (v / step).rounded() * step
        return plain(v > 0 && r == 0 ? step : r)
    }

    static func plain(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.2f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    static func fraction(_ v: Double) -> String {
        let marks: [(Double, String)] = [(0, ""), (0.125, "⅛"), (0.25, "¼"), (1.0 / 3, "⅓"), (0.375, "⅜"), (0.5, "½"), (0.625, "⅝"), (2.0 / 3, "⅔"), (0.75, "¾"), (0.875, "⅞"), (1, "")]
        if v >= 20 { return String(Int(v.rounded())) }
        var whole = Int(v)
        let part = v - Double(whole), best = marks.min { abs($0.0 - part) < abs($1.0 - part) }!
        if best.0 == 1 { whole += 1 }
        if whole == 0, best.1.isEmpty { return v > 0 ? "⅛" : "0" }
        return (whole > 0 ? String(whole) : "") + best.1
    }
}
