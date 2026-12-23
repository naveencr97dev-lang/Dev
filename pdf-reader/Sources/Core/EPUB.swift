import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// One line in a book's table of contents.
public struct TOCEntry: Codable, Hashable, Sendable {
    public var title: String
    /// Path from the book's root folder, with an optional "#fragment".
    public var href: String
    public var level: Int

    public init(title: String, href: String, level: Int) {
        self.title = title
        self.href = href
        self.level = level
    }

    public var path: String { String(href.split(separator: "#", maxSplits: 1).first ?? "") }
    public var fragment: String? {
        let parts = href.split(separator: "#", maxSplits: 1)
        return parts.count > 1 ? String(parts[1]) : nil
    }
}

/// What the reader needs to know about an unpacked EPUB.
public struct EPUBInfo: Codable, Hashable, Sendable {
    /// Reading order: file paths from the book's root folder.
    public var spine: [String]
    /// Size of each spine file in bytes, to turn a position into a percentage.
    public var spineSizes: [Int]
    public var toc: [TOCEntry]
    public var coverPath: String?

    public init(spine: [String], spineSizes: [Int], toc: [TOCEntry], coverPath: String?) {
        self.spine = spine
        self.spineSizes = spineSizes
        self.toc = toc
        self.coverPath = coverPath
    }

    /// Share of the book read (0...1) at `fraction` through chapter `chapter`.
    public func progress(chapter: Int, fraction: Double) -> Double {
        guard !spine.isEmpty else { return 0 }
        let sizes = spineSizes.count == spine.count ? spineSizes.map { max($0, 1) } : [Int](repeating: 1, count: spine.count)
        let total = Double(sizes.reduce(0, +))
        let c = min(max(chapter, 0), spine.count - 1)
        let before = Double(sizes[0..<c].reduce(0, +))
        return min(1, (before + Double(sizes[c]) * min(max(fraction, 0), 1)) / total)
    }

    /// The reverse of `progress`: where `share` (0...1) of the book falls.
    public func place(at share: Double) -> Position {
        guard !spine.isEmpty else { return .start }
        let s = min(max(share, 0), 1)
        for c in spine.indices {
            let from = progress(chapter: c, fraction: 0), to = progress(chapter: c, fraction: 1)
            if s < to || c == spine.count - 1 {
                return Position(section: c, fraction: to > from ? min(1, max(0, (s - from) / (to - from))) : 0)
            }
        }
        return .start
    }

    public func spineIndex(of path: String) -> Int? {
        let p = EPUBParser.normalize(path)
        return spine.firstIndex { $0 == p } ?? spine.firstIndex { $0.lowercased() == p.lowercased() }
    }

    /// The contents entry for a chapter: the last entry that starts in or before it.
    public func title(forChapter c: Int) -> String? {
        var best: String?
        for e in toc {
            guard let i = spineIndex(of: e.path) else { continue }
            if i <= c { best = e.title } else { break }
        }
        return best
    }
}

public struct EPUBBook: Sendable {
    public var title: String?
    public var author: String?
    public var info: EPUBInfo
}

public enum EPUBParser {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    /// True when the text itself is encrypted. Scrambled fonts are common in DRM-free books and are fine.
    public static func isProtected(_ zip: ZipArchive) -> Bool {
        if zip.entry("META-INF/rights.xml") != nil || zip.entry("META-INF/sinf.xml") != nil { return true }
        guard let data = try? zip.data("META-INF/encryption.xml") else { return false }
        guard let tree = XMLTree.parse(data) else { return true }
        let fontOnly: Set<String> = ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"]
        return tree.all("EncryptedData").contains { item in
            guard let method = item.first("EncryptionMethod")?.attrs["Algorithm"] else { return true }
            return !fontOnly.contains(method)
        }
    }

    public static func parse(_ zip: ZipArchive) throws -> EPUBBook {
        guard let containerData = try? zip.data("META-INF/container.xml") else {
            throw Failure(description: "This EPUB has no META-INF/container.xml.")
        }
        let container = XMLTree.parse(containerData)
        guard let opfPath = container?.first("rootfile")?.attrs["full-path"] else {
            throw Failure(description: "This EPUB doesn't say where its contents are.")
        }
        guard let opf = XMLTree.parse(try zip.data(opfPath)) else {
            throw Failure(description: "This EPUB's package file can't be read.")
        }
        let base = directory(of: opfPath)

        let title = opf.first("title")?.text.trimmed.nilIfEmpty
        let author = opf.all("creator").map(\.text.trimmed).filter { !$0.isEmpty }.joined(separator: ", ").nilIfEmpty

        struct Item { var href: String; var type: String; var props: String }
        var manifest: [String: Item] = [:]
        for item in opf.all("item") {
            guard let id = item.attrs["id"], let href = item.attrs["href"] else { continue }
            manifest[id] = Item(href: resolve(href, from: base), type: item.attrs["media-type"] ?? "",
                                props: item.attrs["properties"] ?? "")
        }

        let spineNode = opf.first("spine")
        let spine = (spineNode?.all("itemref") ?? []).compactMap { manifest[$0.attrs["idref"] ?? ""]?.href }
        guard !spine.isEmpty else { throw Failure(description: "This EPUB has no chapters.") }
        let sizes = spine.map { p in zip.entry(p)?.size ?? 1 }

        // Cover: EPUB 3 "cover-image" property, else EPUB 2 <meta name="cover">.
        var cover = manifest.values.first { $0.props.split(separator: " ").contains("cover-image") }?.href
        if cover == nil, let id = opf.all("meta").first(where: { $0.attrs["name"] == "cover" })?.attrs["content"] {
            cover = manifest[id]?.href
        }
        if let c = cover, zip.entry(c) == nil { cover = nil }

        // Contents: EPUB 3 nav document, else EPUB 2 NCX, else one line per chapter.
        var toc: [TOCEntry] = []
        if let nav = manifest.values.first(where: { $0.props.split(separator: " ").contains("nav") }),
           let data = try? zip.data(nav.href) {
            toc = navTOC(data, base: directory(of: nav.href))
        }
        if toc.isEmpty {
            let ncxID = spineNode?.attrs["toc"]
            let ncx = ncxID.flatMap { manifest[$0] } ?? manifest.values.first { $0.type == "application/x-dtbncx+xml" }
            if let ncx, let data = try? zip.data(ncx.href) {
                toc = ncxTOC(data, base: directory(of: ncx.href))
            }
        }
        if toc.isEmpty {
            toc = spine.enumerated().map { TOCEntry(title: "Section \($0.offset + 1)", href: $0.element, level: 0) }
        }

        return EPUBBook(title: title, author: author,
                        info: EPUBInfo(spine: spine, spineSizes: sizes, toc: toc, coverPath: cover))
    }

    static func navTOC(_ data: Data, base: String) -> [TOCEntry] {
        guard let root = XMLTree.parse(data) else { return [] }
        let navs = root.all("nav")
        guard let nav = navs.first(where: { ($0.attrs["epub:type"] ?? $0.attrs["type"] ?? "").contains("toc") }) ?? navs.first,
              let list = nav.first("ol") else { return [] }
        var out: [TOCEntry] = []
        func walk(_ ol: XMLTree, level: Int) {
            for li in ol.children where li.name == "li" {
                if let a = li.children.first(where: { $0.name == "a" }), let href = a.attrs["href"] {
                    let t = a.text.collapsed
                    if !t.isEmpty { out.append(TOCEntry(title: t, href: resolve(href, from: base), level: level)) }
                }
                if let sub = li.children.first(where: { $0.name == "ol" }) { walk(sub, level: level + 1) }
            }
        }
        walk(list, level: 0)
        return out
    }

    static func ncxTOC(_ data: Data, base: String) -> [TOCEntry] {
        guard let root = XMLTree.parse(data), let map = root.first("navMap") else { return [] }
        var out: [TOCEntry] = []
        func walk(_ node: XMLTree, level: Int) {
            for p in node.children where p.name == "navPoint" {
                let t = (p.first("navLabel")?.first("text")?.text ?? "").collapsed
                if let src = p.children.first(where: { $0.name == "content" })?.attrs["src"], !t.isEmpty {
                    out.append(TOCEntry(title: t, href: resolve(src, from: base), level: level))
                }
                walk(p, level: level + 1)
            }
        }
        walk(map, level: 0)
        return out
    }

    // MARK: Paths

    static func directory(of path: String) -> String {
        guard let i = path.lastIndex(of: "/") else { return "" }
        return String(path[..<i])
    }

    /// Resolves a manifest or link href against a folder, keeping any #fragment.
    public static func resolve(_ href: String, from base: String) -> String {
        let parts = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let raw = String(parts.first ?? "")
        let decoded = raw.removingPercentEncoding ?? raw
        let path = decoded.isEmpty ? "" : normalize(base.isEmpty ? decoded : base + "/" + decoded)
        return parts.count > 1 ? path + "#" + parts[1] : path
    }

    /// Removes "." and ".." segments.
    public static func normalize(_ path: String) -> String {
        var out: [Substring] = []
        for seg in path.split(separator: "/") {
            if seg == "." { continue }
            if seg == ".." { _ = out.popLast(); continue }
            out.append(seg)
        }
        return out.joined(separator: "/")
    }
}

// MARK: - Tiny XML tree

/// A minimal DOM built with XMLParser. Element names drop their namespace prefix.
final class XMLTree {
    let name: String
    var attrs: [String: String]
    var children: [XMLTree] = []
    var ownText = ""

    init(name: String, attrs: [String: String]) {
        self.name = name
        self.attrs = attrs
    }

    var text: String { ownText + children.map(\.text).joined() }

    func first(_ n: String) -> XMLTree? {
        for c in children {
            if c.name == n { return c }
            if let f = c.first(n) { return f }
        }
        return nil
    }

    func all(_ n: String) -> [XMLTree] {
        var out: [XMLTree] = []
        for c in children {
            if c.name == n { out.append(c) }
            out += c.all(n)
        }
        return out
    }

    static func parse(_ data: Data) -> XMLTree? {
        // XHTML often uses HTML entities XML doesn't know; swap the common ones first.
        var s = String(decoding: data, as: UTF8.self)
        for (k, v) in ["&nbsp;": "&#160;", "&mdash;": "&#8212;", "&ndash;": "&#8211;", "&hellip;": "&#8230;",
                       "&rsquo;": "&#8217;", "&lsquo;": "&#8216;", "&rdquo;": "&#8221;", "&ldquo;": "&#8220;",
                       "&copy;": "&#169;"] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        let builder = Builder()
        let p = XMLParser(data: Data(s.utf8))
        p.delegate = builder
        guard p.parse() else { return nil }
        return builder.root
    }

    final class Builder: NSObject, XMLParserDelegate {
        let root = XMLTree(name: "#root", attrs: [:])
        lazy var stack: [XMLTree] = [root]

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            let node = XMLTree(name: local, attrs: attributeDict)
            stack.last?.children.append(node)
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if stack.count > 1 { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard let top = stack.last else { return }
            // Keep text in document order relative to children by giving it its own node.
            let t = XMLTree(name: "#text", attrs: [:])
            t.ownText = string
            top.children.append(t)
        }
    }
}

// MARK: - Plain text and search

public enum HTMLText {
    /// Visible text of an (X)HTML chapter: no tags, scripts or styles; entities decoded; spaces collapsed.
    public static func plain(_ html: String) -> String {
        var s = html
        for tag in ["script", "style", "head"] {
            while let open = s.range(of: "<\(tag)", options: .caseInsensitive),
                  let close = s.range(of: "</\(tag)>", options: .caseInsensitive, range: open.upperBound..<s.endIndex) {
                s.removeSubrange(open.lowerBound..<close.upperBound)
            }
        }
        // Block tags become spaces; inline tags (b, i, span, a) join their text.
        let blocks: Set<String> = ["p", "div", "br", "li", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "blockquote",
                                   "section", "article", "ul", "ol", "dt", "dd", "figcaption", "hr", "pre", "table"]
        var out = ""
        out.reserveCapacity(s.count)
        var inTag = false
        var tagName = ""
        var readingName = false
        for ch in s {
            if !inTag {
                if ch == "<" { inTag = true; tagName = ""; readingName = true } else { out.append(ch) }
                continue
            }
            if ch == ">" {
                inTag = false
                if blocks.contains(tagName.lowercased()) { out.append(" ") }
                continue
            }
            if readingName {
                if ch == "/" && tagName.isEmpty { continue }
                if ch.isLetter || ch.isNumber { tagName.append(ch) } else { readingName = false }
            }
        }
        return decodeEntities(out).collapsed
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        for (k, v) in ["&nbsp;": " ", "&#160;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'",
                       "&#39;": "'", "&rsquo;": "\u{2019}", "&lsquo;": "\u{2018}", "&rdquo;": "\u{201D}", "&ldquo;": "\u{201C}",
                       "&mdash;": "\u{2014}", "&ndash;": "\u{2013}", "&hellip;": "\u{2026}"] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out
    }
}

public struct SearchHit: Hashable, Sendable {
    /// Page (PDF) or chapter (EPUB) index.
    public var section: Int
    /// The text as it appears in the book.
    public var match: String
    /// Which match in the section this is (0-based).
    public var occurrence: Int
    /// How far through the section's text the match starts (0...1).
    public var fraction: Double
    public var snippet: String
}

public enum BookSearch {
    /// Matches of `query` in one section, ignoring case and accents, with a short snippet around each.
    public static func find(_ query: String, in text: String, section: Int, limit: Int = 300) -> [SearchHit] {
        let q = query.collapsed
        guard q.count >= 2 else { return [] }
        let total = max(1, text.utf16.count)
        var hits: [SearchHit] = []
        var from = text.startIndex
        while hits.count < limit,
              let r = text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex),
              !r.isEmpty {
            let a = text.index(r.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
            let b = text.index(r.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
            let snippet = (a > text.startIndex ? "…" : "") + text[a..<b] + (b < text.endIndex ? "…" : "")
            let at = text.utf16.distance(from: text.startIndex, to: r.lowerBound)
            hits.append(SearchHit(section: section, match: String(text[r]), occurrence: hits.count,
                                  fraction: Double(at) / Double(total), snippet: String(snippet)))
            from = r.upperBound
        }
        return hits
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var nilIfEmpty: String? { isEmpty ? nil : self }
    public var collapsed: String { split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
}
