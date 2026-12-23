import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Color {
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

extension HighlightColor {
    var uiColor: UIColor {
        switch self {
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .pink: return .systemPink
        case .purple: return .systemPurple
        }
    }
    var color: Color { Color(uiColor) }
    var name: String { rawValue.capitalized }
}

/// A book's cover, or its title on a plain card when it has none.
struct CoverView: View {
    @EnvironmentObject private var library: Library
    let book: Book

    private static let cache = NSCache<NSString, UIImage>()

    private var image: UIImage? {
        let key = book.id.uuidString as NSString
        if let hit = Self.cache.object(forKey: key) { return hit }
        guard let url = library.shelf?.coverURL(book.id), let i = UIImage(contentsOfFile: url.path) else { return nil }
        Self.cache.setObject(i, forKey: key)
        return i
    }

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Text(book.title).font(.footnote.weight(.medium)).multilineTextAlignment(.center).padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(.separator), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onDone: (Bool) -> Void = { _ in }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let c = UIActivityViewController(activityItems: items, applicationActivities: nil)
        c.completionWithItemsHandler = { _, completed, _, _ in onDone(completed) }
        return c
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// Picks files as copies. SwiftUI's own importer opens files in place, which iOS refuses to apps signed
/// again with another certificate: tapping Open does nothing.
struct FilePicker: UIViewControllerRepresentable {
    let types: [UTType]
    var multiple = false
    let onPick: ([URL]) -> Void

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(_ onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onPick(urls) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        c.allowsMultipleSelection = multiple
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) {}
}
