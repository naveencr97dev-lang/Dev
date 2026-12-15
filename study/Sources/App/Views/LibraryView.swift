import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Your books (as covers) and your hand-made decks.
struct LibraryView: View {
    @EnvironmentObject var store: StudyStore
    @State private var importing = false
    @State private var naming = false
    @State private var deckName = ""
    @State private var renaming: Source?
    @State private var newTitle = ""
    @State private var pendingDelete: Source?
    @State private var sort: Sort = .recent

    enum Sort: String, CaseIterable { case recent = "Recent", title = "Title", progress = "Progress" }

    private var books: [Source] {
        let b = store.data.recentSources.filter { $0.kind.isBook }
        switch sort {
        case .recent: return b
        case .title: return b.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .progress: return b.sorted { $0.progress > $1.progress }
        }
    }

    private var decks: [Source] { store.data.recentSources.filter { $0.kind == .deck } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if store.importing > 0 {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(store.importing == 1 ? "Importing a book…" : "Importing \(store.importing) books…")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if books.isEmpty && store.importing == 0 {
                        emptyBooks
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 22) {
                            ForEach(books) { b in
                                NavigationLink(value: b.id) { BookCell(source: b) }
                                    .buttonStyle(.plain)
                                    .contextMenu { menu(for: b) }
                            }
                        }
                    }
                    if !decks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Decks").font(.title3.weight(.semibold))
                            VStack(spacing: 0) {
                                ForEach(Array(decks.enumerated()), id: \.element.id) { i, d in
                                    if i > 0 { Divider().padding(.leading, 52) }
                                    NavigationLink(value: d.id) {
                                        HStack {
                                            SourceRow(source: d)
                                            Spacer()
                                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu { menu(for: d) }
                                }
                            }
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Library")
            .navigationDestination(for: UUID.self) { id in SourceDestination(sourceID: id) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { importing = true } label: { Label("Import PDF or EPUB", systemImage: "doc.badge.plus") }
                        Button { deckName = ""; naming = true } label: { Label("New deck", systemImage: "rectangle.stack.badge.plus") }
                        Button { store.addSampleBook() } label: { Label("Add sample book", systemImage: "book") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add")
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType.pdf, UTType.epub],
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): store.importFiles(urls)
                case .failure(let error): store.lastError = error.localizedDescription
                }
            }
            .alert("New deck", isPresented: $naming) {
                TextField("Name", text: $deckName)
                Button("Cancel", role: .cancel) {}
                Button("Create") { store.newDeck(deckName) }
            }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Title", text: $newTitle)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if let s = renaming { store.update { $0.renameSource(s.id, to: newTitle) } }
                }
            }
            .confirmationDialog(deleteTitle, isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let s = pendingDelete { store.deleteSource(s.id) }
                    pendingDelete = nil
                }
            }
        }
    }

    private var emptyBooks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No books yet").font(.title3.weight(.semibold))
            Text("Import a PDF or a DRM-free EPUB from Files, or open one from another app with Share › Recall. Read it here and turn what matters into cards.")
                .foregroundStyle(.secondary)
            HStack {
                Button { importing = true } label: { Label("Import a book", systemImage: "doc.badge.plus") }
                    .buttonStyle(.borderedProminent)
                Button { store.addSampleBook() } label: { Text("Add sample book") }
                    .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private func menu(for s: Source) -> some View {
        Button { newTitle = s.title; renaming = s } label: { Label("Rename", systemImage: "pencil") }
        Button(role: .destructive) { pendingDelete = s } label: { Label("Delete", systemImage: "trash") }
    }

    private var deleteTitle: String {
        guard let s = pendingDelete else { return "" }
        let n = store.data.cards(in: s.id).count
        return "Delete “\(s.title)” and its \(n) card\(n == 1 ? "" : "s")?"
    }
}

/// A book cover from disk, or a plain titled cover if there's none.
struct CoverView: View {
    @EnvironmentObject var store: StudyStore
    let source: Source

    var body: some View {
        ZStack {
            if let img = CoverCache.image(store.coverURL(for: source)) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Color(hex: Self.tints[source.id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.tints.count])
                VStack(spacing: 6) {
                    Text(source.title)
                        .font(.system(size: 13, weight: .semibold, design: .serif))
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                    if let a = source.author {
                        Text(a).font(.system(size: 10)).lineLimit(2).opacity(0.8)
                    }
                }
                .foregroundStyle(.white)
                .padding(10)
            }
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.25), lineWidth: 0.5))
    }

    static let tints = ["#3A3A8C", "#2F5D50", "#7A3B2E", "#4A4A4E", "#5B3A7A", "#2E4F7A"]
}

/// Decoded covers, so lists don't re-read files on every redraw.
@MainActor
enum CoverCache {
    private static var images: [String: UIImage] = [:]

    static func image(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        if let img = images[url.path] { return img }
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        images[url.path] = img
        return img
    }
}

/// A cover with title and progress, for the Library grid.
struct BookCell: View {
    let source: Source

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(source: source)
                .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
            Text(source.title).font(.footnote.weight(.medium)).lineLimit(2)
            Text(status).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private var status: String {
        let p = source.progress
        if source.lastOpened == nil { return "New · \(source.kind == .epub ? "EPUB" : "PDF")" }
        if p >= 0.995 { return "Finished" }
        return "\(Int((p * 100).rounded()))%"
    }
}

/// One source in a list: cover or icon, title, progress and card count.
struct SourceRow: View {
    @EnvironmentObject var store: StudyStore
    let source: Source

    var body: some View {
        HStack(spacing: 12) {
            if source.kind.isBook {
                CoverView(source: source).frame(width: 34)
            } else {
                Image(systemName: "rectangle.stack")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(source.title).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if source.kind.isBook {
                    ProgressView(value: source.progress)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        let cards = store.data.cards(in: source.id).count
        let cardText = "\(cards) card\(cards == 1 ? "" : "s")"
        switch source.kind {
        case .deck: return cardText
        case .pdf: return "Page \(source.lastPage + 1) of \(source.pageCount) · \(cardText)"
        case .epub: return "\(Int((source.progress * 100).rounded()))% · \(cardText)"
        }
    }
}

/// Opens a book in its reader, or a deck as its card list.
struct SourceDestination: View {
    @EnvironmentObject var store: StudyStore
    let sourceID: UUID

    var body: some View {
        if let s = store.data.source(sourceID) {
            switch s.kind {
            case .pdf:
                if let url = store.fileURL(for: s) { ReaderView(source: s, url: url) } else { missing }
            case .epub:
                if let root = store.fileURL(for: s), let info = s.epub {
                    EPUBReaderView(source: s, root: root, info: info)
                } else { missing }
            case .deck:
                DeckView(sourceID: s.id)
            }
        } else {
            Text("This book was deleted.").foregroundStyle(.secondary)
        }
    }

    private var missing: some View {
        Text("This book's file is missing. Delete it and import it again.").foregroundStyle(.secondary).padding()
    }
}
