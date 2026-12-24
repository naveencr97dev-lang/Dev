import Foundation

/// Finds pictures and charts on a printed page: whatever ink is left once the words are taken away.
public enum PictureFinder {
    /// Shares of the page, from its top left corner.
    public struct Box: Hashable, Sendable {
        public var x, y, width, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
        public func holds(_ b: Box) -> Bool {
            let mx = b.x + b.width / 2, my = b.y + b.height / 2
            return mx >= x && mx <= x + width && my >= y && my <= y + height
        }
    }

    public static func boxes(gray: [UInt8], width w: Int, height h: Int, words: [Box], characters: Int) -> [Box] {
        guard w > 8, h > 8, gray.count >= w * h else { return [] }
        var counts = [Int](repeating: 0, count: 256)
        for v in gray { counts[Int(v)] += 1 }
        let paper = counts.indices.max { counts[$0] < counts[$1] }!
        var ink = gray.map { abs(Int($0) - paper) > 28 }
        for b in words {
            let x0 = max(0, Int(b.x * Double(w)) - 2), x1 = min(w, Int((b.x + b.width) * Double(w)) + 3)
            let y0 = max(0, Int(b.y * Double(h)) - 2), y1 = min(h, Int((b.y + b.height) * Double(h)) + 3)
            guard x0 < x1, y0 < y1 else { continue }
            for y in y0..<y1 { for x in x0..<x1 { ink[y * w + x] = false } }
        }
        var bands: [(top: Int, bottom: Int, left: Int, right: Int)] = []
        for y in 0..<h {
            let row = ink[y * w ..< y * w + w]
            guard let a = row.firstIndex(of: true), let b = row.lastIndex(of: true) else { continue }
            let left = a - y * w, right = b - y * w
            if let last = bands.last, y - last.bottom <= max(2, h * 3 / 100) {
                bands[bands.count - 1] = (last.top, y, min(last.left, left), max(last.right, right))
            } else { bands.append((y, y, left, right)) }
        }
        let found = bands.filter { $0.bottom - $0.top >= h * 45 / 1000 && $0.right - $0.left >= w * 8 / 100 }.map {
            Box(x: Double($0.left) / Double(w), y: Double($0.top) / Double(h),
                width: Double($0.right - $0.left + 1) / Double(w), height: Double($0.bottom - $0.top + 1) / Double(h))
        }.filter { box in
            // A frame or tint around text isn't a picture.
            let covered = words.filter(box.holds).map { $0.width * $0.height }.reduce(0, +)
            return covered < box.width * box.height * 0.25
        }
        if found.contains(where: { $0.width * $0.height > 0.55 }) {
            // A cover or scan. Behind a full page of words it's only decoration.
            return characters < 600 ? [Box(x: 0, y: 0, width: 1, height: 1)] : []
        }
        return found
    }
}
