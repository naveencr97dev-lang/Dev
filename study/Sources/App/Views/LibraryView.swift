import SwiftUI
import UniformTypeIdentifiers

/// Your sources: imported PDFs and hand-made decks.
struct LibraryView: View {
    @EnvironmentObject var store: StudyStore
    @State private var importing = false
    @State private var naming = false
    @State private var deckName = ""
    @State private var pendingDelete: Source?

    var body: some View {
        NavigationStack {
            List {
                if store.data.sources.isEmpty {
                    Section {
                        Text("Import a PDF book or paper. Read it here, and turn what matters into cards as you go.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(store.data.recentSources) { s in
                    NavigationLink(value: s.id) { SourceRow(source: s) }
                        .swipeActions {
                            Button(role: .destructive) { pendingDelete = s } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: UUID.self) { id in SourceDestination(sourceID: id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { importing = true } label: { Label("Import PDF", systemImage: "doc.badge.plus") }
                        Button { deckName = ""; naming = true } label: { Label("New deck", systemImage: "rectangle.stack.badge.plus") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add")
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType.pdf], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): urls.forEach { store.importPDF(from: $0) }
                case .failure(let error): store.lastError = error.localizedDescription
                }
            }
            .alert("New deck", isPresented: $naming) {
                TextField("Name", text: $deckName)
                Button("Cancel", role: .cancel) {}
                Button("Create") { store.newDeck(deckName) }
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

    private var deleteTitle: String {
        guard let s = pendingDelete else { return "" }
        let n = store.data.cards(in: s.id).count
        return "Delete “\(s.title)” and its \(n) card\(n == 1 ? "" : "s")?"
    }
}

/// One source in a list: icon, title, progress and card count.
struct SourceRow: View {
    @EnvironmentObject var store: StudyStore
    let source: Source

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: source.kind == .pdf ? "book.closed" : "rectangle.stack")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(source.title).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if source.kind == .pdf {
                    ProgressView(value: source.progress)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        let cards = store.data.cards(in: source.id).count
        let cardText = "\(cards) card\(cards == 1 ? "" : "s")"
        guard source.kind == .pdf else { return cardText }
        return "Page \(source.lastPage + 1) of \(source.pageCount) · \(cardText)"
    }
}

/// Opens a PDF in the reader, or a deck as its card list.
struct SourceDestination: View {
    @EnvironmentObject var store: StudyStore
    let sourceID: UUID

    var body: some View {
        if let s = store.data.source(sourceID) {
            if s.kind == .pdf, let url = store.fileURL(for: s) {
                ReaderView(source: s, url: url)
            } else {
                DeckView(sourceID: s.id)
            }
        } else {
            Text("This source was deleted.").foregroundStyle(.secondary)
        }
    }
}
