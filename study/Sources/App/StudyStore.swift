import SwiftUI
import PDFKit

/// The app's single source of truth: wraps `StudyData` and saves it to disk.
@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var data: StudyData
    @Published var lastError: String?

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

    // MARK: Sources

    func fileURL(for source: Source) -> URL? {
        source.fileName.map { booksDir.appendingPathComponent($0) }
    }

    /// Copies a PDF picked in Files into the app and adds it to the library.
    func importPDF(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = UUID().uuidString + ".pdf"
        let dest = booksDir.appendingPathComponent(name)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            lastError = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        guard let doc = PDFDocument(url: dest) else {
            try? FileManager.default.removeItem(at: dest)
            lastError = "\(url.lastPathComponent) isn't a readable PDF."
            return
        }
        let metaTitle = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileTitle = url.deletingPathExtension().lastPathComponent
        let title = (metaTitle?.isEmpty == false ? metaTitle! : fileTitle)
        update { $0.addSource(Source(title: title, kind: .pdf, fileName: name, pageCount: doc.pageCount)) }
    }

    func newDeck(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        update { $0.addSource(Source(title: t, kind: .deck)) }
    }

    func deleteSource(_ id: UUID) {
        var file: String?
        update { file = $0.removeSource(id) }
        if let file { try? FileManager.default.removeItem(at: booksDir.appendingPathComponent(file)) }
    }

    /// Page changes happen often, so they update memory only; `save()` runs when the reader closes.
    func setPage(_ page: Int, of id: UUID) {
        data.setPage(page, of: id)
    }
}
