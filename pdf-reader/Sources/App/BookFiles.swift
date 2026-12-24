import PDFKit
import UIKit

/// Reads details and covers from book files, and unpacks EPUBs for reading.
enum BookFiles {
    static func describe(_ file: URL, format: BookFormat, name: String, hash: String) throws -> (Book, Data?) {
        switch format {
        case .pdf:
            guard let doc = PDFDocument(url: file) else { throw Shelf.Failure("This PDF is damaged and can't be opened.") }
            func attribute(_ key: PDFDocumentAttribute) -> String? { doc.documentAttributes?[key] as? String }
            let title = BookSniffer.usefulTitle(attribute(.titleAttribute)) ?? BookSniffer.title(fromFileName: name)
            let book = Book(format: .pdf, title: title, author: attribute(.authorAttribute)?.collapsed.nilIfEmpty,
                            originalName: name, fileHash: hash, sectionCount: max(1, doc.pageCount))
            let cover = doc.isLocked ? nil : doc.page(at: 0).map { $0.thumbnail(of: CGSize(width: 400, height: 600), for: .cropBox) }
            return (book, cover.flatMap(jpeg))
        case .epub:
            let zip = try ZipArchive(url: file)
            if EPUBParser.isProtected(zip) {
                throw Shelf.Failure("This book is copy-protected (DRM). It only opens in the app or store it came from.")
            }
            let parsed: EPUBBook
            do { parsed = try EPUBParser.parse(zip) } catch { throw Shelf.Failure("This EPUB is damaged: \(error)") }
            let book = Book(format: .epub, title: parsed.title?.collapsed ?? BookSniffer.title(fromFileName: name), author: parsed.author,
                            originalName: name, fileHash: hash, sectionCount: parsed.info.spine.count, epub: parsed.info)
            let cover = parsed.info.coverPath.flatMap { try? zip.data($0) }.flatMap(UIImage.init(data:))
            return (book, cover.flatMap(jpeg))
        }
    }

    static func jpeg(_ image: UIImage) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 400 / image.size.width, 600 / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // MARK: Unpacked EPUBs

    // These live in Caches: iOS may clear them, and they are rebuilt from the original when needed.
    private static func unpackedFolder(_ id: UUID) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Unpacked", isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    static func unpack(_ file: URL, id: UUID) throws -> URL {
        let fm = FileManager.default
        let folder = unpackedFolder(id), done = folder.appendingPathComponent(".complete")
        if fm.fileExists(atPath: done.path) { return folder }
        try? fm.removeItem(at: folder)
        try ZipArchive(url: file).extractAll(to: folder)
        try Data().write(to: done)
        return folder
    }

    /// Where a PDF's flowing text is kept. The number goes up when the way it's made changes.
    static func textFolder(_ id: UUID) -> URL { unpackedFolder(id).appendingPathComponent("text-1", isDirectory: true) }

    static func removeUnpacked(_ id: UUID) { try? FileManager.default.removeItem(at: unpackedFolder(id)) }
}
