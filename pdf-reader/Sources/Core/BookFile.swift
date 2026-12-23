import Foundation

/// Reads and writes `book.json`.
public enum BookFile {
    public enum LoadError: Error, Equatable { case newerVersion(Int) }

    public static func encode(_ book: Book) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try e.encode(book)
    }

    public static func decode(_ data: Data) throws -> Book {
        struct Header: Decodable { var schema: Int }
        let schema = try JSONDecoder().decode(Header.self, from: data).schema
        guard schema <= Book.currentSchema else { throw LoadError.newerVersion(schema) }
        return try JSONDecoder().decode(Book.self, from: migrate(data, from: schema))
    }

    /// Upgrades older files one version at a time. Version 1 is the first, so there is nothing to do yet.
    static func migrate(_ data: Data, from schema: Int) throws -> Data { data }
}

/// How books look and turn while reading. Shared by every book.
public struct ReaderSettings: Codable, Hashable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable { case auto, light, sepia, gray, dark }
    public enum FontFace: String, Codable, CaseIterable, Sendable { case original, serif, sans, rounded }
    public enum Spacing: String, Codable, CaseIterable, Sendable { case compact, normal, relaxed }
    public enum Margins: String, Codable, CaseIterable, Sendable { case narrow, normal, wide }

    public static let fontSizes = 70...250

    public var theme = Theme.auto
    public var fontSize = 110
    public var font = FontFace.original
    public var spacing = Spacing.normal
    public var margins = Margins.normal
    public var justify = false
    /// Turn pages sideways instead of scrolling.
    public var pagedEPUB = true
    public var pagedPDF = false
    public var highlightColor = HighlightColor.yellow
    public var keepAwake = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReaderSettings()
        // An unknown value falls back to its default instead of discarding every setting.
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        theme = get(.theme, d.theme)
        fontSize = min(max(get(.fontSize, d.fontSize), Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        font = get(.font, d.font)
        spacing = get(.spacing, d.spacing)
        margins = get(.margins, d.margins)
        justify = get(.justify, d.justify)
        pagedEPUB = get(.pagedEPUB, d.pagedEPUB)
        pagedPDF = get(.pagedPDF, d.pagedPDF)
        highlightColor = get(.highlightColor, d.highlightColor)
        keepAwake = get(.keepAwake, d.keepAwake)
    }
}
