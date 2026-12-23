import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Works out what a file really is and whether it can be read, whatever its name says.
public enum BookSniffer {
    public static func format(of url: URL) throws -> BookFormat {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 1024) ?? Data()
        guard !head.isEmpty else { throw Shelf.Failure("This file is empty.") }
        // Some PDFs have a few stray bytes before the header.
        if head.range(of: Data("%PDF-".utf8)) != nil { return .pdf }
        if head.starts(with: [0x50, 0x4B]) {
            let zip = try? ZipArchive(url: url)
            if zip?.entry("META-INF/container.xml") != nil { return .epub }
            throw Shelf.Failure("This is a ZIP file, not a book. Open it in Files first, then add the book inside.")
        }
        let text = String(decoding: head, as: UTF8.self).lowercased()
        if text.contains("<html") || text.contains("<!doctype html") {
            throw Shelf.Failure("This link opens a web page, not a book file. Open the page in Safari, download the book, then share it here.")
        }
        throw Shelf.Failure("Only PDF and EPUB books can be added.")
    }

    /// Identifies a file by its contents, to spot books that are already in the library.
    public static func hash(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        #if canImport(CryptoKit)
        var sha = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { sha.update(data: chunk) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        // Linux tests only.
        var h: UInt64 = 0xcbf29ce484222325
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            for b in chunk { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        }
        return String(h, radix: 16)
        #endif
    }

    /// Turns what someone pasted into a download address. Plain http is upgraded, as iOS blocks it.
    public static func downloadURL(from text: String) -> URL? {
        var s = text.trimmed
        guard !s.isEmpty, !s.contains(where: \.isWhitespace) else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard var parts = URLComponents(string: s), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = parts.host, host.contains(".") else { return nil }
        parts.scheme = "https"
        return parts.url
    }

    /// A readable title from a file name: "the_great-gatsby.pdf" becomes "the great-gatsby".
    public static func title(fromFileName name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let t = (base.removingPercentEncoding ?? base).replacingOccurrences(of: "_", with: " ").collapsed
        return t.isEmpty ? "Untitled" : t
    }

    /// PDF titles are often junk left by the program that made them.
    public static func usefulTitle(_ title: String?) -> String? {
        guard let t = title?.collapsed, t.count > 1 else { return nil }
        let low = t.lowercased()
        let junk = ["untitled", "microsoft word", "document1", "title", "unknown"]
        if junk.contains(where: { low == $0 || low.hasPrefix("microsoft word -") }) { return nil }
        if [".doc", ".docx", ".indd", ".pdf", ".tex", ".dvi", ".qxd", ".rtf"].contains(where: low.hasSuffix) { return nil }
        return t
    }
}

/// Finds the blank margins of a PDF page.
public enum MarginTrim {
    /// Share of the page to hide on each side, 0...1.
    public struct Insets: Hashable, Sendable {
        public var left, top, right, bottom: Double
        public init(left: Double, top: Double, right: Double, bottom: Double) {
            self.left = left; self.top = top; self.right = right; self.bottom = bottom
        }
        public static let none = Insets(left: 0, top: 0, right: 0, bottom: 0)
    }

    /// Margins of one page from its grayscale pixels (top row first). Nil if the page is blank.
    public static func insets(gray: [UInt8], width: Int, height: Int) -> Insets? {
        guard width > 4, height > 4, gray.count >= width * height else { return nil }
        let paper = [gray[0], gray[width - 1], gray[(height - 1) * width], gray[height * width - 1]].sorted()[2]
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where abs(Int(gray[y * width + x]) - Int(paper)) > 40 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return Insets(left: Double(minX) / Double(width), top: Double(minY) / Double(height),
                      right: Double(width - 1 - maxX) / Double(width), bottom: Double(height - 1 - maxY) / Double(height))
    }

    /// Margins that are safe for every sampled page, with a little room left around the text.
    public static func combine(_ pages: [Insets], keep: Double = 0.015) -> Insets {
        guard !pages.isEmpty else { return .none }
        func side(_ k: KeyPath<Insets, Double>) -> Double { min(0.4, max(0, (pages.map { $0[keyPath: k] }.min() ?? 0) - keep)) }
        return Insets(left: side(\.left), top: side(\.top), right: side(\.right), bottom: side(\.bottom))
    }
}

public enum LibrarySort: String, CaseIterable, Codable, Sendable {
    case recent, title, author, added

    public func sorted(_ books: [Book]) -> [Book] {
        func text(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
        switch self {
        case .recent: return books.sorted { ($0.lastOpened ?? $0.added) > ($1.lastOpened ?? $1.added) }
        case .title: return books.sorted { text($0.title, $1.title) }
        case .author: return books.sorted { ($0.author ?? "\u{FFFF}", $0.title) < ($1.author ?? "\u{FFFF}", $1.title) }
        case .added: return books.sorted { $0.added > $1.added }
        }
    }
}
