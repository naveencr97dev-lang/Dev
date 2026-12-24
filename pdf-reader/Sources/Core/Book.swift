import Foundation

public enum BookFormat: String, Codable, Sendable { case pdf, epub }

/// A place in a book. `section` is the page (PDF) or chapter (EPUB) index.
public struct Position: Codable, Hashable, Sendable {
    public var section: Int
    /// How far down the page or through the chapter, 0...1.
    public var fraction: Double
    /// Character offset in the text of the chapter (EPUB) or page (PDF read as text). Survives font and size changes.
    public var offset: Int?
    /// PDF: zoom relative to fit-width, when zoomed in.
    public var zoom: Double?
    /// PDF: left edge as a share of the page width, when zoomed in.
    public var x: Double?

    public init(section: Int, fraction: Double = 0, offset: Int? = nil, zoom: Double? = nil, x: Double? = nil) {
        self.section = section
        self.fraction = fraction
        self.offset = offset
        self.zoom = zoom
        self.x = x
    }

    public static let start = Position(section: 0)
}

public enum HighlightColor: String, Codable, CaseIterable, Sendable { case yellow, green, blue, pink, purple }

/// A rectangle in PDF page coordinates.
public struct PageRect: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct Highlight: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var section: Int
    public var quote: String
    public var note = ""
    public var color: HighlightColor
    /// PDF: one rectangle per line of text.
    public var rects: [PageRect]?
    /// Character range in the text of the chapter (EPUB) or page (PDF).
    public var start: Int?
    public var end: Int?
    public var created: Date
    public var modified: Date

    public init(section: Int, quote: String, color: HighlightColor, rects: [PageRect]? = nil,
                start: Int? = nil, end: Int? = nil, now: Date = Date()) {
        self.section = section
        self.quote = quote
        self.color = color
        self.rects = rects
        self.start = start
        self.end = end
        created = now
        modified = now
    }

    /// Reading order inside a section.
    var sortKey: Double {
        // Rectangles first: older PDF highlights have nothing else.
        if let top = rects?.map({ $0.y + $0.height }).max() { return -top }
        if let start { return Double(start) }
        return 0
    }
}

public struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var position: Position
    public var label: String
    public var created: Date

    public init(position: Position, label: String, now: Date = Date()) {
        self.position = position
        self.label = label
        created = now
    }
}

/// Everything known about one book. Saved as `book.json` in the book's own folder.
public struct Book: Codable, Identifiable, Hashable, Sendable {
    /// Raise this when the format changes, and add a step to `BookFile.migrate`.
    public static let currentSchema = 1

    public var schema = Book.currentSchema
    public var id: UUID
    public var format: BookFormat
    public var title: String
    public var author: String?
    public var originalName: String
    public var fileHash: String
    public var added: Date
    public var lastOpened: Date?
    public var finished: Date?
    public var deleted: Date?
    public var collections: [String]
    public var sectionCount: Int
    public var position: Position
    public var bookmarks: [Bookmark]
    public var highlights: [Highlight]
    /// Bookmarks and highlights that were removed, so merging a backup doesn't bring them back.
    public var removed: Set<UUID>
    public var trimMargins: Bool
    /// EPUB: join lines and hide page headers in books converted badly from print.
    public var repairText: Bool
    /// PDF: read as flowing text instead of the printed pages. Not decided until the book is first opened.
    public var asText: Bool?
    public var epub: EPUBInfo?
    /// When title, author, collections or finished last changed.
    public var detailsModified: Date

    public init(id: UUID = UUID(), format: BookFormat, title: String, author: String? = nil, originalName: String,
                fileHash: String, sectionCount: Int, epub: EPUBInfo? = nil, now: Date = Date()) {
        self.id = id
        self.format = format
        self.title = title
        self.author = author
        self.originalName = originalName
        self.fileHash = fileHash
        self.sectionCount = sectionCount
        self.epub = epub
        added = now
        detailsModified = now
        collections = []
        position = .start
        bookmarks = []
        highlights = []
        removed = []
        trimMargins = false
        repairText = true
    }

    // Fields added in later versions must use decodeIfPresent here, so older files still open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decode(Int.self, forKey: .schema)
        id = try c.decode(UUID.self, forKey: .id)
        format = try c.decode(BookFormat.self, forKey: .format)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        originalName = try c.decodeIfPresent(String.self, forKey: .originalName) ?? ""
        fileHash = try c.decodeIfPresent(String.self, forKey: .fileHash) ?? ""
        added = try c.decode(Date.self, forKey: .added)
        lastOpened = try c.decodeIfPresent(Date.self, forKey: .lastOpened)
        finished = try c.decodeIfPresent(Date.self, forKey: .finished)
        deleted = try c.decodeIfPresent(Date.self, forKey: .deleted)
        collections = try c.decodeIfPresent([String].self, forKey: .collections) ?? []
        sectionCount = try c.decodeIfPresent(Int.self, forKey: .sectionCount) ?? 1
        position = try c.decodeIfPresent(Position.self, forKey: .position) ?? .start
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        highlights = try c.decodeIfPresent([Highlight].self, forKey: .highlights) ?? []
        removed = try c.decodeIfPresent(Set<UUID>.self, forKey: .removed) ?? []
        trimMargins = try c.decodeIfPresent(Bool.self, forKey: .trimMargins) ?? false
        repairText = try c.decodeIfPresent(Bool.self, forKey: .repairText) ?? true
        asText = try c.decodeIfPresent(Bool.self, forKey: .asText)
        epub = try c.decodeIfPresent(EPUBInfo.self, forKey: .epub)
        detailsModified = try c.decodeIfPresent(Date.self, forKey: .detailsModified) ?? added
    }

    /// Share of the book read, 0...1.
    public var progress: Double {
        if finished != nil { return 1 }
        guard lastOpened != nil else { return 0 }
        return share(of: position)
    }

    /// How far into the book a place is, 0...1.
    public func share(of p: Position) -> Double {
        if let epub { return epub.progress(chapter: p.section, fraction: p.fraction) }
        guard sectionCount > 1 else { return p.fraction }
        return min(1, max(0, Double(p.section) / Double(sectionCount - 1)))
    }

    public func highlights(in section: Int) -> [Highlight] { highlights.filter { $0.section == section } }

    public var sortedHighlights: [Highlight] {
        highlights.sorted { ($0.section, $0.sortKey, $0.created) < ($1.section, $1.sortKey, $1.created) }
    }

    public var sortedBookmarks: [Bookmark] {
        bookmarks.sorted { ($0.position.section, $0.position.fraction) < ($1.position.section, $1.position.fraction) }
    }

    public mutating func removeHighlight(_ id: UUID) {
        highlights.removeAll { $0.id == id }
        removed.insert(id)
    }

    public mutating func removeBookmark(_ id: UUID) {
        bookmarks.removeAll { $0.id == id }
        removed.insert(id)
    }

    /// Name of a page or chapter for lists.
    public func sectionName(_ section: Int) -> String {
        if let epub { return epub.title(forChapter: section) ?? "Section \(section + 1)" }
        return "Page \(section + 1)"
    }

    /// Combines two copies of the same book, for example the phone's and a backup's. Nothing is lost:
    /// marks from both are kept unless one side removed them, and the newest edit wins.
    public func merged(with other: Book) -> Book {
        var out = self
        if other.detailsModified > detailsModified {
            out.title = other.title
            out.author = other.author
            out.collections = other.collections
            out.finished = other.finished
            out.detailsModified = other.detailsModified
        }
        if (other.lastOpened ?? .distantPast) > (lastOpened ?? .distantPast) {
            out.position = other.position
            out.lastOpened = other.lastOpened
            out.trimMargins = other.trimMargins
            out.repairText = other.repairText
            out.asText = other.asText ?? asText
        }
        out.removed = removed.union(other.removed)
        var marks = Dictionary(highlights.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for h in other.highlights where (marks[h.id]?.modified ?? .distantPast) < h.modified { marks[h.id] = h }
        out.highlights = marks.values.filter { !out.removed.contains($0.id) }.sorted { $0.created < $1.created }
        var places = Dictionary(bookmarks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for b in other.bookmarks where places[b.id] == nil { places[b.id] = b }
        out.bookmarks = places.values.filter { !out.removed.contains($0.id) }.sorted { $0.created < $1.created }
        return out
    }

    /// All highlights and notes as Markdown, for sharing or keeping elsewhere.
    public func notebookMarkdown() -> String {
        var out = "# \(title)\n"
        if let author { out += "\n\(author)\n" }
        var last: Int?
        for h in sortedHighlights {
            if h.section != last {
                out += "\n## \(sectionName(h.section))\n"
                last = h.section
            }
            out += "\n> \(h.quote.collapsed)\n"
            if !h.note.trimmed.isEmpty { out += "\n\(h.note.trimmed)\n" }
        }
        return out
    }
}
