import Foundation

/// One printed line of a PDF page. Points, measured from the page's top left corner.
public struct PrintedLine: Codable, Hashable, Sendable {
    public struct Style: Codable, Hashable, Sendable {
        public var start, length: Int
        public var bold, italic: Bool
        public init(start: Int, length: Int, bold: Bool, italic: Bool) {
            self.start = start; self.length = length; self.bold = bold; self.italic = italic
        }
    }
    public var text: String
    /// Where the line starts in the page's text, in UTF-16 units.
    public var start: Int
    public var x, y, width, height, size: Double
    /// Bold and italic parts, counted from the start of the line.
    public var styles: [Style]

    public init(text: String, start: Int, x: Double, y: Double, width: Double, height: Double, size: Double, styles: [Style] = []) {
        self.text = text; self.start = start; self.x = x; self.y = y
        self.width = width; self.height = height; self.size = size; self.styles = styles
    }
    var right: Double { x + width }
}

public struct PrintedPicture: Codable, Hashable, Sendable {
    public var file: String
    /// Points from the top of the page, and the share of the page's width it takes.
    public var y, share: Double
    public var pixelWidth, pixelHeight: Int
    /// Drawn on plain paper, like a chart, so it can take the page's colours.
    public var onPaper: Bool?
    public init(file: String, y: Double, share: Double, pixelWidth: Int, pixelHeight: Int, onPaper: Bool = false) {
        self.onPaper = onPaper
        self.file = file; self.y = y; self.share = share; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
    }
}

public struct PrintedPage: Codable, Sendable {
    public var index: Int
    public var width, height: Double
    public var text: String
    public var lines: [PrintedLine]
    public var pictures: [PrintedPicture]
    public init(index: Int, width: Double, height: Double, text: String, lines: [PrintedLine], pictures: [PrintedPicture] = []) {
        self.index = index; self.width = width; self.height = height; self.text = text; self.lines = lines; self.pictures = pictures
    }
}

/// A run of pages read as one chapter.
public struct PrintChapter: Codable, Hashable, Sendable {
    public var title: String?
    public var first, last: Int
    public init(title: String?, first: Int, last: Int) { self.title = title; self.first = first; self.last = last }
}

/// A chapter of a PDF as flowing text, and where every piece of it is printed.
public struct FlowChapter: Codable, Sendable {
    public struct Segment: Codable, Hashable, Sendable {
        /// Start in the flowing text; the page, and the start and length in that page's text.
        public var at, page, start, length: Int
        /// How far down the page the line is, 0...1.
        public var top: Double
    }
    public struct Spot: Hashable, Sendable { public var page, offset: Int; public var top: Double }
    public struct Part: Hashable, Sendable { public var page: Int; public var range: Range<Int>; public var text: String }

    public var body: String
    public var text: String
    public var segments: [Segment]
    public var pageTexts: [Int: String]

    /// Where a place in the flowing text is printed.
    public func spot(at offset: Int) -> Spot? {
        guard !segments.isEmpty else { return nil }
        // Joins between lines aren't printed anywhere; use the text after them.
        let i = segments.firstIndex { offset < $0.at + $0.length } ?? segments.count - 1
        let s = segments[i]
        return Spot(page: s.page, offset: s.start + min(max(0, offset - s.at), s.length - 1), top: s.top)
    }

    /// The reverse of `spot`: a character on a page, or the text nearest after it.
    public func offset(page: Int, character: Int) -> Int {
        var best: Segment?
        for s in segments where s.page == page && s.start + s.length > character {
            if best == nil || s.start < best!.start { best = s }
        }
        if let s = best { return s.at + max(0, character - s.start) }
        return start(ofPage: page + 1)
    }

    public func offset(page: Int, fraction: Double) -> Int {
        if fraction <= 0.02 { return start(ofPage: page) }
        return segments.first { $0.page == page && $0.top >= fraction - 0.012 }?.at ?? start(ofPage: page + 1)
    }

    private func start(ofPage page: Int) -> Int { segments.first { $0.page >= page }?.at ?? max(0, text.utf16.count - 1) }

    /// A stretch of the flowing text, page by page.
    public func parts(_ range: Range<Int>) -> [Part] {
        let all = Array(text.utf16)
        var out: [Part] = []
        for s in segments where s.at < range.upperBound && s.at + s.length > range.lowerBound {
            let a = max(s.at, range.lowerBound), b = min(s.at + s.length, range.upperBound)
            let printed = s.start + a - s.at ..< s.start + b - s.at
            if let i = out.lastIndex(where: { $0.page == s.page }) {
                out[i].range = min(out[i].range.lowerBound, printed.lowerBound) ..< max(out[i].range.upperBound, printed.upperBound)
                // Spaces put in where lines were joined.
                if s.at == a, a > 0, all[a - 1] == 32 { out[i].text += " " }
                out[i].text += String(decoding: all[a..<b], as: UTF16.self)
            } else {
                out.append(Part(page: s.page, range: printed, text: String(decoding: all[a..<b], as: UTF16.self)))
            }
        }
        return out.map { Part(page: $0.page, range: $0.range, text: $0.text.collapsed) }.filter { !$0.text.isEmpty }
    }

    /// Where a highlight falls in the flowing text. Older ones only have their words to go by.
    public func range(of h: Highlight) -> Range<Int>? {
        guard let page = pageTexts[h.section] else { return nil }
        let printed: Range<Int>
        if let a = h.start, let b = h.end, a < b { printed = a..<b } else {
            let words = h.quote.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            guard !words.isEmpty, let re = try? NSRegularExpression(pattern: words.joined(separator: "\\s+")),
                  let m = re.firstMatch(in: page, range: NSRange(location: 0, length: page.utf16.count)) else { return nil }
            printed = m.range.location ..< m.range.location + m.range.length
        }
        let hit = segments.filter { $0.page == h.section && $0.start < printed.upperBound && $0.start + $0.length > printed.lowerBound }
        guard let a = hit.map({ $0.at + max(0, printed.lowerBound - $0.start) }).min(),
              let b = hit.map({ $0.at + min($0.length, printed.upperBound - $0.start) }).max(), a < b else { return nil }
        return a..<b
    }
}

/// Turns printed pages back into paragraphs, so a PDF can be read at any size like an EPUB.
public enum PrintReflow {
    // MARK: The whole book

    /// Whether a PDF is best opened as text: a long, upright, mostly written book.
    public static func suits(pageCount: Int, samples: [(characters: Int, width: Double, height: Double)]) -> Bool {
        guard pageCount >= 40, !samples.isEmpty else { return false }
        let upright = samples.filter { $0.height > $0.width }.count, full = samples.filter { $0.characters >= 400 }.count
        return Double(upright) >= Double(samples.count) * 0.8 && Double(full) >= Double(samples.count) * 0.6
    }

    /// Chapters from the book's own contents. Very long stretches are cut where a page ends with a full stop.
    public static func chapters(pageCount: Int, outline: [(title: String, level: Int, page: Int)], endsCleanly: [Bool]) -> [PrintChapter] {
        guard pageCount > 0 else { return [] }
        let valid = outline.filter { (0..<pageCount).contains($0.page) }
        var level = 0
        while level < 2, Set(valid.filter { $0.level <= level }.map(\.page)).count < 3 { level += 1 }
        var starts: [(page: Int, title: String?)] = []
        for e in valid.filter({ $0.level <= level }).sorted(by: { $0.page < $1.page }) where starts.last?.page != e.page {
            starts.append((e.page, e.title))
        }
        if starts.first?.page != 0 { starts.insert((0, nil), at: 0) }
        var out: [PrintChapter] = []
        for (i, s) in starts.enumerated() {
            let last = i + 1 < starts.count ? starts[i + 1].page - 1 : pageCount - 1
            var from = s.page
            while last - from >= 40 {
                let middle = from + 29
                let cut = (0...6).flatMap { [middle - $0, middle + $0] }.first { endsCleanly.indices.contains($0) && endsCleanly[$0] } ?? middle
                out.append(PrintChapter(title: s.title, first: from, last: cut))
                from = cut + 1
            }
            out.append(PrintChapter(title: s.title, first: from, last: last))
        }
        return out
    }

    /// A line without its page number, so the same running title on many pages looks the same.
    public static func headerKey(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).filter { !isNumber(String($0)) }.joined(separator: " ")
    }

    /// Titles repeated at the top or bottom of pages. `edges` has the first and last lines of every page.
    public static func headers(edges: [[String]]) -> Set<String> {
        var seen: [String: Int] = [:]
        for page in edges { for key in Set(page.map(headerKey)) where !key.isEmpty && key.count < 90 { seen[key, default: 0] += 1 } }
        return Set(seen.filter { $0.value >= 3 }.keys)
    }

    static func isNumber(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "-–—|.[]() ")).lowercased()
        guard !t.isEmpty, t.count <= 6 else { return false }
        return t.allSatisfy(\.isNumber) || t.allSatisfy { "ivxlc".contains($0) }
    }

    public static func endsSentence(_ s: String) -> Bool {
        guard let c = s.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)]»")).last else { return true }
        return ".!?…:".contains(c)
    }

    // MARK: One chapter

    private enum Kind: Hashable { case text, small, centered, item, heading(Int) }
    private struct Line {
        var l: PrintedLine
        var page: Int
        var kind: Kind
        var left, right, top: Double
        var allBold: Bool
        /// On a page of notes or an index, where every line but an entry's first is set in.
        var hanging: Bool
    }

    public static func chapter(_ pages: [PrintedPage], headers: Set<String>) -> FlowChapter {
        let body = commonest(pages.flatMap(\.lines).map { (($0.size * 2).rounded() / 2, Double($0.text.count)) }) ?? 11
        let pitch = commonest(pages.flatMap { p in
            zip(p.lines, p.lines.dropFirst()).compactMap { a, b -> (Double, Double)? in
                let d = b.y - a.y
                return abs(a.size - body) < 0.6 && abs(b.size - body) < 0.6 && d > body * 0.8 && d < body * 3 ? ((d * 2).rounded() / 2, 1) : nil
            }
        }) ?? body * 1.3

        // Left-hand and right-hand pages can have different margins.
        func edges(_ lines: [PrintedLine]) -> (Double, Double)? {
            let own = lines.filter { abs($0.size - body) < 0.8 }
            guard own.count >= 6 else { return nil }
            var counts: [Double: Int] = [:]
            for l in own { counts[(l.x / 2).rounded() * 2, default: 0] += 1 }
            let left = counts.filter { Double($0.value) >= max(2, Double(own.count) * 0.15) }.keys.min() ?? own.map(\.x).min()!
            let rights = own.map(\.right).sorted()
            return (left, rights[Int(Double(rights.count - 1) * 0.95)])
        }
        let sides = [0, 1].map { side in edges(pages.filter { $0.index % 2 == side }.flatMap(\.lines)) }

        var lines: [Line] = [], notes: [Int: [Line]] = [:], pictures: [(after: Int, picture: PrintedPicture)] = []
        for (n, p) in pages.enumerated() {
            let (left, right) = edges(p.lines) ?? sides[p.index % 2] ?? sides[1 - p.index % 2]
                ?? (p.lines.map(\.x).min() ?? 0, p.lines.map(\.right).max() ?? p.width)
            var own = p.lines.filter { !$0.text.trimmed.isEmpty }
            // Up to two header lines at each end, set apart from the text.
            for _ in 0..<2 {
                if let f = own.first, isHeader(f, next: own.dropFirst().first, headers, body, pitch) { own.removeFirst() }
                if let l = own.last, isHeader(l, next: own.dropLast().last, headers, body, pitch) { own.removeLast() }
            }
            let caps = mendLargeLetters(&own, body)
            let flush = own.map { $0.x <= left + body * 0.6 }
            // Set-in lines that carry on a sentence, and full lines at the margin that do.
            var carried = 0, running = 0
            for (i, l) in own.enumerated().dropFirst() where !endsSentence(own[i - 1].text) && flush[i - 1] && own[i - 1].right > right - body * 4 {
                if flush[i] { running += 1 } else if l.size <= body * 1.1 { carried += 1 }
            }
            let hanging = carried >= 3 && running * 3 <= carried
            var made = own.map { l -> Line in
                let n = max(1, l.text.trimmed.utf16.count)
                let bold = l.styles.filter(\.bold).map(\.length).reduce(0, +) >= n * 9 / 10
                return Line(l: l, page: p.index, kind: caps.contains(l.start) ? .text : kind(l, bold, body, left, right), left: left, right: right,
                            top: min(1, max(0, l.y / max(1, p.height))), allBold: bold, hanging: hanging)
            }
            // Lines of a set-in block can look centred; real ones don't start at the same place as their neighbours.
            for i in made.indices where made[i].kind == .centered {
                let near = [i - 1, i + 1].filter { made.indices.contains($0) }.map { made[$0].l }
                if near.contains(where: { abs($0.x - made[i].l.x) < 1.5 && abs($0.size - made[i].l.size) < 0.6 && abs($0.width - made[i].l.width) > 1 && abs($0.y - made[i].l.y) < pitch * 1.6 }) {
                    made[i].kind = made[i].l.size <= body * 0.88 ? .small : .text
                }
            }
            // Small print at the foot of a page would interrupt a paragraph that runs on; keep it for after.
            var foot = made.count
            while foot > 0, made[foot - 1].l.size <= body * 0.92 { foot -= 1 }
            // Small print that goes on at the top of the next page is part of the text.
            if n + 1 < pages.count, let next = pages[n + 1].lines.first(where: { !isHeader($0, next: nil, headers, body, pitch) }), next.size <= body * 0.92 { foot = made.count }
            if foot == 0 || made[..<foot].allSatisfy({ $0.kind != .text }) { foot = made.count }
            for pic in p.pictures.sorted(by: { $0.y < $1.y }) {
                pictures.append((lines.count + made[..<foot].filter { $0.l.y < pic.y }.count, pic))
            }
            lines += made[..<foot]
            if foot < made.count { notes[lines.count] = Array(made[foot...]) }
        }

        var blocks: [[Line]] = [], extras: [Int: [PrintedPicture]] = [:]
        var waiting: [Line] = []
        func add(_ some: [Line]) {
            for l in some {
                if let last = blocks.last?.last, joins(last, l, blocks.last!, body, pitch) { blocks[blocks.count - 1].append(l) } else { blocks.append([l]) }
            }
        }
        for (i, l) in lines.enumerated() {
            let runsOn = blocks.last?.last.map { joins($0, l, blocks.last!, body, pitch) } ?? false
            if !runsOn, !waiting.isEmpty { blocks.append([waiting[0]]); add(Array(waiting.dropFirst())); waiting = [] }
            // The small print is its own block, so what follows can't join it.
            if runsOn { blocks[blocks.count - 1].append(l) } else { blocks.append([l]) }
            // A picture goes after the paragraph it sits in.
            for p in pictures where p.after == i + 1 { extras[blocks.count - 1, default: []].append(p.picture) }
            waiting += notes[i + 1] ?? []
        }
        if let first = waiting.first { blocks.append([first]); add(Array(waiting.dropFirst())) }

        // Books that split words do it every few lines. In others a hyphen at the end of a line belongs to the word.
        let split = lines.filter { "-\u{2010}".contains($0.l.text.trimmed.last ?? " ") }.count
        var out = Writer(whole: pages.map { $0.text.lowercased() }.joined(separator: "\n"), splitsWords: split * 30 >= lines.count)
        for p in pictures where p.after == 0 { out.picture(p.picture) }
        for (i, b) in blocks.enumerated() {
            out.block(b.map { ($0.l, $0.page, $0.top) }, tag: tag(b), plainBold: b[0].allBold)
            for p in extras[i] ?? [] { out.picture(p) }
        }
        return FlowChapter(body: out.html, text: String(decoding: out.text, as: UTF16.self), segments: out.segments,
                           pageTexts: Dictionary(pages.map { ($0.index, $0.text) }, uniquingKeysWith: { a, _ in a }))
    }

    private static func commonest(_ values: [(Double, Double)]) -> Double? {
        var weights: [Double: Double] = [:]
        for (v, w) in values { weights[v, default: 0] += w }
        return weights.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
    }

    private static func isHeader(_ l: PrintedLine, next: PrintedLine?, _ headers: Set<String>, _ body: Double, _ pitch: Double) -> Bool {
        let text = l.text.trimmed
        // Chapter titles can repeat too, apart from their number.
        if l.size >= body * 1.3 { return false }
        if isNumber(text) { return true }
        guard headers.contains(headerKey(text)) else { return false }
        guard let next else { return true }
        return abs(next.y - l.y) > pitch * 1.25 || abs(l.size - next.size) > 0.8
    }

    /// Chapters can open with a large letter and small capitals, which come as loose pieces in any order.
    /// Puts them in reading order, and gives where they start.
    private static func mendLargeLetters(_ lines: inout [PrintedLine], _ body: Double) -> Set<Int> {
        var found: Set<Int> = []
        for i in lines.indices {
            let cap = lines[i], text = cap.text.trimmed
            guard cap.size > body * 1.6, text.count <= 2, text.contains(where: \.isLetter) else { continue }
            let near = lines.indices.filter { j in
                let l = lines[j]
                return j != i && abs(j - i) <= 3 && l.x >= cap.right - 3 && l.size <= body * 1.1 && l.y + l.height / 2 > cap.y && l.y + l.height / 2 < cap.y + cap.height
            }
            guard let first = near.min(by: { lines[$0].y + lines[$0].height < lines[$1].y + lines[$1].height }) else { continue }
            let foot = lines[first].y + lines[first].height
            let row = near.filter { abs(lines[$0].y + lines[$0].height - foot) < body * 0.5 }.map { lines[$0] }.sorted { $0.x < $1.x }
            let starts = Set(row.map(\.start) + [cap.start])
            lines.removeAll { starts.contains($0.start) }
            lines.insert(contentsOf: [cap] + row, at: min(i, near.min() ?? i))
            found.formUnion(starts)
        }
        return found
    }

    private static let bullets: Set<Character> = ["•", "●", "▪", "◦", "‣", "■", "○", "◆", "➢", "✓"]

    private static func startsWithNumber(_ s: String) -> Bool { s.range(of: "^[0-9]{1,3}[.)]\\s+\\S", options: .regularExpression) != nil }

    private static func kind(_ l: PrintedLine, _ bold: Bool, _ body: Double, _ left: Double, _ right: Double) -> Kind {
        let text = l.text.trimmed, letters = text.filter(\.isLetter), column = max(1, right - left)
        if let c = text.first, bullets.contains(c) { return .item }
        if l.x > left + body * 0.6, l.size < body * 1.15, startsWithNumber(text) { return .item }
        if l.size >= body * 1.15, !letters.isEmpty || isNumber(text), text.count > 2 || l.size < body * 2 || isNumber(text) {
            return .heading(l.size >= body * 1.45 ? 1 : 2)
        }
        let centered = abs((l.x + l.right) / 2 - (left + right) / 2) < column * 0.04 && l.x > left + body * 1.5 && l.right < right - body
        let short = text.count < 80 && !text.hasSuffix(".") && !text.hasSuffix(",")
        if letters.count >= 3, short {
            if bold, l.width < column * 0.9 || letters.allSatisfy(\.isUppercase) { return .heading(3) }
            if centered, letters.allSatisfy(\.isUppercase) { return .heading(3) }
        }
        if centered { return .centered }
        return l.size <= body * 0.88 ? .small : .text
    }

    /// Whether a line carries on the paragraph before it.
    private static func joins(_ a: Line, _ b: Line, _ block: [Line], _ body: Double, _ pitch: Double) -> Bool {
        let samePage = a.page == b.page, dy = b.l.y - a.l.y, size = max(a.l.size, b.l.size)
        // Pieces of one printed line.
        if samePage, abs(dy + b.l.height - a.l.height) < size * 0.4, b.l.x >= a.l.right - 1 { return true }
        // A large first letter.
        if samePage, a.l.text.trimmed.count <= 2, a.l.size > body * 1.8, a.l.text.trimmed.allSatisfy(\.isLetter), b.kind == .text { return true }
        if b.kind == .item { return false }
        // "2. " after a full stop is the next one in a list, even at the margin.
        if endsSentence(a.l.text), startsWithNumber(b.l.text.trimmed) { return false }
        if case .heading = a.kind {
            guard a.kind == b.kind, samePage, abs(a.l.size - b.l.size) < 0.8 else { return false }
            return dy > 0 && dy < size * 1.9 && a.allBold == b.allBold
        }
        if case .heading = b.kind { return false }
        if (a.kind == .small) != (b.kind == .small), abs(a.l.size - b.l.size) > 0.8 { return false }
        let hyphen = "-\u{AD}\u{2010}".contains(a.l.text.trimmed.last ?? " ")
        if samePage {
            let near = pitch * max(0.8, min(a.l.size, b.l.size) / body)
            if dy < 0 { return !endsSentence(a.l.text) }   // The next column.
            if dy > near * 1.45 { return false }
        }
        if hyphen, b.l.text.trimmed.first?.isLowercase == true { return true }
        if a.kind == .centered || b.kind == .centered { return false }
        // The next word would have fitted, so the line was ended on purpose.
        let word = Double(b.l.text.trimmed.prefix { !$0.isWhitespace }.count + 1)
        let room = a.right - a.l.right, wide = b.l.width / Double(max(1, b.l.text.trimmed.count))
        if room > word * wide + (a.right - a.left) * 0.02 { return false }
        // Indented, when the line before wasn't.
        let ax = a.l.x - a.left, bx = b.l.x - b.left
        if block[0].kind == .item { return true }
        if a.hanging, b.hanging { return bx > body * 0.6 }
        if bx > ax + body * 0.6 { return false }
        // Two indented lines in a row: only the first line of a paragraph is indented, so the second starts a new one.
        if bx > body * 0.6, block.count == 1, endsSentence(a.l.text) { return false }
        return true
    }

    private static func tag(_ b: [Line]) -> (String, String) {
        switch b[0].kind {
        case .heading(let n): return ("h\(n)", "")
        case .centered: return ("p", b.count == 1 ? "c" : "")
        case .item: return ("p", "li")
        case .small: return ("p", "s")
        case .text:
            let inset = b.count > 1 && b.allSatisfy { $0.l.x > $0.left + $0.l.size * 1.4 }
            return ("p", inset ? "q" : "")
        }
    }

    // MARK: Writing

    /// Builds the page. The text between the tags is exactly `text`, so places can be counted in it.
    private struct Writer {
        let whole: String, splitsWords: Bool
        var html = "", text: [UInt16] = [], segments: [FlowChapter.Segment] = []

        mutating func picture(_ p: PrintedPicture) {
            html += "<figure><img\(p.onPaper == true ? " class=\"folio-paper\"" : "") src=\"\(p.file)\" width=\"\(p.pixelWidth)\" height=\"\(p.pixelHeight)\" style=\"width:\(Int((min(1, p.share) * 100).rounded()))%\" alt=\"\"></figure>"
        }

        mutating func block(_ lines: [(PrintedLine, Int, Double)], tag: (String, String), plainBold: Bool) {
            html += "<\(tag.0)" + (tag.1.isEmpty ? ">" : " class=\"\(tag.1)\">")
            let heading = tag.0 != "p"
            for (i, (l, page, top)) in lines.enumerated() {
                let units = Array(l.text.utf16)
                func blank(_ u: UInt16) -> Bool { u <= 32 || u == 0xA0 || u == 0xFFFC || (u >= 0x7F && u < 0xA0) }
                var from = 0, to = units.count
                while from < to, blank(units[from]) { from += 1 }
                while to > from, blank(units[to - 1]) { to -= 1 }
                guard from < to else { continue }
                var gap = " "
                if i + 1 < lines.count {
                    let next = lines[i + 1].0.text.trimmed, last = units[to - 1]
                    if last == 0xAD { to -= 1; gap = "" }
                    else if last == 0x2D || last == 0x2010 {
                        gap = ""
                        if next.first?.isLowercase == true, !isCompound(l.text.trimmed, next) { to -= 1 }
                    } else if last == 0x2014 || next.first == "\u{2014}" { gap = "" }
                    if to - from <= 2, l.size > lines[i + 1].0.size * 1.6 { gap = lines[i + 1].0.x - l.right > l.size * 0.12 ? " " : "" }
                }
                var run = from
                while run < to {
                    if blank(units[run]) && units[run] != 32 && units[run] != 0xA0 { run += 1; continue }
                    let style = l.styles.first { run >= $0.start && run < $0.start + $0.length }
                    var end = run + 1
                    while end < to, !(blank(units[end]) && units[end] != 32 && units[end] != 0xA0),
                          l.styles.first(where: { end >= $0.start && end < $0.start + $0.length }) == style { end += 1 }
                    let b = style?.bold == true && !heading && !(plainBold && tag.1 == "c"), it = style?.italic == true
                    let piece = Array(units[run..<end])
                    segments.append(.init(at: text.count, page: page, start: l.start + run, length: piece.count, top: top))
                    text += piece
                    html += (b ? "<b>" : "") + (it ? "<i>" : "") + escape(piece) + (it ? "</i>" : "") + (b ? "</b>" : "")
                    run = end
                }
                if i + 1 < lines.count, !gap.isEmpty { text.append(32); html += gap }
            }
            html += "</\(tag.0)>"
        }

        private func escape(_ u: [UInt16]) -> String {
            String(decoding: u, as: UTF16.self).replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }

        /// "well-" and "known": keep the hyphen when the word has one of its own.
        private func isCompound(_ a: String, _ b: String) -> Bool {
            let left = String(a.dropLast().reversed().prefix { $0.isLetter }.reversed()), right = String(b.prefix { $0.isLetter })
            guard !left.isEmpty, !right.isEmpty, left.lowercased() != "self" else { return true }
            if whole.contains((left + "-" + right).lowercased()) { return true }
            return !splitsWords && whole.range(of: "\\b\((left + right).lowercased())\\b", options: .regularExpression) == nil
        }
    }

    /// The page the text is shown on. `ReaderCSS` adds colours, fonts and sizes.
    public static func page(_ body: String, language: String?) -> String {
        """
        <!DOCTYPE html><html lang="\(language ?? "en")"><head><meta charset="utf-8"><title></title><style>
        p { margin: 0 0 1em; } h1, h2, h3 { text-align: center; line-height: 1.3; -webkit-hyphens: none; hyphens: none; }
        h1 { font-size: 1.5em; margin: 1.6em 0 1em; } h2 { font-size: 1.25em; margin: 1.4em 0 0.8em; } h3 { font-size: 1em; margin: 1.4em 0 0.8em; }
        body > :first-child { margin-top: 0; } p.c { text-align: center; } p.li { margin-left: 1em; } p.q { margin-left: 1.2em; margin-right: 1.2em; }
        p.s { font-size: 0.88em; } figure { margin: 1em 0; text-align: center; } img { height: auto; }
        </style></head><body>
        """ + body + "</body></html>"
    }
}
