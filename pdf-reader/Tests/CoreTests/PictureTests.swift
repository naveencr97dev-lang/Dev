import XCTest
@testable import FolioCore

final class PictureTests: XCTestCase {
    private typealias Box = PictureFinder.Box

    /// A white page of 200 × 300 with some black areas.
    private func page(_ areas: [Box]) -> [UInt8] {
        var g = [UInt8](repeating: 255, count: 200 * 300)
        for a in areas {
            for y in Int(a.y * 300)..<Int((a.y + a.height) * 300) { for x in Int(a.x * 200)..<Int((a.x + a.width) * 200) { g[y * 200 + x] = 0 } }
        }
        return g
    }
    private func find(_ areas: [Box], words: [Box] = [], characters: Int = 1500) -> [Box] {
        PictureFinder.boxes(gray: page(areas), width: 200, height: 300, words: words, characters: characters)
    }

    func testFindsPicturesButNotWords() throws {
        let words = Box(x: 0.1, y: 0.1, width: 0.8, height: 0.2), chart = Box(x: 0.2, y: 0.5, width: 0.5, height: 0.2)
        XCTAssertEqual(find([words], words: [words]), [])
        let b = try XCTUnwrap(find([words, chart], words: [words]).first)
        XCTAssertEqual(b.x, 0.2, accuracy: 0.02)
        XCTAssertEqual(b.y, 0.5, accuracy: 0.02)
        XCTAssertEqual(b.height, 0.2, accuracy: 0.02)
        XCTAssertTrue(b.holds(Box(x: 0.3, y: 0.6, width: 0.1, height: 0.02)), "a label in the chart")
        XCTAssertEqual(find([Box(x: 0.1, y: 0.5, width: 0.8, height: 0.01)]), [], "a line across the page")
    }

    func testCoversAreWholePages() {
        let cover = Box(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
        XCTAssertEqual(find([cover], characters: 20), [Box(x: 0, y: 0, width: 1, height: 1)])
        XCTAssertEqual(find([cover], characters: 2000), [], "decoration behind the words")
        XCTAssertEqual(find([]), [])
    }
}
