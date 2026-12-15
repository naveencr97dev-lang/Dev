import Foundation

/// Fill-in-the-blank ("cloze") cards: a passage with {{c1::answer}} or {{c1::answer::hint}} markers.
/// Each marker number becomes its own card; the other blanks show their answers.
public enum Cloze {
    public struct Part: Hashable, Sendable {
        public var text: String
        /// The blank number, or nil for plain text.
        public var index: Int?
        public var hint: String?
    }

    /// Splits a passage into plain text and blanks.
    public static func parts(_ s: String) -> [Part] {
        var out: [Part] = []
        var rest = Substring(s)
        while let open = rest.range(of: "{{c") {
            let afterOpen = rest[open.upperBound...]
            guard let sep = afterOpen.range(of: "::"),
                  let n = Int(afterOpen[..<sep.lowerBound]), n > 0,
                  let close = afterOpen[sep.upperBound...].range(of: "}}") else { break }
            if open.lowerBound > rest.startIndex { out.append(Part(text: String(rest[..<open.lowerBound]), index: nil)) }
            let body = afterOpen[sep.upperBound..<close.lowerBound]
            if let h = body.range(of: "::") {
                out.append(Part(text: String(body[..<h.lowerBound]), index: n, hint: String(body[h.upperBound...])))
            } else {
                out.append(Part(text: String(body), index: n))
            }
            rest = afterOpen[close.upperBound...]
        }
        if !rest.isEmpty { out.append(Part(text: String(rest), index: nil)) }
        return out
    }

    /// The blank numbers used, in order.
    public static func indices(_ s: String) -> [Int] {
        Array(Set(parts(s).compactMap(\.index))).sorted()
    }

    /// The question for blank `index`: that blank hidden as "[…]" (or "[hint]"), others shown.
    public static func question(_ s: String, index: Int) -> String {
        parts(s).map { p in
            guard let i = p.index, i == index else { return p.text }
            return "[" + (p.hint.map { $0.isEmpty ? "…" : $0 } ?? "…") + "]"
        }.joined()
    }

    /// The passage with every marker removed.
    public static func plain(_ s: String) -> String { parts(s).map(\.text).joined() }

    /// Builds a passage from words, hiding the chosen word positions. Runs of neighbouring
    /// chosen words become one blank. With `separate`, each blank gets its own number (one card
    /// each); otherwise they all share c1 (one card).
    public static func make(words: [String], hidden: Set<Int>, separate: Bool) -> String {
        var out: [String] = []
        var n = 0
        var i = 0
        while i < words.count {
            if hidden.contains(i) {
                var j = i
                while j + 1 < words.count, hidden.contains(j + 1) { j += 1 }
                n += 1
                out.append("{{c\(separate ? n : 1)::" + words[i...j].joined(separator: " ") + "}}")
                i = j + 1
            } else {
                out.append(words[i])
                i += 1
            }
        }
        return out.joined(separator: " ")
    }

    /// Word positions hidden in a passage made by `make` (used to edit it again).
    public static func hiddenWords(_ s: String) -> (words: [String], hidden: Set<Int>, separate: Bool) {
        var words: [String] = []
        var hidden: Set<Int> = []
        for p in parts(s) {
            let ws = p.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if p.index != nil { hidden.formUnion(words.count..<(words.count + ws.count)) }
            words += ws
        }
        return (words, hidden, indices(s).count > 1)
    }
}
