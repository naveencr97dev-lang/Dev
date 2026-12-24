import XCTest
@testable import FolioCore

final class CSSTests: XCTestCase {
    /// Also writes the styles for tools/reader_test.js when FOLIO_CSS_DIR is set.
    func testEverySettingProducesStyles() throws {
        var s = ReaderSettings()
        let paged = ReaderCSS.css(s, systemDark: false)
        s.pagedEPUB = false
        let scroll = ReaderCSS.css(s, systemDark: true)
        s.pagedEPUB = true
        s.fontSize = 180
        s.margins = .wide
        s.font = .serif
        let big = ReaderCSS.css(s, systemDark: false)
        let dark = ReaderCSS.css(ReaderSettings(), systemDark: true)
        XCTAssertTrue(paged.contains("column-width"))
        XCTAssertFalse(scroll.contains("column-width"))
        XCTAssertTrue(scroll.contains("#111111"), "auto follows the system's dark mode")
        XCTAssertEqual(Set([paged, scroll, big]).count, 3)
        if let dir = ProcessInfo.processInfo.environment["FOLIO_CSS_DIR"] {
            for (name, css) in ["paged": paged, "scroll": scroll, "big": big, "dark": dark] {
                try css.write(toFile: "\(dir)/\(name).css", atomically: true, encoding: .utf8)
            }
        }
    }
}
