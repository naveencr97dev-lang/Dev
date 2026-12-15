import SwiftUI
import PDFKit
import UIKit

/// The app's single source of truth: wraps `StudyData` and saves it to disk.
@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var data: StudyData
    @Published var lastError: String?
    /// Files still being imported (shows a progress row in Library).
    @Published var importing = 0

    private let dataURL: URL
    let booksDir: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recall", isDirectory: true)
        dataURL = support.appendingPathComponent("study.json")
        booksDir = support.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: booksDir, withIntermediateDirectories: true)

        if let loaded = try? StudyFile.load(dataURL) {
            data = loaded
        } else {
            var fresh = StudyData()
            let (deck, cards) = SampleDeck.make()
            fresh.addSource(deck)
            cards.forEach { fresh.addCard($0) }
            data = fresh
            save()
            addSampleBook()
        }
    }

    func save() {
        do { try StudyFile.save(data, to: dataURL) } catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }

    /// Applies a change and saves.
    func update(_ change: (inout StudyData) -> Void) {
        change(&data)
        save()
    }

    /// Applies a frequent change (page turns, scrolling) without writing to disk; saved later.
    func quietUpdate(_ change: (inout StudyData) -> Void) {
        change(&data)
    }

    // MARK: Files

    func fileURL(for source: Source) -> URL? {
        source.fileName.map { booksDir.appendingPathComponent($0) }
    }

    func coverURL(for source: Source) -> URL? {
        source.coverFile.map { booksDir.appendingPathComponent($0) }
    }

    // MARK: Import

    /// Imports PDFs and EPUBs picked in Files or opened from another app.
    func importFiles(_ urls: [URL], removeAfter: Bool = false) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            let bytes = try? Data(contentsOf: url)
            if scoped { url.stopAccessingSecurityScopedResource() }
            if removeAfter { try? FileManager.default.removeItem(at: url) }
            guard let bytes else {
                lastError = "Couldn't read \(url.lastPathComponent)."
                continue
            }
            importData(bytes, fileName: url.lastPathComponent)
        }
    }

    /// Adds the bundled sample EPUB ("How to Learn Anything").
    func addSampleBook() {
        guard let url = Bundle.main.url(forResource: "SampleBook", withExtension: "epub"),
              let bytes = try? Data(contentsOf: url) else { return }
        importData(bytes, fileName: "SampleBook.epub")
    }

    private func importData(_ bytes: Data, fileName: String) {
        importing += 1
        let dir = booksDir
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try BookImporter.importBook(bytes, fileName: fileName, into: dir) }
            }.value
            importing -= 1
            switch result {
            case .success(let source): update { $0.addSource(source) }
            case .failure(let error): lastError = "Couldn't import \(fileName): \(error)"
            }
        }
    }

    func newDeck(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        update { $0.addSource(Source(title: t, kind: .deck)) }
    }

    func deleteSource(_ id: UUID) {
        var files: [String] = []
        update { files = $0.removeSource(id) }
        for f in files { try? FileManager.default.removeItem(at: booksDir.appendingPathComponent(f)) }
    }

    // MARK: Reading

    func setPage(_ page: Int, of id: UUID) {
        quietUpdate { $0.setPage(page, of: id) }
    }

    func setChapter(_ chapter: Int, fraction: Double, of id: UUID) {
        quietUpdate { $0.setChapter(chapter, fraction: fraction, of: id) }
    }

    func addReading(seconds: Int) {
        quietUpdate { $0.addReading(seconds: seconds) }
    }
}

/// Does the slow part of an import off the main thread: unpacks, reads metadata, draws a cover.
enum BookImporter {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func importBook(_ bytes: Data, fileName: String, into dir: URL) throws -> Source {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let isPDF = ext == "pdf" || bytes.starts(with: Data("%PDF".utf8))
        return isPDF ? try importPDF(bytes, fileName: fileName, into: dir)
                     : try importEPUB(bytes, fileName: fileName, into: dir)
    }

    static func importPDF(_ bytes: Data, fileName: String, into dir: URL) throws -> Source {
        let id = UUID()
        let name = id.uuidString + ".pdf"
        let dest = dir.appendingPathComponent(name)
        try bytes.write(to: dest)
        guard let doc = PDFDocument(url: dest) else {
            try? FileManager.default.removeItem(at: dest)
            throw Failure(description: "it isn't a readable PDF")
        }
        let meta = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = meta?.isEmpty == false ? meta! : (fileName as NSString).deletingPathExtension
        var s = Source(id: id, title: title, kind: .pdf, fileName: name, pageCount: doc.pageCount)
        s.author = author?.isEmpty == false ? author : nil
        if let page = doc.page(at: 0) {
            let thumb = page.thumbnail(of: CGSize(width: 300, height: 450), for: .cropBox)
            s.coverFile = saveCover(thumb, id: id, dir: dir)
        }
        return s
    }

    static func importEPUB(_ bytes: Data, fileName: String, into dir: URL) throws -> Source {
        let zip: ZipArchive
        do { zip = try ZipArchive(data: bytes) } catch { throw Failure(description: "it isn't an EPUB or PDF file") }
        if zip.entry("META-INF/rights.xml") != nil || zip.entry("META-INF/sinf.xml") != nil {
            throw Failure(description: "it's protected with DRM. Only DRM-free EPUBs can be opened")
        }
        let book = try EPUBParser.parse(zip)
        let id = UUID()
        let folder = id.uuidString
        try zip.extractAll(to: dir.appendingPathComponent(folder, isDirectory: true))
        let title = book.title ?? (fileName as NSString).deletingPathExtension
        var s = Source(id: id, title: title, kind: .epub, fileName: folder, pageCount: book.info.spine.count)
        s.author = book.author
        s.epub = book.info
        if let path = book.info.coverPath, let data = try? zip.data(path), let img = UIImage(data: data) {
            s.coverFile = saveCover(img, id: id, dir: dir)
        }
        return s
    }

    /// Saves a cover at most 300 × 450 as JPEG; returns its file name.
    static func saveCover(_ image: UIImage, id: UUID, dir: URL) -> String? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, min(300 / size.width, 450 / size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        let name = id.uuidString + "-cover.jpg"
        guard let jpg = small.jpegData(compressionQuality: 0.8),
              (try? jpg.write(to: dir.appendingPathComponent(name))) != nil else { return nil }
        return name
    }
}
