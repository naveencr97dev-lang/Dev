import Foundation

/// The styles the EPUB reader puts on each chapter.
public enum ReaderCSS {
    public struct Palette: Hashable, Sendable {
        public var background, text, secondary, link: String
        public var isDark: Bool
    }

    public static func palette(_ t: ReaderSettings.Theme, systemDark: Bool) -> Palette {
        switch t {
        case .auto: return palette(systemDark ? .dark : .light, systemDark: systemDark)
        case .light: return Palette(background: "#FFFFFF", text: "#1C1C1E", secondary: "#6C6C70", link: "#0B57D0", isDark: false)
        case .sepia: return Palette(background: "#F8F1E3", text: "#4B3B2A", secondary: "#8A7660", link: "#8A4B12", isDark: false)
        case .gray: return Palette(background: "#4A4A4E", text: "#EDEDF0", secondary: "#B8B8BE", link: "#A8C7FA", isDark: true)
        case .dark: return Palette(background: "#000000", text: "#DADADF", secondary: "#8E8E93", link: "#8AB4F8", isDark: true)
        }
    }

    static func color(_ c: HighlightColor, dark: Bool) -> String {
        switch c {
        case .yellow: return dark ? "rgba(255, 214, 10, 0.38)" : "rgba(255, 214, 10, 0.45)"
        case .green: return dark ? "rgba(48, 209, 88, 0.35)" : "rgba(52, 199, 89, 0.35)"
        case .blue: return dark ? "rgba(10, 132, 255, 0.40)" : "rgba(0, 122, 255, 0.28)"
        case .pink: return dark ? "rgba(255, 55, 95, 0.40)" : "rgba(255, 45, 85, 0.28)"
        case .purple: return dark ? "rgba(191, 90, 242, 0.40)" : "rgba(175, 82, 222, 0.28)"
        }
    }

    public static func sideMargin(_ m: ReaderSettings.Margins) -> Int {
        switch m {
        case .narrow: return 14
        case .normal: return 24
        case .wide: return 44
        }
    }

    public static func css(_ s: ReaderSettings, systemDark: Bool) -> String {
        let p = palette(s.theme, systemDark: systemDark)
        let line = [.compact: "1.3", .normal: "1.55", .relaxed: "1.85"][s.spacing] ?? "1.55"
        let side = sideMargin(s.margins)
        var css = """
        html { background: \(p.background) !important; font-size: \(s.fontSize)% !important; margin: 0 !important; padding: 0 !important;
          -webkit-text-size-adjust: none !important; }
        body { background: \(p.background) !important; color: \(p.text) !important; margin: 0 !important; max-width: none !important;
          line-height: \(line) !important; overflow-wrap: break-word; -webkit-hyphens: auto; hyphens: auto; box-sizing: border-box !important; }
        body * { color: inherit !important; background-color: transparent !important; border-color: \(p.secondary) !important; }
        p, li, blockquote, dd { line-height: \(line) !important; }
        a[href], a[href] * { color: \(p.link) !important; }
        img, svg, video, image { max-width: 100% !important; }
        pre, code { white-space: pre-wrap !important; }
        .folio-gone { display: none !important; }
        .folio-p { margin: 0 0 0.9em !important; line-height: \(line) !important; }
        .folio-p > .folio-line { display: inline !important; margin: 0 !important; padding: 0 !important; text-indent: 0 !important; }
        mark.folio-find { background-color: rgba(255, 159, 10, 0.6) !important; }
        .folio-next { margin: 48px 0 8px !important; text-align: center !important; }
        .folio-next button { font: 600 16px -apple-system, system-ui, sans-serif !important; color: \(p.link) !important;
          background: transparent !important; border: 1px solid \(p.secondary) !important; border-radius: 10px; padding: 12px 20px; }

        """
        if s.pagedEPUB {
            // Each column is one screen: the gap between columns is the right margin of one page plus the left of the next.
            css += """
            html { height: 100vh !important; overflow-y: hidden !important; }
            body { position: relative !important; width: 100vw !important; height: 100vh !important; padding: 16px \(side)px !important;
              column-width: calc(100vw - \(2 * side)px) !important; column-gap: \(2 * side)px !important; column-fill: auto !important; }
            img, svg, video, image { max-height: calc(100vh - 40px) !important; object-fit: contain; break-inside: avoid; }
            h1, h2, h3, h4 { break-after: avoid; }
            #folio-end { position: absolute !important; top: 0; width: 1px; height: 1px; }
            .folio-next { display: none !important; }

            """
        } else {
            css += "body { padding: 16px \(side)px 72px !important; }\nimg, svg, video, image { height: auto !important; }\n"
        }
        for c in HighlightColor.allCases {
            css += "mark.folio-hl.folio-\(c.rawValue) { background-color: \(color(c, dark: p.isDark)) !important; color: inherit !important; }\n"
        }
        let family: String?
        switch s.font {
        case .original: family = nil
        case .serif: family = "ui-serif, \"New York\", Georgia, serif"
        case .sans: family = "-apple-system, system-ui, \"Helvetica Neue\", sans-serif"
        case .rounded: family = "ui-rounded, \"SF Pro Rounded\", -apple-system, sans-serif"
        }
        if let family {
            css += "body, body :not(pre):not(code):not(kbd):not(samp) { font-family: \(family) !important; }\n"
        }
        if s.justify { css += "p, .folio-p { text-align: justify !important; }\n" }
        return css
    }
}
