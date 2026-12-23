import XCTest
@testable import FolioCore

final class ShelfTests: XCTestCase {
    var root: URL!
    var shelf: Shelf!
    let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("folio-" + UUID().uuidString)
        shelf = try Shelf(root: root.appendingPathComponent("Library"))
    }

    override func tearDown() { try? fm.removeItem(at: root) }

    func addBook(_ title: String = "Emma", to s: Shelf? = nil, id: UUID = UUID(), bytes: String = "%PDF-1.4 test") throws -> Book {
        let file = root.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data(bytes.utf8).write(to: file)
        let book = Book(id: id, format: .pdf, title: title, originalName: "\(title).pdf", fileHash: "h", sectionCount: 10)
        try (s ?? shelf).add(book, file: file, cover: Data([1, 2, 3]))
        return book
    }

    func json(_ b: Book) -> URL { shelf.folder(b.id).appendingPathComponent("book.json") }

    func testSaveAndLoadKeepsEverything() throws {
        var b = try addBook()
        b.author = "Jane Austen"
        b.collections = ["Classics"]
        b.lastOpened = Date()
        b.position = Position(section: 4, fraction: 0.37, zoom: 1.5, x: 0.1)
        b.bookmarks = [Bookmark(position: b.position, label: "Here")]
        b.highlights = [Highlight(section: 4, quote: "handsome, clever", color: .blue, rects: [PageRect(x: 1, y: 2, width: 3, height: 4)])]
        b.trimMargins = true
        try shelf.save(b)
        let (books, problems) = try shelf.load()
        XCTAssertEqual(books, [b])
        XCTAssertEqual(problems, [])
    }

    func testDamagedSaveFallsBackAndIsKept() throws {
        var b = try addBook()
        b.position.section = 3
        try shelf.save(b)
        b.position.section = 5
        try shelf.save(b)
        try Data("{broken".utf8).write(to: json(b))
        let (books, problems) = try shelf.load()
        XCTAssertEqual(books.first?.position.section, 3)
        XCTAssertEqual(problems.map(\.kind), [.recovered])
        let names = try fm.contentsOfDirectory(atPath: shelf.folder(b.id).path)
        XCTAssertTrue(names.contains { $0.hasPrefix("book.damaged-") }, "\(names)")
        XCTAssertEqual(try shelf.load().problems, [], "repaired after one load")
    }

    func testOneDamagedBookDoesNotAffectOthers() throws {
        let good = try addBook("Good"), bad = try addBook("Bad")
        try Data().write(to: json(bad))
        let (books, problems) = try shelf.load()
        XCTAssertEqual(books.count, 2)
        XCTAssertTrue(books.contains(good))
        XCTAssertEqual(problems.map(\.kind), [.rebuilt])
        XCTAssertTrue(fm.fileExists(atPath: shelf.fileURL(bad).path))
    }

    func testNewerVersionIsLeftAlone() throws {
        let b = try addBook()
        let newer = Data(#"{"schema": 999, "future": true}"#.utf8)
        try newer.write(to: json(b))
        let (books, problems) = try shelf.load()
        XCTAssertEqual(books, [])
        XCTAssertEqual(problems.map(\.kind), [.newerVersion])
        XCTAssertEqual(try Data(contentsOf: json(b)), newer)
    }

    func testMissingFieldsGetDefaults() throws {
        let id = UUID()
        let old = #"{"schema":1,"id":"\#(id.uuidString)","format":"epub","title":"T","added":0}"#
        let b = try BookFile.decode(Data(old.utf8))
        XCTAssertEqual(b.highlights, [])
        XCTAssertEqual(b.position, .start)
    }

    func testMissingBookFileIsReported() throws {
        let b = try addBook()
        try fm.removeItem(at: shelf.fileURL(b))
        let (books, problems) = try shelf.load()
        XCTAssertEqual(books, [])
        XCTAssertEqual(problems.map(\.kind), [.missingFile])
        XCTAssertTrue(fm.fileExists(atPath: json(b).path), "its notes stay on disk")
    }

    func testFailedImportLeavesNothingBehind() throws {
        let b = Book(format: .pdf, title: "X", originalName: "x", fileHash: "", sectionCount: 1)
        XCTAssertThrowsError(try shelf.add(b, file: root.appendingPathComponent("nope.pdf"), cover: nil))
        XCTAssertEqual(try shelf.load().books, [])
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: shelf.root.path).contains { $0.hasPrefix("Incoming") })
    }

    func testTrashRestoreAndExpiry() throws {
        let now = Date()
        let a = try addBook("A"), b = try addBook("B")
        try shelf.trash(a, now: now)
        try shelf.trash(b, now: now.addingTimeInterval(-31 * 86_400))
        XCTAssertEqual(try shelf.load().books, [])
        XCTAssertEqual(try shelf.trashed().map(\.title), ["A", "B"])
        shelf.cleanUp(now: now)
        XCTAssertEqual(try shelf.trashed().map(\.title), ["A"])
        let back = try shelf.restore(a.id)
        XCTAssertNil(back.deleted)
        XCTAssertEqual(try shelf.load().books.map(\.title), ["A"])
        XCTAssertEqual(try shelf.trashed(), [])
    }

    func testBackupThenRestoreOnANewPhone() throws {
        var b = try addBook()
        b.highlights = [Highlight(section: 1, quote: "q", color: .pink)]
        try shelf.save(b)
        let drive = root.appendingPathComponent("Drive")
        try fm.createDirectory(at: drive, withIntermediateDirectories: true)
        XCTAssertEqual(try shelf.backUp(to: drive), .init(books: 1, copiedFiles: 1))
        XCTAssertEqual(try shelf.backUp(to: drive), .init(books: 1, copiedFiles: 0), "the second backup copies no files")

        let phone2 = try Shelf(root: root.appendingPathComponent("Phone2"))
        XCTAssertEqual(try phone2.restoreBackup(from: drive).books, 1)
        XCTAssertEqual(try phone2.load().books, [b])
        XCTAssertEqual(try Data(contentsOf: phone2.fileURL(b)), try Data(contentsOf: shelf.fileURL(b)))
        XCTAssertTrue(fm.fileExists(atPath: phone2.coverURL(b.id).path))
        // Picking the backup folder itself works too.
        XCTAssertEqual(try phone2.restoreBackup(from: drive.appendingPathComponent("Folio Backup")).books, 1)
    }

    func testBackupFileThenRestoreOnANewPhone() throws {
        var a = try addBook("Émile", bytes: String(repeating: "%PDF big ", count: 300_000))
        let b = try addBook("Second")
        a.highlights = [Highlight(section: 1, quote: "q", color: .pink)]
        try shelf.save(a)
        let file = root.appendingPathComponent("backup.zip")
        XCTAssertEqual(try shelf.exportBackup(to: file).books, 2)
        if let keep = ProcessInfo.processInfo.environment["FOLIO_ZIP"] { try Data(contentsOf: file).write(to: URL(fileURLWithPath: keep)) }

        let phone2 = try Shelf(root: root.appendingPathComponent("Phone2"))
        XCTAssertEqual(try phone2.restoreBackup(fromFile: file).books, 2)
        XCTAssertEqual(Set(try phone2.load().books.map(\.id)), [a.id, b.id])
        XCTAssertEqual(try phone2.load().books.first { $0.id == a.id }, a)
        XCTAssertEqual(try Data(contentsOf: phone2.fileURL(a)), try Data(contentsOf: shelf.fileURL(a)))
        XCTAssertTrue(fm.fileExists(atPath: phone2.coverURL(a.id).path))

        // A cut-off or unrelated file explains itself and changes nothing.
        let cut = root.appendingPathComponent("cut.zip")
        try Data(contentsOf: file).prefix(100_000).write(to: cut)
        XCTAssertThrowsError(try phone2.restoreBackup(fromFile: cut))
        XCTAssertEqual(try phone2.load().books.count, 2)
    }

    func testEmptyLibraryNeverErasesABackup() throws {
        let b = try addBook()
        let drive = root.appendingPathComponent("Drive")
        _ = try shelf.backUp(to: drive)
        let fresh = try Shelf(root: root.appendingPathComponent("Fresh"))
        _ = try fresh.backUp(to: drive)
        _ = try fresh.restoreBackup(from: drive)
        XCTAssertEqual(try fresh.load().books, [b])
    }

    func testRestoreRepairsDamagedAndDeletedBooks() throws {
        let lost = try addBook("Lost file"), broken = try addBook("Broken notes"), binned = try addBook("Deleted")
        let drive = root.appendingPathComponent("Drive")
        _ = try shelf.backUp(to: drive)
        try fm.removeItem(at: shelf.fileURL(lost))
        try Data("x".utf8).write(to: json(broken))
        try shelf.trash(binned)
        let r = try shelf.restoreBackup(from: drive)
        XCTAssertEqual(r.failed, [])
        let (books, problems) = try shelf.load()
        XCTAssertEqual(Set(books.map(\.title)), ["Lost file", "Broken notes", "Deleted"])
        XCTAssertEqual(problems, [])
        XCTAssertEqual(try shelf.trashed(), [])
    }

    func testDamagedLibraryDoesNotSpoilTheBackup() throws {
        var b = try addBook("Emma")
        b.highlights = [Highlight(section: 1, quote: "q", color: .pink)]
        try shelf.save(b)
        let drive = root.appendingPathComponent("Drive")
        _ = try shelf.backUp(to: drive)
        for f in ["book.json", "book.previous.json"] { try Data("x".utf8).write(to: shelf.folder(b.id).appendingPathComponent(f)) }
        _ = try shelf.load()
        _ = try shelf.backUp(to: drive)
        let other = try Shelf(root: root.appendingPathComponent("Other"))
        _ = try other.restoreBackup(from: drive)
        let got = try other.load().books.first
        XCTAssertEqual(got?.title, "Emma")
        XCTAssertEqual(got?.highlights.count, 1)
    }

    func testRestoreWithoutBackupExplains() {
        XCTAssertThrowsError(try shelf.restoreBackup(from: root))
    }

    func testMergeKeepsBothSidesAndHonoursRemovals() throws {
        let t = Date(timeIntervalSince1970: 1000)
        var a = Book(format: .pdf, title: "T", originalName: "", fileHash: "", sectionCount: 5, now: t)
        let shared = Highlight(section: 0, quote: "shared", color: .yellow, now: t)
        let gone = Highlight(section: 0, quote: "gone", color: .yellow, now: t)
        a.highlights = [shared, gone]
        var b = a
        a.removeHighlight(gone.id)
        a.highlights.append(Highlight(section: 1, quote: "only a", color: .green, now: t.addingTimeInterval(1)))
        b.highlights[0].note = "edited"
        b.highlights[0].modified = t.addingTimeInterval(9)
        b.lastOpened = t.addingTimeInterval(9)
        b.position.section = 3
        for m in [a.merged(with: b), b.merged(with: a)] {
            XCTAssertEqual(m.highlights.map(\.quote), ["shared", "only a"])
            XCTAssertEqual(m.highlights[0].note, "edited")
            XCTAssertEqual(m.position.section, 3)
        }
    }

    func testSettingsSurviveUnknownValues() throws {
        var s = ReaderSettings()
        s.fontSize = 140
        s.theme = .sepia
        try shelf.saveSettings(s)
        XCTAssertEqual(shelf.loadSettings(), s)
        let odd = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"theme":"neon","fontSize":9000,"justify":true}"#.utf8))
        XCTAssertEqual(odd.theme, .auto)
        XCTAssertEqual(odd.fontSize, 250)
        XCTAssertTrue(odd.justify)
    }
}
