import SwiftUI

/// Create or edit a card: question-and-answer, or fill-in-the-blank made by tapping words.
struct CardEditor: View {
    enum Kind: Hashable { case basic, cloze }

    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State var card: Card
    let isNew: Bool
    var selectionHint: String? = nil
    @State private var confirmDelete = false
    @State private var pageText = ""
    @State private var kind: Kind = .basic
    @State private var passage = ""
    @State private var hidden: Set<Int> = []
    @State private var separate = true
    @State private var loaded = false

    private var words: [String] { passage.split(whereSeparator: { $0.isWhitespace }).map(String.init) }

    private var canSave: Bool {
        switch kind {
        case .basic:
            return !card.front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !card.back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .cloze:
            return !hidden.isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew || !card.isCloze {
                    Section {
                        Picker("Card type", selection: $kind) {
                            Text("Question").tag(Kind.basic)
                            Text("Fill in the blank").tag(Kind.cloze)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                if kind == .basic { basicFields } else { clozeFields }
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
                if !isNew { statusSection }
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
            .onAppear(perform: load)
            .onChange(of: passage) { _ in if loaded { hidden = [] } }
            .confirmationDialog("Delete this card?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.update { $0.removeCard(card.id) }
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var basicFields: some View {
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
    }

    @ViewBuilder
    private var clozeFields: some View {
        Section {
            TextField("Paste or type a sentence", text: $passage, axis: .vertical)
                .lineLimit(2...8)
        } header: {
            Text("Passage")
        } footer: {
            Text("Keep it to one idea: a sentence or two.")
        }
        Section {
            if words.isEmpty {
                Text("Type a passage above first.").foregroundStyle(.secondary)
            } else {
                WordFlow(spacing: 6) {
                    ForEach(Array(words.enumerated()), id: \.offset) { i, w in
                        Button { toggle(i) } label: {
                            Text(w)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .foregroundStyle(hidden.contains(i) ? Color.white : Color.primary)
                                .background(hidden.contains(i) ? Color.accentColor : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            Toggle("One card per blank", isOn: $separate)
        } header: {
            Text("Tap the words to hide")
        } footer: {
            Text(clozeFooter)
        }
    }

    private var clozeFooter: String {
        guard !hidden.isEmpty else { return "Neighbouring words join into one blank." }
        let text = Cloze.make(words: words, hidden: hidden, separate: separate)
        let n = Cloze.indices(text).count
        return "Preview: " + Cloze.question(text, index: 1) + (n > 1 ? "\n\(n) cards, one blank each." : "")
    }

    private var statusSection: some View {
        Section {
            LabeledContent("Status", value: statusText)
            LabeledContent("Reviews", value: "\(card.reps)")
            LabeledContent("Forgotten", value: "\(card.lapses)×" + (card.isLeech ? " · leech" : ""))
            Toggle("Suspended", isOn: Binding(
                get: { store.data.cards.first { $0.id == card.id }?.isSuspended ?? false },
                set: { v in store.update { $0.setSuspended(card.id, v) } }))
            Button("Reset progress") {
                store.update { $0.resetCard(card.id) }
                dismiss()
            }
            Button("Delete card", role: .destructive) { confirmDelete = true }
        } footer: {
            if card.isLeech {
                Text("You've forgotten this card many times. Rewriting it usually helps more than drilling it: ask one smaller thing, or add a cue.")
            }
        }
    }

    private func toggle(_ i: Int) {
        if hidden.contains(i) { hidden.remove(i) } else { hidden.insert(i) }
    }

    private func load() {
        guard !loaded else { return }
        pageText = card.page.map(String.init) ?? ""
        if let cloze = card.cloze {
            kind = .cloze
            let w = Cloze.hiddenWords(cloze)
            passage = w.words.joined(separator: " ")
            hidden = w.hidden
            separate = w.separate
        } else {
            passage = card.back
        }
        DispatchQueue.main.async { loaded = true }
    }

    private var statusText: String {
        if card.isSuspended { return "Suspended" }
        switch card.state {
        case .new: return "New"
        case .learning, .relearning: return "Learning"
        case .review: return "Due \(card.due.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    private func saveCard() {
        let page = store.data.source(card.sourceID)?.kind == .pdf ? Int(pageText) : nil
        if kind == .cloze {
            let text = Cloze.make(words: words, hidden: hidden, separate: separate)
            let note = card.noteID ?? UUID()
            let source = card.sourceID
            store.update { $0.saveCloze(text, noteID: note, sourceID: source, page: page) }
            // A question card turned into fill-in-the-blank is replaced by the new card(s).
            if !isNew && !card.isCloze { store.update { $0.removeCard(card.id) } }
            dismiss()
            return
        }
        var c = card
        c.front = c.front.trimmingCharacters(in: .whitespacesAndNewlines)
        c.back = c.back.trimmingCharacters(in: .whitespacesAndNewlines)
        c.page = page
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

/// Lays out word chips left to right, wrapping like text.
struct WordFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? 320, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: proposal.width ?? 320, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            for (i, x) in zip(row.items, row.xs) {
                subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row { var items: [Int] = []; var xs: [CGFloat] = []; var y: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        var x: CGFloat = 0
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                let y = rows[rows.count - 1].y + rows[rows.count - 1].height + spacing
                rows.append(Row(y: y))
                x = 0
            }
            rows[rows.count - 1].items.append(i)
            rows[rows.count - 1].xs.append(x)
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            x += size.width + spacing
        }
        return rows
    }
}

/// One card in a list.
struct CardRow: View {
    let card: Card
    var onOpenPage: ((Int) -> Void)? = nil

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(card.question).lineLimit(2)
                Text(card.answer).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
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
        if card.isSuspended { return card.isLeech ? "Leech" : "Suspended" }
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
    enum Filter: String, CaseIterable {
        case all = "All cards", due = "Due today", suspended = "Suspended", leeches = "Leeches", blanks = "Fill in the blank"

        func includes(_ c: Card) -> Bool {
            switch self {
            case .all: return true
            case .due: return !c.isSuspended && StudyData.isDue(c, now: Date())
            case .suspended: return c.isSuspended
            case .leeches: return c.isLeech
            case .blanks: return c.isCloze
            }
        }
    }

    @EnvironmentObject var store: StudyStore
    @State private var search = ""
    @State private var filter: Filter = .all
    @State private var editing: Card?
    @State private var adding: Card?

    private func matches(_ c: Card) -> Bool {
        guard filter.includes(c) else { return false }
        return search.isEmpty || c.question.localizedCaseInsensitiveContains(search) || c.answer.localizedCaseInsensitiveContains(search)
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
                if store.data.cards.isEmpty || !store.data.cards.contains(where: matches) {
                    Text(store.data.cards.isEmpty ? "No cards yet. Open a book in Library and tap Make a card." : "No cards match.")
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $search, prompt: "Search cards")
            .navigationTitle(filter == .all ? "Cards" : filter.rawValue)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter")
                }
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
