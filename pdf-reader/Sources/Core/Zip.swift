import Foundation

/// Raw DEFLATE decoder (RFC 1951), pure Swift so it runs and tests anywhere.
public enum Inflate {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    struct Bits {
        let d: [UInt8]
        var pos = 0
        var buf: UInt32 = 0
        var count = 0

        mutating func read(_ n: Int) throws -> Int {
            while count < n {
                guard pos < d.count else { throw Failure(description: "unexpected end of data") }
                buf |= UInt32(d[pos]) << UInt32(count)
                pos += 1
                count += 8
            }
            let v = Int(buf & ((1 << UInt32(n)) - 1))
            buf >>= UInt32(n)
            count -= n
            return v
        }

        /// Drops the rest of the current byte (only ever < 8 bits are buffered).
        mutating func align() { buf = 0; count = 0 }
    }

    /// Canonical Huffman table, decoded one bit at a time (as in zlib's "puff").
    struct Huffman {
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(lengths: [Int]) throws {
            for l in lengths { counts[l] += 1 }
            counts[0] = 0
            var offs = [Int](repeating: 0, count: 16)
            for l in 1..<15 { offs[l + 1] = offs[l] + counts[l] }
            symbols = [Int](repeating: 0, count: lengths.count)
            for (sym, l) in lengths.enumerated() where l != 0 {
                symbols[offs[l]] = sym
                offs[l] += 1
            }
        }

        func decode(_ b: inout Bits) throws -> Int {
            var code = 0, first = 0, index = 0
            for len in 1...15 {
                code |= try b.read(1)
                let count = counts[len]
                if code - count < first { return symbols[index + (code - first)] }
                index += count
                first += count
                first <<= 1
                code <<= 1
            }
            throw Failure(description: "bad Huffman code")
        }
    }

    static let lenBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    static let lenExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
                           2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    static let fixed: (Huffman, Huffman) = {
        var l = [Int](repeating: 8, count: 288)
        for i in 144..<256 { l[i] = 9 }
        for i in 256..<280 { l[i] = 7 }
        return (try! Huffman(lengths: l), try! Huffman(lengths: [Int](repeating: 5, count: 30)))
    }()

    public static func inflate(_ input: [UInt8], sizeHint: Int = 0) throws -> [UInt8] {
        var b = Bits(d: input)
        var out = [UInt8]()
        out.reserveCapacity(sizeHint)
        var last = 0
        repeat {
            last = try b.read(1)
            switch try b.read(2) {
            case 0:
                b.align()
                guard b.pos + 4 <= input.count else { throw Failure(description: "bad stored block") }
                let len = Int(input[b.pos]) | Int(input[b.pos + 1]) << 8
                let nlen = Int(input[b.pos + 2]) | Int(input[b.pos + 3]) << 8
                guard len == (~nlen & 0xFFFF), b.pos + 4 + len <= input.count else { throw Failure(description: "bad stored length") }
                out.append(contentsOf: input[(b.pos + 4)..<(b.pos + 4 + len)])
                b.pos += 4 + len
            case 1:
                try codes(&b, &out, fixed.0, fixed.1)
            case 2:
                let (lit, dist) = try dynamicTables(&b)
                try codes(&b, &out, lit, dist)
            default:
                throw Failure(description: "bad block type")
            }
        } while last == 0
        return out
    }

    static func dynamicTables(_ b: inout Bits) throws -> (Huffman, Huffman) {
        let nlen = try b.read(5) + 257, ndist = try b.read(5) + 1, ncode = try b.read(4) + 4
        guard nlen <= 286, ndist <= 30 else { throw Failure(description: "bad table sizes") }
        var cl = [Int](repeating: 0, count: 19)
        for i in 0..<ncode { cl[order[i]] = try b.read(3) }
        let clh = try Huffman(lengths: cl)
        var lengths = [Int]()
        while lengths.count < nlen + ndist {
            let sym = try clh.decode(&b)
            switch sym {
            case 0..<16: lengths.append(sym)
            case 16:
                guard let prev = lengths.last else { throw Failure(description: "repeat with no length") }
                lengths += [Int](repeating: prev, count: 3 + (try b.read(2)))
            case 17: lengths += [Int](repeating: 0, count: 3 + (try b.read(3)))
            default: lengths += [Int](repeating: 0, count: 11 + (try b.read(7)))
            }
        }
        guard lengths.count == nlen + ndist else { throw Failure(description: "too many lengths") }
        return (try Huffman(lengths: Array(lengths[0..<nlen])), try Huffman(lengths: Array(lengths[nlen...])))
    }

    static func codes(_ b: inout Bits, _ out: inout [UInt8], _ lit: Huffman, _ dist: Huffman) throws {
        while true {
            let sym = try lit.decode(&b)
            if sym < 256 {
                out.append(UInt8(sym))
            } else if sym == 256 {
                return
            } else {
                let li = sym - 257
                guard li < 29 else { throw Failure(description: "bad length symbol") }
                let len = lenBase[li] + (try b.read(lenExtra[li]))
                let di = try dist.decode(&b)
                guard di < 30 else { throw Failure(description: "bad distance symbol") }
                let d = distBase[di] + (try b.read(distExtra[di]))
                guard d <= out.count else { throw Failure(description: "distance too far back") }
                let start = out.count - d
                for i in 0..<len { out.append(out[start + i]) }
            }
        }
    }
}

/// Reads ZIP archives (stored and deflated entries), which is what an EPUB is.
public struct ZipArchive {
    public struct Entry: Hashable {
        public let path: String
        public let method: Int
        public let compressedSize: Int
        public let size: Int
        let localOffset: Int
        public var isDirectory: Bool { path.hasSuffix("/") }
    }

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    let bytes: Data
    public private(set) var entries: [Entry] = []

    public init(data: Data) throws {
        bytes = data.startIndex == 0 ? data : Data(data)
        try readDirectory()
    }

    /// Opens a file without loading all of it into memory.
    public init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    private func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    private mutating func readDirectory() throws {
        guard bytes.count >= 22 else { throw Failure(description: "not a zip file") }
        var eocd = -1
        var i = bytes.count - 22
        let stop = max(0, bytes.count - 22 - 65535)
        while i >= stop {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw Failure(description: "not a zip file") }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<count {
            guard p + 46 <= bytes.count, u32(p) == 0x02014b50 else { throw Failure(description: "broken zip directory") }
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            guard p + 46 + nameLen <= bytes.count else { throw Failure(description: "broken zip directory") }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            entries.append(Entry(path: name, method: u16(p + 10), compressedSize: u32(p + 20), size: u32(p + 24),
                                 localOffset: u32(p + 42)))
            p += 46 + nameLen + extraLen + commentLen
        }
    }

    public func entry(_ path: String) -> Entry? {
        entries.first { $0.path == path } ?? entries.first { $0.path.lowercased() == path.lowercased() }
    }

    public func data(for e: Entry) throws -> Data {
        let o = e.localOffset
        guard o + 30 <= bytes.count, u32(o) == 0x04034b50 else { throw Failure(description: "broken entry \(e.path)") }
        guard e.compressedSize != 0xFFFFFFFF, e.size != 0xFFFFFFFF else { throw Failure(description: "\(e.path) is too large") }
        let start = o + 30 + u16(o + 26) + u16(o + 28)
        guard start + e.compressedSize <= bytes.count else { throw Failure(description: "truncated entry \(e.path)") }
        let raw = Array(bytes[start..<(start + e.compressedSize)])
        switch e.method {
        case 0: return Data(raw)
        case 8: return Data(try Inflate.inflate(raw, sizeHint: e.size))
        default: throw Failure(description: "unsupported compression in \(e.path)")
        }
    }

    public func data(_ path: String) throws -> Data {
        guard let e = entry(path) else { throw Failure(description: "missing \(path)") }
        return try data(for: e)
    }

    /// Writes every file under `folder`. Paths that would escape the folder are skipped.
    public func extractAll(to folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for e in entries where !e.isDirectory {
            let parts = e.path.split(separator: "/")
            guard !e.path.hasPrefix("/"), !parts.contains(".."), !parts.isEmpty else { continue }
            let dest = folder.appendingPathComponent(e.path)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data(for: e).write(to: dest)
        }
    }
}
