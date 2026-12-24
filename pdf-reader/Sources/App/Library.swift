import SwiftUI
import UIKit

/// The app's single source of truth. Every change is saved to disk straight away, except the reading
/// position, which is saved a moment after you stop and whenever the app leaves the screen.
@MainActor
final class Library: ObservableObject {
    struct Notice: Identifiable {
        let id = UUID()
        var title: String
        var text: String
    }

    struct Job: Identifiable {
        let id = UUID()
        var name: String
        /// Nil while the size is unknown.
        var progress: Double?
        var task: Task<Void, Never>?
    }

    @Published private(set) var books: [Book] = []
    @Published private(set) var settings = ReaderSettings()
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var loadError: String?
    @Published private(set) var isBackingUp = false
    @Published var notice: Notice?

    private(set) var shelf: Shelf?
    private let root: URL
    private var unsavedPlaces: [UUID: Position] = [:]
    private var flushTask: Task<Void, Never>?

    init(root: URL? = nil) {
        var root = root
        #if DEBUG
        // UI tests start with an empty library in a temporary folder.
        let env = ProcessInfo.processInfo.environment
        if root == nil, let test = env["FOLIO_TEST_LIBRARY"] {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(test)
        }
        #endif
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Folio", isDirectory: true)
        load()
        #if DEBUG
        if let files = env["FOLIO_TEST_IMPORT"] { importFiles(files.split(separator: "|").map { URL(fileURLWithPath: String($0)) }) }
        #endif
    }

    /// Reads the library. If that fails, nothing is created or changed, so trying again is safe.
    func load() {
        do {
            let shelf = try Shelf(root: root)
            let (books, problems) = try shelf.load()
            self.shelf = shelf
            self.books = books
            settings = shelf.loadSettings()
            loadError = nil
            shelf.cleanUp()
            if !problems.isEmpty { notice = Notice(title: "Some books need attention", text: Self.describe(problems)) }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private static func describe(_ problems: [Shelf.Problem]) -> String {
        problems.map { p in
            let name = p.title.map { "\u{201C}\($0)\u{201D}" } ?? "A book"
            switch p.kind {
            case .recovered: return "\(name) was damaged and was recovered from its last good save."
            case .rebuilt: return "\(name) was found, but its notes couldn't be read. Restore a backup to get them back."
            case .missingFile: return "\(name) has lost its book file. Restore a backup to get it back."
            case .newerVersion: return "\(name) was saved by a newer version of Folio. Update the app to open it."
            case .unreadable: return "\(name) can't be read right now. Nothing was changed."
            }
        }.joined(separator: "\n")
    }

    func book(_ id: UUID) -> Book? { books.first { $0.id == id } }

    /// Folders, by name. Books carry the names of the folders they are in, and can be in several.
    var folders: [String] {
        Array(Set(books.flatMap(\.collections) + settings.folders)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The folder's name, using an existing one that only differs in capitals.
    @discardableResult func addFolder(_ name: String) -> String? {
        guard let name = name.collapsed.nilIfEmpty else { return nil }
        if let same = folders.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { return same }
        updateSettings { $0.folders.append(name) }
        return name
    }

    func set(_ id: UUID, in folder: String, _ on: Bool) {
        guard let b = book(id), b.collections.contains(folder) != on else { return }
        updateDetails(id) { if on { $0.collections.append(folder) } else { $0.collections.removeAll { $0 == folder } } }
        // Keep the folder when its last book leaves.
        if !settings.folders.contains(folder) { updateSettings { $0.folders.append(folder) } }
    }

    @discardableResult func renameFolder(_ old: String, to new: String) -> String? {
        guard let new = new.collapsed.nilIfEmpty, new != old else { return nil }
        // Renaming to another folder's name puts them together.
        let target = folders.first { $0 != old && $0.caseInsensitiveCompare(new) == .orderedSame } ?? new
        for b in books where b.collections.contains(old) {
            updateDetails(b.id) { $0.collections = Array(Set($0.collections.map { $0 == old ? target : $0 })).sorted() }
        }
        updateSettings { $0.folders = Array(Set($0.folders.filter { $0 != old } + [target])).sorted() }
        return target
    }

    /// Only the folder goes; its books stay in the library.
    func removeFolder(_ name: String) {
        for b in books where b.collections.contains(name) { updateDetails(b.id) { $0.collections.removeAll { $0 == name } } }
        updateSettings { $0.folders.removeAll { $0 == name } }
    }

    // MARK: Changes

    func update(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        change(&books[i])
        save(books[i])
    }

    func updateDetails(_ id: UUID, _ change: (inout Book) -> Void) {
        update(id) {
            change(&$0)
            $0.detailsModified = Date()
        }
    }

    func updateSettings(_ change: (inout ReaderSettings) -> Void) {
        change(&settings)
        do { try shelf?.saveSettings(settings) } catch { report("Settings weren't saved", error) }
    }

    private func save(_ book: Book) {
        do { try shelf?.save(book) } catch { report("\u{201C}\(book.title)\u{201D} wasn't saved", error) }
    }

    private func report(_ title: String, _ error: Error) {
        notice = Notice(title: title, text: error.localizedDescription)
    }

    func setPlace(_ place: Position, in id: UUID) {
        unsavedPlaces[id] = place
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { self?.flush() }
        }
    }

    /// Saves any reading positions still waiting.
    func flush() {
        flushTask?.cancel()
        let places = unsavedPlaces
        unsavedPlaces = [:]
        for (id, place) in places {
            update(id) {
                $0.position = place
                $0.lastOpened = Date()
            }
        }
    }

    // MARK: Delete

    func delete(_ id: UUID) {
        guard let shelf, let b = book(id) else { return }
        do {
            try shelf.trash(b)
            books.removeAll { $0.id == id }
            BookFiles.removeUnpacked(id)
        } catch { report("Couldn't delete \u{201C}\(b.title)\u{201D}", error) }
    }

    func trashed() -> [Book] { (try? shelf?.trashed()) ?? [] }

    func restore(_ id: UUID) {
        guard let shelf else { return }
        do { books.append(try shelf.restore(id)) } catch { report("Couldn't restore the book", error) }
    }

    func deleteForever(_ id: UUID) {
        do { try shelf?.deleteForever(id) } catch { report("Couldn't delete the book", error) }
    }

    // MARK: Import

    func importFiles(_ urls: [URL]) {
        for url in urls {
            let job = Job(name: url.lastPathComponent)
            jobs.append(job)
            Task {
                let scoped = url.startAccessingSecurityScopedResource()
                await add(file: url, name: url.lastPathComponent)
                if scoped { url.stopAccessingSecurityScopedResource() }
                // iOS leaves a copy of files sent from other apps in our Inbox.
                if url.path.contains("/Documents/Inbox/") || url.path.contains("-Inbox/") { try? FileManager.default.removeItem(at: url) }
                jobs.removeAll { $0.id == job.id }
            }
        }
    }

    func download(_ url: URL) {
        var job = Job(name: url.host ?? "Download")
        let id = job.id
        job.task = Task {
            do {
                let (file, name) = try await Downloader.fetch(url) { [weak self] p in
                    Task { @MainActor in
                        if let i = self?.jobs.firstIndex(where: { $0.id == id }) { self?.jobs[i].progress = p }
                    }
                }
                await add(file: file, name: name)
                try? FileManager.default.removeItem(at: file)
            } catch {
                if !Task.isCancelled { report("The download didn't finish", error) }
            }
            jobs.removeAll { $0.id == id }
        }
        jobs.append(job)
    }

    func cancel(_ id: UUID) { jobs.first { $0.id == id }?.task?.cancel() }

    private func add(file: URL, name: String) async {
        guard let shelf else { return }
        do {
            let known = Set(books.map(\.fileHash))
            let deleted = Dictionary(trashed().map { ($0.fileHash, $0.id) }, uniquingKeysWith: { a, _ in a })
            enum Outcome { case added(Book), duplicate, inTrash(UUID) }
            let outcome = try await Task.detached(priority: .userInitiated) { () -> Outcome in
                let format = try BookSniffer.format(of: file)
                let hash = try BookSniffer.hash(of: file)
                if known.contains(hash) { return .duplicate }
                if let id = deleted[hash] { return .inTrash(id) }
                let (book, cover) = try BookFiles.describe(file, format: format, name: name, hash: hash)
                try shelf.add(book, file: file, cover: cover)
                return .added(book)
            }.value
            switch outcome {
            case .added(let book): books.append(book)
            case .duplicate: notice = Notice(title: "Already in your library", text: name)
            case .inTrash(let id):
                restore(id)
                notice = Notice(title: "Brought back from Recently Deleted", text: "Your place and notes are still there.")
            }
        } catch {
            report("Couldn't add \(name)", error)
        }
    }

    // MARK: Backup

    private static let folderKey = "backupFolder", dateKey = "backupDate"

    var lastBackup: Date? { UserDefaults.standard.object(forKey: Self.dateKey) as? Date }
    var hasBackupFolder: Bool { UserDefaults.standard.data(forKey: Self.folderKey) != nil }

    /// Remembers the chosen folder, then backs up to it.
    func setBackupFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.folderKey)
            backUp()
        } catch { report("Couldn't use that folder", error) }
    }

    /// Backs up once a day when the app opens.
    func backUpIfDue() {
        guard hasBackupFolder, !books.isEmpty, Date().timeIntervalSince(lastBackup ?? .distantPast) > 86_400 else { return }
        backUp(quiet: true)
    }

    func backUp(quiet: Bool = false) {
        guard let shelf, !isBackingUp, let data = UserDefaults.standard.data(forKey: Self.folderKey) else { return }
        flush()
        isBackingUp = true
        Task {
            defer { isBackingUp = false }
            do {
                let result = try await Task.detached(priority: .utility) {
                    var stale = false
                    let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try shelf.backUp(to: url)
                }.value
                if result.failed.isEmpty {
                    UserDefaults.standard.set(Date(), forKey: Self.dateKey)
                    if !quiet { notice = Notice(title: "Backup finished", text: "\(result.books) books are backed up.") }
                } else {
                    notice = Notice(title: "Some books weren't backed up", text: result.failed.joined(separator: "\n"))
                }
            } catch {
                // Say so even for the daily backup: a backup that silently stops is worse than none.
                report("The backup didn't work. Choose the folder again in Settings", error)
            }
        }
    }

    /// Writes the whole library to one file, ready to save or send.
    func makeBackupFile() async -> URL? {
        guard let shelf, !isBackingUp else { return nil }
        flush()
        isBackingUp = true
        defer { isBackingUp = false }
        do {
            let (url, result) = try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                let folder = fm.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
                try? fm.removeItem(at: folder)
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let day = Date().formatted(.iso8601.year().month().day())
                let url = folder.appendingPathComponent("Folio Backup \(day).zip")
                return (url, try shelf.exportBackup(to: url))
            }.value
            if !result.failed.isEmpty {
                notice = Notice(title: "Some books weren't backed up", text: result.failed.joined(separator: "\n"))
            }
            return url
        } catch {
            report("Couldn't make a backup", error)
            return nil
        }
    }

    func backupFileSaved() { UserDefaults.standard.set(Date(), forKey: Self.dateKey) }

    /// Restores from a backup folder or a backup file.
    func restoreBackup(from url: URL) {
        guard let shelf, !isBackingUp else { return }
        flush()
        isBackingUp = true
        Task {
            defer { isBackingUp = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if url.pathExtension.lowercased() != "zip" { return try shelf.restoreBackup(from: url) }
                    defer { if url.path.contains("-Inbox/") { try? FileManager.default.removeItem(at: url) } }
                    return try shelf.restoreBackup(fromFile: url)
                }.value
                load()
                let text = "\(result.books) books restored." + (result.failed.isEmpty ? "" : "\nNot restored:\n" + result.failed.joined(separator: "\n"))
                notice = Notice(title: "Restore finished", text: text)
            } catch { report("Couldn't restore", error) }
        }
    }
}

/// Downloads one file, reporting progress.
enum Downloader {
    static func fetch(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, String) {
        final class Box: @unchecked Sendable {
            var task: URLSessionDownloadTask?
            var observation: NSKeyValueObservation?
        }
        let box = Box()
        defer { box.observation?.invalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                let task = URLSession.shared.downloadTask(with: url) { file, response, error in
                    guard let file else {
                        done.resume(throwing: error ?? URLError(.unknown))
                        return
                    }
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        done.resume(throwing: Shelf.Failure("The website answered with error \(http.statusCode)."))
                        return
                    }
                    // The system deletes its file when this returns, so move it first.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    do {
                        try FileManager.default.moveItem(at: file, to: kept)
                        done.resume(returning: (kept, response?.suggestedFilename ?? url.lastPathComponent))
                    } catch { done.resume(throwing: error) }
                }
                box.task = task
                box.observation = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
                task.resume()
            }
        } onCancel: { box.task?.cancel() }
    }
}
