import Foundation

/// The library on disk. Each book has its own folder, so one damaged file can't affect the others:
///
///     Books/<id>/book.json           details, place, bookmarks, highlights
///     Books/<id>/book.previous.json  the save before that
///     Books/<id>/original.pdf|epub   the file as imported, never changed
///     Books/<id>/cover.jpg
///     Trash/<id>/…                   deleted books, kept for 30 days
///
/// A file that can't be read is set aside, never overwritten.
public struct Shelf: Sendable {
    public struct Problem: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// The newest save was damaged; the one before it was used.
            case recovered
            /// Both saves were damaged; the book was kept but its marks were not.
            case rebuilt
            /// The book file itself is gone.
            case missingFile
            /// Saved by a newer version of the app; left alone.
            case newerVersion
            case unreadable
        }
        public var folder: String
        public var title: String?
        public var kind: Kind
    }

    public struct Failure: Error, LocalizedError, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    public static let trashDays = 30

    public let root: URL
    public var booksDir: URL { root.appendingPathComponent("Books", isDirectory: true) }
    public var trashDir: URL { root.appendingPathComponent("Trash", isDirectory: true) }
    var settingsURL: URL { root.appendingPathComponent("settings.json") }

    public init(root: URL) throws {
        self.root = root
        for dir in [booksDir, trashDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: Paths

    public func folder(_ id: UUID) -> URL { booksDir.appendingPathComponent(id.uuidString, isDirectory: true) }
    public func fileURL(_ book: Book) -> URL { folder(book.id).appendingPathComponent(Self.originalName(book.format)) }
    public func coverURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("cover.jpg") }

    static func originalName(_ format: BookFormat) -> String { "original." + format.rawValue }

    // MARK: Load

    public func load() throws -> (books: [Book], problems: [Problem]) {
        try Self.load(folder: booksDir, repair: true)
    }

    /// Reads every book in a folder. With `repair` off nothing on disk is touched (used for backups).
    static func load(folder: URL, repair: Bool) throws -> (books: [Book], problems: [Problem]) {
        let fm = FileManager.default
        var books: [Book] = [], problems: [Problem] = []
        for dir in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: dir.lastPathComponent) else { continue }
            let (book, problem) = loadBook(dir, id: id, repair: repair)
            if let problem { problems.append(Problem(folder: dir.lastPathComponent, title: book?.title, kind: problem)) }
            if let book, problem != .missingFile { books.append(book) }
        }
        return (books, problems)
    }

    static func loadBook(_ dir: URL, id: UUID, repair: Bool) -> (Book?, Problem.Kind?) {
        let fm = FileManager.default
        let main = dir.appendingPathComponent("book.json"), previous = dir.appendingPathComponent("book.previous.json")

        func check(_ book: Book, _ problem: Problem.Kind?) -> (Book?, Problem.Kind?) {
            fm.fileExists(atPath: dir.appendingPathComponent(originalName(book.format)).path) ? (book, problem) : (book, .missingFile)
        }

        do {
            return check(try BookFile.decode(Data(contentsOf: main)), nil)
        } catch BookFile.LoadError.newerVersion {
            return (nil, .newerVersion)
        } catch {
            // A file that exists but can't be opened (for example, the phone is locked) is not damage.
            if fm.fileExists(atPath: main.path), (try? Data(contentsOf: main)) == nil { return (nil, .unreadable) }
        }

        var restored: Book?
        do {
            restored = try BookFile.decode(Data(contentsOf: previous))
        } catch BookFile.LoadError.newerVersion {
            return (nil, .newerVersion)
        } catch {}

        var kind = Problem.Kind.recovered
        if restored == nil {
            guard let format = [BookFormat.pdf, .epub].first(where: {
                fm.fileExists(atPath: dir.appendingPathComponent(originalName($0)).path)
            }) else { return (nil, .unreadable) }
            kind = .rebuilt
            restored = Book(id: id, format: format, title: "Recovered book", originalName: "", fileHash: "", sectionCount: 1)
            // Any real copy of these details, such as a backup's, should win over this placeholder.
            restored?.detailsModified = .distantPast
        }
        guard let book = restored else { return (nil, .unreadable) }
        if repair {
            for file in kind == .rebuilt ? [main, previous] : [main] where fm.fileExists(atPath: file.path) {
                let name = file.deletingPathExtension().lastPathComponent + ".damaged-\(UUID().uuidString.prefix(8)).json"
                try? fm.moveItem(at: file, to: dir.appendingPathComponent(name))
            }
            try? BookFile.encode(book).write(to: main, options: .atomic)
        }
        return check(book, kind)
    }

    // MARK: Save

    public func save(_ book: Book) throws { try Self.save(book, in: folder(book.id)) }

    static func save(_ book: Book, in dir: URL) throws {
        let fm = FileManager.default
        let main = dir.appendingPathComponent("book.json"), previous = dir.appendingPathComponent("book.previous.json")
        let data = try BookFile.encode(book)
        if let old = try? Data(contentsOf: main) {
            if old == data { return }
            // Only a save that reads back correctly may become the fallback.
            if (try? BookFile.decode(old)) != nil { try old.write(to: previous, options: .atomic) }
        } else {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try data.write(to: main, options: .atomic)
    }

    // MARK: Add and remove

    /// Copies a file into the library. The book only appears once everything is in place.
    public func add(_ book: Book, file: URL, cover: Data?) throws {
        let fm = FileManager.default
        let staging = root.appendingPathComponent("Incoming-" + book.id.uuidString, isDirectory: true)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: file, to: staging.appendingPathComponent(Self.originalName(book.format)))
            if let cover { try cover.write(to: staging.appendingPathComponent("cover.jpg")) }
            try Self.save(book, in: staging)
            try fm.moveItem(at: staging, to: folder(book.id))
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    public func trash(_ book: Book, now: Date = Date()) throws {
        var b = book
        b.deleted = now
        try save(b)
        let dest = trashDir.appendingPathComponent(b.id.uuidString, isDirectory: true)
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        try FileManager.default.moveItem(at: folder(b.id), to: dest)
    }

    public func trashed() throws -> [Book] {
        try Self.load(folder: trashDir, repair: false).books.sorted { ($0.deleted ?? .distantPast) > ($1.deleted ?? .distantPast) }
    }

    @discardableResult
    public func restore(_ id: UUID) throws -> Book {
        let source = trashDir.appendingPathComponent(id.uuidString, isDirectory: true)
        guard var book = Self.loadBook(source, id: id, repair: false).0 else { throw Failure("This book can't be restored.") }
        try FileManager.default.moveItem(at: source, to: folder(id))
        book.deleted = nil
        try save(book)
        return book
    }

    public func deleteForever(_ id: UUID) throws {
        try FileManager.default.removeItem(at: trashDir.appendingPathComponent(id.uuidString, isDirectory: true))
    }

    /// Removes books deleted more than 30 days ago, and unfinished imports.
    public func cleanUp(now: Date = Date()) {
        let fm = FileManager.default
        for book in (try? trashed()) ?? [] {
            if let deleted = book.deleted, now.timeIntervalSince(deleted) > Double(Self.trashDays) * 86_400 {
                try? deleteForever(book.id)
            }
        }
        for item in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.hasPrefix("Incoming-") {
            try? fm.removeItem(at: item)
        }
    }

    // MARK: Settings

    public func loadSettings() -> ReaderSettings {
        guard let data = try? Data(contentsOf: settingsURL) else { return ReaderSettings() }
        return (try? JSONDecoder().decode(ReaderSettings.self, from: data)) ?? ReaderSettings()
    }

    public func saveSettings(_ s: ReaderSettings) throws {
        try JSONEncoder().encode(s).write(to: settingsURL, options: .atomic)
    }

    // MARK: Backup

    public struct BackupResult: Equatable, Sendable {
        public var books = 0
        public var copiedFiles = 0
        public var failed: [String] = []
    }

    static let backupFolder = "Folio Backup"

    /// Copies the library into `destination`/Folio Backup. Book files already there are skipped, so repeat
    /// backups are quick. Nothing is ever deleted from the backup, and marks already in it are merged.
    public func backUp(to destination: URL) throws -> BackupResult {
        let fm = FileManager.default
        let target = Self.backupRoot(in: destination)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        var result = BackupResult()
        for book in try Self.load(folder: booksDir, repair: false).books {
            do {
                let dir = target.appendingPathComponent(book.id.uuidString, isDirectory: true)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                result.copiedFiles += try Self.copyIfNeeded(fileURL(book), to: dir.appendingPathComponent(Self.originalName(book.format)))
                if fm.fileExists(atPath: coverURL(book.id).path) {
                    _ = try Self.copyIfNeeded(coverURL(book.id), to: dir.appendingPathComponent("cover.jpg"))
                }
                let (old, problem) = Self.loadBook(dir, id: book.id, repair: false)
                if problem == .newerVersion { throw Failure("The backup was made by a newer version.") }
                let keepOld = problem == nil || problem == .recovered || problem == .missingFile
                try Self.save(keepOld ? old.map { book.merged(with: $0) } ?? book : book, in: dir)
                result.books += 1
            } catch {
                result.failed.append(book.title)
            }
        }
        return result
    }

    /// Adds every book in a backup that isn't here, and merges marks into the ones that are.
    public func restoreBackup(from source: URL) throws -> BackupResult {
        let fm = FileManager.default
        let target = Self.backupRoot(in: source)
        guard fm.fileExists(atPath: target.path) else {
            throw Failure("There's no \u{201C}\(Self.backupFolder)\u{201D} folder there.")
        }
        var result = BackupResult()
        let found = try Self.load(folder: target, repair: false)
        for book in found.books {
            do {
                let dir = target.appendingPathComponent(book.id.uuidString, isDirectory: true)
                if fm.fileExists(atPath: trashDir.appendingPathComponent(book.id.uuidString).path) { try restore(book.id) }
                let (here, problem) = Self.loadBook(folder(book.id), id: book.id, repair: false)
                if problem == .newerVersion { throw Failure("Saved by a newer version.") }
                if let here, problem == nil {
                    try save(here.merged(with: book))
                } else if fm.fileExists(atPath: folder(book.id).path) {
                    // The folder is here but damaged: put back what is missing, keep what isn't.
                    result.copiedFiles += try Self.copyIfNeeded(dir.appendingPathComponent(Self.originalName(book.format)), to: fileURL(book))
                    try save(problem == .missingFile || problem == .recovered ? here.map { $0.merged(with: book) } ?? book : book)
                } else {
                    let cover = try? Data(contentsOf: dir.appendingPathComponent("cover.jpg"))
                    try add(book, file: dir.appendingPathComponent(Self.originalName(book.format)), cover: cover)
                    result.copiedFiles += 1
                }
                result.books += 1
            } catch {
                result.failed.append(book.title)
            }
        }
        result.failed += found.problems.filter { [.missingFile, .newerVersion, .unreadable].contains($0.kind) }
            .map { $0.title ?? "An unreadable book" }
        return result
    }

    /// The whole library as one ZIP file, laid out like the backup folder.
    public func exportBackup(to file: URL) throws -> BackupResult {
        let fm = FileManager.default
        var result = BackupResult()
        let zip = try ZipWriter(url: file)
        for book in try Self.load(folder: booksDir, repair: false).books {
            guard fm.fileExists(atPath: fileURL(book).path) else {
                result.failed.append(book.title)
                continue
            }
            for name in [Self.originalName(book.format), "book.json", "cover.jpg"] {
                let source = folder(book.id).appendingPathComponent(name)
                if fm.fileExists(atPath: source.path) { try zip.add(source, as: "\(Self.backupFolder)/\(book.id.uuidString)/\(name)") }
            }
            result.books += 1
            result.copiedFiles += 1
        }
        try zip.finish()
        return result
    }

    public func restoreBackup(fromFile file: URL) throws -> BackupResult {
        let zip = try ZipArchive(url: file)
        guard zip.entries.contains(where: { $0.path.hasPrefix(Self.backupFolder + "/") }) else { throw Failure("This isn't a Folio backup.") }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("restore-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try zip.extractAll(to: temp)
        return try restoreBackup(from: temp)
    }

    /// Accepts either the folder that holds "Folio Backup" or that folder itself.
    static func backupRoot(in url: URL) -> URL {
        url.lastPathComponent == backupFolder ? url : url.appendingPathComponent(backupFolder, isDirectory: true)
    }

    /// Copies through a temporary name, so an interrupted copy never looks complete.
    static func copyIfNeeded(_ from: URL, to: URL) throws -> Int {
        let fm = FileManager.default
        func size(_ u: URL) -> Int? { (try? fm.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.intValue }
        if let a = size(from), a == size(to) { return 0 }
        let partial = to.appendingPathExtension("partial")
        try? fm.removeItem(at: partial)
        try fm.copyItem(at: from, to: partial)
        if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
        try fm.moveItem(at: partial, to: to)
        return 1
    }
}
