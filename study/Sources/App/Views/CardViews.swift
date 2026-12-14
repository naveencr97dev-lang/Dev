import SwiftUI

/// Create or edit a card.
struct CardEditor: View {
    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State var card: Card
    let isNew: Bool
    var selectionHint: String? = nil
    @State private var confirmDelete = false
    @State private var pageText = ""

    private var canSave: Bool {
        !card.front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !card.back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ask one thing", text: $card.front, axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text("Question")
                } footer: {
                    Text("Phrase it as a question you must answer from memory, not a fact to recognise.")
                }
                Section {
                    TextField("The answer, in your own words", text: $card.back, axis: .vertical)
                        .lineLimit(3...10)
                } header: {
                    Text("Answer")
                } footer: {
                    if let selectionHint { Text(selectionHint) }
                }
                Section("Source") {
                    Picker("Book or deck", selection: $card.sourceID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.data.sources) { s in
                            Text(s.title).tag(UUID?.some(s.id))
                        }
                    }
                    if store.data.source(card.sourceID)?.kind == .pdf {
                        TextField("Page", text: $pageText)
                            .keyboardType(.numberPad)
                    }
                }
                if !isNew {
                    Section {
                        LabeledContent("Status", value: statusText)
                        LabeledContent("Reviews", value: "\(card.reps)")
                        LabeledContent("Forgotten", value: "\(card.lapses)×")
                        Button("Reset progress") {
                            store.update { $0.resetCard(card.id) }
                            dismiss()
                        }
                        Button("Delete card", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "New card" : "Edit card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { saveCard() }
                        .disabled(!canSave)
                }
            }
            .onAppear { pageText = card.page.map(String.init) ?? "" }
            .confirmationDialog("Delete this card?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.update { $0.removeCard(card.id) }
                    dismiss()
                }
            }
        }
    }

    private var statusText: String {
        switch card.state {
        case .new: return "New"
        case .learning, .relearning: return "Learning"
        case .review: return "Due \(card.due.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    private func saveCard() {
        var c = card
        c.front = c.front.trimmingCharacters(in: .whitespacesAndNewlines)
        c.back = c.back.trimmingCharacters(in: .whitespacesAndNewlines)
        c.page = store.data.source(c.sourceID)?.kind == .pdf ? Int(pageText) : nil
        if isNew {
            c.created = Date()
            c.due = c.created
            store.update { $0.addCard(c) }
        } else {
            store.update { $0.updateCard(c) }
        }
        dismiss()
    }
}

/// One card in a list.
struct CardRow: View {
    let card: Card
    var onOpenPage: ((Int) -> Void)? = nil

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(card.front).lineLimit(2)
                Text(card.back).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(status).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if let page = card.page {
                    if let onOpenPage {
                        Button("p. \(page)") { onOpenPage(page) }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    } else {
                        Text("p. \(page)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var status: String {
        switch card.state {
        case .new: return "New"
        case .learning, .relearning: return "Learning"
        case .review:
            return card.due <= Date() ? "Due" : "in " + intervalLabel(from: Date(), to: card.due)
        }
    }
}

/// The cards of one source, with a button to review just them.
struct DeckView: View {
    @EnvironmentObject var store: StudyStore
    let sourceID: UUID
    var onOpenPage: ((Int) -> Void)? = nil
    @State private var editing: Card?
    @State private var adding: Card?
    @State private var reviewing = false

    private var cards: [Card] {
        store.data.cards(in: sourceID).sorted { ($0.page ?? 0, $0.created) < ($1.page ?? 0, $1.created) }
    }

    var body: some View {
        let queue = store.data.queue(only: sourceID)
        List {
            Section {
                Button {
                    reviewing = true
                } label: {
                    Label(queue.isEmpty ? "Nothing to review here now" : "Review these · \(queue.count)",
                          systemImage: "play.fill")
                }
                .disabled(queue.isEmpty)
            }
            Section(cards.isEmpty ? "No cards yet" : "\(cards.count) cards") {
                ForEach(cards) { c in
                    Button { editing = c } label: { CardRow(card: c, onOpenPage: onOpenPage) }
                        .foregroundStyle(.primary)
                        .swipeActions {
                            Button(role: .destructive) { store.update { $0.removeCard(c.id) } } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .navigationTitle(store.data.source(sourceID)?.title ?? "Cards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = Card(front: "", back: "", sourceID: sourceID) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New card")
            }
        }
        .sheet(item: $editing) { c in CardEditor(card: c, isNew: false) }
        .sheet(item: $adding) { c in CardEditor(card: c, isNew: true) }
        .fullScreenCover(isPresented: $reviewing) { ReviewView(only: sourceID) }
    }
}

/// Every card, searchable, grouped by source.
struct CardsView: View {
    @EnvironmentObject var store: StudyStore
    @State private var search = ""
    @State private var editing: Card?
    @State private var adding: Card?

    private func matches(_ c: Card) -> Bool {
        search.isEmpty || c.front.localizedCaseInsensitiveContains(search) || c.back.localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.data.recentSources) { s in
                    let cards = store.data.cards(in: s.id).filter(matches)
                    if !cards.isEmpty {
                        Section(s.title) { rows(cards) }
                    }
                }
                let loose = store.data.cards(in: nil).filter(matches)
                if !loose.isEmpty {
                    Section("No source") { rows(loose) }
                }
                if store.data.cards.isEmpty {
                    Text("No cards yet. Open a book in Library and tap Make a card.")
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $search, prompt: "Search cards")
            .navigationTitle("Cards")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        adding = Card(front: "", back: "", sourceID: store.data.recentSources.first?.id)
                    } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New card")
                }
            }
            .sheet(item: $editing) { c in CardEditor(card: c, isNew: false) }
            .sheet(item: $adding) { c in CardEditor(card: c, isNew: true) }
        }
    }

    private func rows(_ cards: [Card]) -> some View {
        ForEach(cards.sorted { $0.created > $1.created }) { c in
            Button { editing = c } label: { CardRow(card: c) }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button(role: .destructive) { store.update { $0.removeCard(c.id) } } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
        }
    }
}
