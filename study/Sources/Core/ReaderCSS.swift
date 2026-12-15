import Foundation

/// The CSS the EPUB reader injects into each chapter, built from the reader settings.
public enum ReaderCSS {
    /// Page colours for a resolved theme (never `.auto`).
    public struct Palette: Hashable, Sendable {
        public var background: String
        public var text: String
        public var secondary: String
        public var link: String
        public var isDark: Bool
    }

    public static func palette(_ t: ReaderSettings.Theme, systemDark: Bool) -> Palette {
        switch t {
        case .auto: return palette(systemDark ? .dark : .light, systemDark: systemDark)
        case .light: return Palette(background: "#FFFFFF", text: "#1C1C1E", secondary: "#6C6C70", link: "#3634A3", isDark: false)
        case .sepia: return Palette(background: "#F8F1E3", text: "#4B3B2A", secondary: "#8A7660", link: "#8A4B12", isDark: false)
        case .gray: return Palette(background: "#4A4A4E", text: "#EDEDF0", secondary: "#B8B8BE", link: "#C9C8FF", isDark: true)
        case .dark: return Palette(background: "#000000", text: "#DADADF", secondary: "#8E8E93", link: "#A5A4FF", isDark: true)
        }
    }

    static func highlightColor(_ c: HighlightColor, dark: Bool) -> String {
        switch c {
        case .yellow: return dark ? "rgba(255, 214, 10, 0.38)" : "rgba(255, 214, 10, 0.45)"
        case .green: return dark ? "rgba(48, 209, 88, 0.35)" : "rgba(52, 199, 89, 0.35)"
        case .blue: return dark ? "rgba(10, 132, 255, 0.40)" : "rgba(0, 122, 255, 0.28)"
        case .pink: return dark ? "rgba(255, 55, 95, 0.40)" : "rgba(255, 45, 85, 0.28)"
        case .purple: return dark ? "rgba(191, 90, 242, 0.40)" : "rgba(175, 82, 222, 0.28)"
        }
    }

    public static func css(_ s: ReaderSettings, systemDark: Bool) -> String {
        let p = palette(s.theme, systemDark: systemDark)
        let lineHeight: String
        switch s.spacing {
        case .compact: lineHeight = "1.3"
        case .normal: lineHeight = "1.55"
        case .relaxed: lineHeight = "1.85"
        }
        let side: Int
        switch s.margins {
        case .narrow: side = 14
        case .normal: side = 24
        case .wide: side = 40
        }
        let family: String?
        switch s.font {
        case .original: family = nil
        case .serif: family = "ui-serif, \"New York\", Georgia, serif"
        case .sans: family = "-apple-system, system-ui, \"Helvetica Neue\", sans-serif"
        case .rounded: family = "ui-rounded, \"SF Pro Rounded\", -apple-system, sans-serif"
        }
        var css = """
        html { background: \(p.background) !important; font-size: \(s.fontSize)% !important; -webkit-text-size-adjust: none !important; }
        body { background: \(p.background) !important; color: \(p.text) !important; margin: 0 !important;
          padding: 20px \(side)px 96px \(side)px !important; line-height: \(lineHeight) !important;
          overflow-wrap: break-word; -webkit-hyphens: auto; hyphens: auto; max-width: none !important; }
        body * { color: inherit !important; background-color: transparent !important; border-color: \(p.secondary) !important; }
        p, li, blockquote, dd { line-height: \(lineHeight) !important; }
        a, a * { color: \(p.link) !important; text-decoration: none !important; }
        img, svg, video, image { max-width: 100% !important; height: auto !important; }
        pre, code { white-space: pre-wrap !important; }
        ::selection { background: rgba(94, 92, 230, 0.35); }
        mark.recall-find { background-color: rgba(255, 159, 10, 0.6) !important; border-radius: 3px; }
        .recall-next { margin: 48px 0 8px; text-align: center; }
        .recall-next button { font: 600 16px -apple-system, system-ui, sans-serif; color: \(p.link) !important;
          background: transparent !important; border: 1px solid \(p.secondary) !important; border-radius: 10px; padding: 12px 20px; }

        """
        for c in HighlightColor.allCases {
            css += "mark.recall-hl.recall-\(c.rawValue) { background-color: \(highlightColor(c, dark: p.isDark)) !important; color: inherit !important; border-radius: 2px; }\n"
        }
        if let family {
            css += "body, body p, body div, body span, body li, body blockquote, body td, body h1, body h2, body h3, body h4, body h5, body h6 { font-family: \(family) !important; }\n"
        }
        if s.justify {
            css += "p { text-align: justify !important; }\n"
        }
        return css
    }
}
