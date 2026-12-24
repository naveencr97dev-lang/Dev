import PDFKit
import SwiftUI

/// Lays the words of a PDF out again to fit the screen, a chapter at a time. Keeps the results in Caches.
actor PrintText {
    struct Plan: Codable, Sendable {
        var chapters: [PrintChapter]
        var headers: Set<String>
    }

    private let url: URL, folder: URL
    private var document: PDFDocument?
    private var plan: Plan?

    init(url: URL, folder: URL) {
        self.url = url
        self.folder = folder
    }

    private func open() throws -> PDFDocument {
        if let document { return document }
        guard let doc = PDFDocument(url: url), !doc.isLocked else { throw CocoaError(.fileReadCorruptFile) }
        document = doc
        return doc
    }

    nonisolated static func fileName(_ chapter: Int) -> String { "c\(chapter).html" }

    /// Splits the book into chapters and finds the titles repeated on its pages.
    func prepare() throws -> Plan {
        if let plan { return plan }
        let file = folder.appendingPathComponent("plan.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Plan.self, from: data) {
            plan = saved
            return saved
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let doc = try open()
        var edges: [[String]] = [], clean: [Bool] = []
        for i in 0..<doc.pageCount {
            autoreleasepool {
                let lines = (doc.page(at: i)?.string ?? "").split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
                edges.append(Array(lines.prefix(2) + lines.dropFirst(2).suffix(2)))
                clean.append(lines.last(where: { !PrintReflow.headerKey($0).isEmpty }).map(PrintReflow.endsSentence) ?? true)
            }
        }
        let outline = PDFReader.outline(doc).map { ($0.title, $0.level, $0.section) }
        let made = Plan(chapters: PrintReflow.chapters(pageCount: doc.pageCount, outline: outline, endsCleanly: clean),
                        headers: PrintReflow.headers(edges: edges))
        try JSONEncoder().encode(made).write(to: file, options: .atomic)
        plan = made
        return made
    }

    /// Writes a chapter's page, unless it's there already.
    func chapter(_ i: Int) throws -> FlowChapter {
        let plan = try prepare(), file = folder.appendingPathComponent("c\(i).json"), page = folder.appendingPathComponent(Self.fileName(i))
        if FileManager.default.fileExists(atPath: page.path), let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(FlowChapter.self, from: data) { return saved }
        let doc = try open(), range = plan.chapters[i]
        var pages: [PrintedPage] = []
        for n in range.first...range.last {
            autoreleasepool { if let p = doc.page(at: n) { pages.append(read(p, n)) } }
        }
        let made = PrintReflow.chapter(pages, headers: plan.headers)
        let language = NSLinguisticTagger.dominantLanguage(for: String(made.text.prefix(2000)))
        try PrintReflow.page(made.body, language: language).write(to: page, atomically: true, encoding: .utf8)
        try JSONEncoder().encode(made).write(to: file, options: .atomic)
        return made
    }

    /// The printed places of some words, so a highlight made in the text also shows on the original page.
    func rects(page: Int, range: Range<Int>) -> [PageRect] {
        guard let p = try? open().page(at: page), let s = p.selection(for: NSRange(range)) else { return [] }
        return s.selectionsByLine().map { PageRect($0.bounds(for: p)) }.filter { $0.width > 0.5 && $0.height > 0.5 }
    }

    func read(_ page: PDFPage, _ index: Int) -> PrintedPage {
        // Marks from other apps aren't part of the book.
        page.displaysAnnotations = false
        let box = page.bounds(for: .cropBox)
        let styled = page.attributedString, text = page.string ?? ""
        var lines: [PrintedLine] = []
        if page.rotation % 360 == 0 {
            let ns = text as NSString
            func add(_ r: NSRange) {
                let b = page.selection(for: r)?.bounds(for: page) ?? .null
                let known = !b.isNull && !b.isEmpty && b.width.isFinite && b.height.isFinite
                let last = lines.last
                var line = PrintedLine(text: ns.substring(with: r), start: r.location,
                                       x: known ? b.minX - box.minX : last?.x ?? 0, y: known ? box.maxY - b.maxY : (last.map { $0.y + $0.height * 1.2 } ?? 0),
                                       width: known ? b.width : last?.width ?? box.width / 2, height: known ? b.height : last?.height ?? 12, size: 0)
                var sizes: [Double: Int] = [:]
                if let styled, styled.length == ns.length {
                    styled.enumerateAttribute(.font, in: r) { value, part, _ in
                        guard let font = value as? UIFont else { return }
                        sizes[(Double(font.pointSize) * 2).rounded() / 2, default: 0] += part.length
                        let traits = font.fontDescriptor.symbolicTraits, name = font.fontName.lowercased()
                        let bold = traits.contains(.traitBold) || name.contains("bold") || name.contains("black") || name.contains("heavy")
                        let italic = traits.contains(.traitItalic) || name.contains("italic") || name.contains("oblique")
                        if bold || italic { line.styles.append(.init(start: part.location - r.location, length: part.length, bold: bold, italic: italic)) }
                    }
                }
                line.size = sizes.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? 0
                // Some files scale their text, so the font's own size says nothing.
                if line.size < line.height * 0.4 || line.size > line.height * 2 { line.size = (line.height * 0.85 * 2).rounded() / 2 }
                lines.append(line)
            }
            var at = 0
            while at < ns.length {
                var next = 0, end = 0
                ns.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: at, length: 0))
                defer { at = max(next, at + 1) }
                var from = at
                func blank(_ i: Int) -> Bool { UnicodeScalar(ns.character(at: i)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false }
                while from < end, blank(from) { from += 1 }
                while end > from, blank(end - 1) { end -= 1 }
                guard from < end else { continue }
                // A large first letter is a piece of its own, so the words beside it can be put in order.
                var rest = from
                if let styled, styled.length == ns.length, let big = styled.attribute(.font, at: from, effectiveRange: nil) as? UIFont {
                    var after = from + 1
                    while after < end, blank(after) { after += 1 }
                    if after < end, let next = styled.attribute(.font, at: after, effectiveRange: nil) as? UIFont, big.pointSize > next.pointSize * 1.5 { rest = after }
                }
                if rest > from { add(NSRange(location: from, length: 1)) }
                add(NSRange(location: rest, length: end - rest))
            }
        }
        var pictures: [PrintedPicture] = []
        if let (gray, w, h) = PDFReader.gray(page) {
            func share(_ l: PrintedLine) -> PictureFinder.Box {
                .init(x: l.x / box.width, y: l.y / box.height, width: l.width / box.width, height: l.height / box.height)
            }
            let found = PictureFinder.boxes(gray: gray, width: w, height: h, words: lines.map(share), characters: text.utf16.count)
            // Labels in a chart are part of its picture.
            lines.removeAll { l in found.contains { $0.holds(share(l)) } }
            for (n, b) in found.enumerated() {
                if let p = draw(page, box, b, "p\(index)-\(n).jpg", gray, w, h) { pictures.append(p) }
            }
        }
        return PrintedPage(index: index, width: box.width, height: box.height, text: text, lines: lines, pictures: pictures)
    }

    private func draw(_ page: PDFPage, _ box: CGRect, _ part: PictureFinder.Box, _ name: String, _ gray: [UInt8], _ w: Int, _ h: Int) -> PrintedPicture? {
        // A little room, so lines at the edge aren't cut.
        let whole = part.width >= 0.999
        let area = whole ? CGRect(origin: .zero, size: box.size)
            : CGRect(x: part.x * box.width, y: part.y * box.height, width: part.width * box.width, height: part.height * box.height)
                .insetBy(dx: -4, dy: -4).intersection(CGRect(origin: .zero, size: box.size))
        guard area.width > 1, area.height > 1 else { return nil }
        let scale = min(4, 1300 / max(area.width, area.height))
        let size = CGSize(width: (area.width * scale).rounded(), height: (area.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let c = context.cgContext
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: -area.minX, y: box.height - area.minY)
            c.scaleBy(x: 1, y: -1)
            page.draw(with: .cropBox, to: c)
        }
        guard (try? data.write(to: folder.appendingPathComponent(name))) != nil else { return nil }
        var light = 0, all = 0
        for y in Int(part.y * Double(h)) ..< min(h, Int((part.y + part.height) * Double(h))) {
            for x in Int(part.x * Double(w)) ..< min(w, Int((part.x + part.width) * Double(w))) {
                all += 1
                if gray[y * w + x] > 235 { light += 1 }
            }
        }
        return PrintedPicture(file: name, y: area.minY, share: whole ? 1 : min(1, area.width / (box.width * 0.72)),
                              pixelWidth: Int(size.width), pixelHeight: Int(size.height), onPaper: light * 2 > all)
    }

    // MARK: Is it worth it?

    private static func samples(_ doc: PDFDocument) -> [(characters: Int, width: Double, height: Double)] {
        // Spread over the book, without the first pages: covers and titles say little.
        (1...8).compactMap { doc.page(at: doc.pageCount * $0 / 9) }.map { p in
            let b = p.bounds(for: .cropBox), sideways = p.rotation % 180 != 0
            return (p.numberOfCharacters, sideways ? b.height : b.width, sideways ? b.width : b.height)
        }
    }

    static func hasWords(_ doc: PDFDocument?) -> Bool { doc.map { !$0.isLocked && samples($0).contains { $0.characters >= 200 } } ?? false }

    /// Whether a book should open as text the first time.
    static func suits(_ url: URL) -> Bool {
        guard let doc = PDFDocument(url: url), !doc.isLocked else { return false }
        return PrintReflow.suits(pageCount: doc.pageCount, samples: samples(doc))
    }
}

/// Reads a PDF like an EPUB: text that fits the screen at any size. Places and highlights are kept by printed
/// page, so they are the same ones the original pages use.
final class PDFTextReader: EPUBReader {
    private lazy var source = PrintText(url: library.shelf!.fileURL(book), folder: BookFiles.textFolder(bookID))
    private var plan = PrintText.Plan(chapters: [], headers: [])
    private var ready: [Int: FlowChapter] = [:]
    private var outline: [ContentsItem] = []

    override var hasText: Bool { true }
    override var repairs: Bool { false }
    override var info: EPUBInfo {
        EPUBInfo(spine: plan.chapters.indices.map(PrintText.fileName), spineSizes: plan.chapters.map { $0.last - $0.first + 1 }, toc: [], coverPath: nil)
    }

    override func prepare() async throws -> URL {
        plan = try await source.prepare()
        if let doc = PDFDocument(url: library.shelf!.fileURL(book)) { outline = PDFReader.outline(doc) }
        return BookFiles.textFolder(bookID)
    }

    override func isPrepared(_ chapter: Int) -> Bool { ready[chapter] != nil }

    override func prepare(_ chapter: Int) async throws {
        if ready[chapter] == nil { ready[chapter] = try await source.chapter(chapter) }
    }

    /// The next chapter is made while this one is read, so turning to it doesn't wait.
    override func didOpen(_ chapter: Int) {
        for near in [chapter + 1, chapter - 1] where plan.chapters.indices.contains(near) && ready[near] == nil {
            Task { try? await prepare(near) }
        }
    }

    // MARK: Places

    override func webChapter(for p: Position) -> Int { plan.chapters.firstIndex { p.section <= $0.last } ?? max(0, plan.chapters.count - 1) }

    override func inner(_ p: Position) -> Position {
        let i = webChapter(for: p)
        guard let c = ready[i] else { return Position(section: i) }
        // The top of the chapter's first page is the top of the chapter, pictures included.
        if p.section <= plan.chapters[i].first, p.fraction <= 0.02, (p.offset ?? 0) == 0 { return Position(section: i) }
        let at = p.offset.map { c.offset(page: p.section, character: $0) } ?? c.offset(page: p.section, fraction: p.fraction)
        return Position(section: i, fraction: Double(at) / Double(max(1, c.text.utf16.count)), offset: at)
    }

    override func outer(_ p: Position) -> Position {
        guard plan.chapters.indices.contains(p.section) else { return p }
        let pages = plan.chapters[p.section]
        // The end of the book counts as finished.
        if p.section == plan.chapters.count - 1, p.fraction >= 1 { return Position(section: pages.last, fraction: 1, offset: p.offset.flatMap { ready[p.section]?.spot(at: $0) }.map { $0.page == pages.last ? $0.offset : 0 }) }
        guard let at = p.offset, let s = ready[p.section]?.spot(at: at) else {
            // A screen with only a picture.
            return Position(section: pages.first + Int((p.fraction * Double(pages.last - pages.first)).rounded()))
        }
        return Position(section: s.page, fraction: s.top, offset: s.offset)
    }

    override func chapterName(at p: Position) -> String { PDFReader.chapterName(outline, p.section) ?? book.title }
    override func pageName(at p: Position) -> String { "Page \(p.section + 1) of \(book.sectionCount)" }
    override func placeLabel(_ p: Position) -> String { pageName(at: p) }
    override func nextName(after chapter: Int) -> String { plan.chapters[chapter + 1].title ?? "Page \(plan.chapters[chapter + 1].first + 1)" }

    /// Long chapters are cut into parts; count the parts still to come.
    override func screensLeft(_ left: Int, screens: Int, in chapter: Int) -> Int {
        let c = plan.chapters[chapter]
        let more = plan.chapters[(chapter + 1)...].prefix { $0.title == c.title }.reduce(0) { $0 + $1.last - $1.first + 1 }
        return left + screens * more / max(1, c.last - c.first + 1)
    }

    override func position(at share: Double) -> Position {
        Position(section: Int((Double(max(0, book.sectionCount - 1)) * share).rounded()))
    }

    override func contents() -> [ContentsItem] { outline }
    override func open(_ item: ContentsItem) { move(to: Position(section: item.section)) }

    // MARK: Search

    override func search(_ query: String) async -> [SearchHit] { await PDFReader.search(query, library.shelf!.fileURL(book), nil) }

    override func open(_ hit: SearchHit) {
        let i = webChapter(for: Position(section: hit.section))
        show(i, .later { [weak self] in
            guard let c = self?.ready[i], let page = c.pageTexts[hit.section] else { return [:] }
            let at = c.offset(page: hit.section, character: Int(hit.fraction * Double(page.utf16.count)))
            return ["match": hit.match, "matchFraction": Double(at) / Double(max(1, c.text.utf16.count))]
        })
    }

    // MARK: Highlights

    override func highlights(inChapter chapter: Int) -> [(Highlight, Range<Int>)] {
        guard let c = ready[chapter] else { return [] }
        let pages = plan.chapters[chapter]
        return book.highlights.filter { $0.section >= pages.first && $0.section <= pages.last }.compactMap { h in c.range(of: h).map { (h, $0) } }
    }

    override func save(_ range: Range<Int>, _ text: String, _ color: HighlightColor) async -> Highlight? {
        guard let c = ready[section] else { return nil }
        var made: [Highlight] = []
        for p in c.parts(range) {
            made.append(Highlight(section: p.page, quote: p.text, color: color, rects: await source.rects(page: p.page, range: p.range),
                                  start: p.range.lowerBound, end: p.range.upperBound))
        }
        guard !made.isEmpty else { return nil }
        library.update(bookID) { $0.highlights += made }
        return made.first
    }

    override func open(_ h: Highlight) {
        let i = webChapter(for: Position(section: h.section))
        show(i, .later { [weak self] in
            guard let c = self?.ready[i] else { return [:] }
            return ["offset": c.range(of: h)?.lowerBound ?? c.offset(page: h.section, fraction: 0), "fraction": 0]
        })
    }
}
