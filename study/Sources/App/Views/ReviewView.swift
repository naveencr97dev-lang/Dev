import SwiftUI
import UIKit

/// A review session: recall the answer, reveal, grade. Cards you miss come back before the end.
struct ReviewView: View {
    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    /// Review one source only, or everything when nil.
    let only: UUID?

    @State private var queue: [UUID] = []
    @State private var started = false
    @State private var revealed = false
    @State private var typed = ""
    @State private var done = 0
    @State private var remembered = 0
    @State private var editing: Card?
    @FocusState private var typing: Bool
    /// What to restore on Undo: the card before the answer, and the session counters.
    @State private var history: [(card: Card, queue: [UUID], done: Int, remembered: Int)] = []
    @State private var leechNotice: Card?

    private var current: Card? {
        guard let id = queue.first else { return nil }
        return store.data.cards.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let card = current {
                    cardView(card)
                } else if started {
                    finished
                } else {
                    ProgressView()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    if current != nil {
                        Text("\(queue.count) left")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(action: undo) { Image(systemName: "arrow.uturn.backward") }
                        .disabled(history.isEmpty)
                        .accessibilityLabel("Undo last answer")
                    if let card = current {
                        Button { editing = card } label: { Image(systemName: "pencil") }
                            .accessibilityLabel("Edit card")
                    }
                }
            }
            .sheet(item: $editing, onDismiss: dropDeleted) { c in CardEditor(card: c, isNew: false) }
            .onAppear(perform: start)
        }
    }

    // MARK: Card

    private func cardView(_ card: Card) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let s = store.data.source(card.sourceID) {
                        Text(s.title + (card.page.map { " · p. \($0)" } ?? ""))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if card.isCloze {
                        Text(clozeText(card, revealed: revealed))
                            .font(.title3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(card.front)
                            .font(.title2.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if revealed {
                        if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("You said").font(.caption).foregroundStyle(.secondary)
                                Text(typed)
                            }
                        }
                        if !card.isCloze {
                            Divider()
                            Text(card.back)
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        TextField("Type your answer (optional)", text: $typed, axis: .vertical)
                            .lineLimit(1...6)
                            .focused($typing)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)

            if let leech = leechNotice {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(store.data.settings.leechAction == .suspend
                         ? "You keep forgetting “\(leech.question)”, so it's suspended. Rewrite it smaller, then unsuspend it."
                         : "You keep forgetting “\(leech.question)”. Try rewriting it smaller.")
                        .font(.footnote)
                        .lineLimit(3)
                    Spacer(minLength: 4)
                    Button("Edit") { editing = store.data.cards.first { $0.id == leech.id }; leechNotice = nil }
                        .font(.footnote.weight(.semibold))
                }
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            footer(card)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private func footer(_ card: Card) -> some View {
        if revealed {
            let preview = store.data.preview(card)
            let now = Date()
            HStack(spacing: 8) {
                ForEach(Rating.allCases, id: \.self) { r in
                    Button {
                        answer(card, r)
                    } label: {
                        VStack(spacing: 2) {
                            Text(r.title).font(.subheadline.weight(.semibold))
                            Text(preview[r].map { intervalLabel(from: now, to: $0.due) } ?? "")
                                .font(.caption2)
                                .monospacedDigit()
                                .opacity(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(tint(r))
                }
            }
        } else {
            Button {
                typing = false
                revealed = true
            } label: {
                Text("Show answer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func tint(_ r: Rating) -> Color {
        switch r {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }

    // MARK: Done

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text(done == 0 ? "Nothing to review" : "Session done")
                .font(.title2.weight(.semibold))
            if done > 0 {
                Text("\(done) answers · \(Int((Double(remembered) / Double(done) * 100).rounded()))% remembered")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text(nextText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
        }
        .padding(32)
    }

    private var nextText: String {
        let tomorrow = store.data.dueTomorrow()
        return tomorrow > 0 ? "\(tomorrow) cards are due tomorrow. Short daily sessions beat long ones."
                            : "Come back tomorrow. Short daily sessions beat long ones."
    }

    // MARK: Logic

    private func start() {
        guard !started else { return }
        queue = store.data.queue(only: only).map(\.id)
        started = true
    }

    /// A card deleted from the editor leaves the session.
    private func dropDeleted() {
        let ids = Set(store.data.cards.map(\.id))
        queue.removeAll { !ids.contains($0) }
        revealed = false
    }

    /// The passage with this card's blank shown as "[…]" (question) or highlighted (answer).
    private func clozeText(_ card: Card, revealed: Bool) -> AttributedString {
        var out = AttributedString()
        for part in Cloze.parts(card.cloze ?? "") {
            if let i = part.index, i == card.clozeIndex {
                var a = AttributedString(revealed ? part.text : "[" + (part.hint ?? "…") + "]")
                a.foregroundColor = .accentColor
                a.font = .title3.weight(.semibold)
                out += a
            } else {
                out += AttributedString(part.text)
            }
        }
        return out
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        store.update { $0.undoReview(restoring: last.card) }
        queue = last.queue
        done = last.done
        remembered = last.remembered
        revealed = false
        typed = ""
        leechNotice = nil
    }

    private func answer(_ card: Card, _ r: Rating) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let now = Date()
        history.append((card, queue, done, remembered))
        if history.count > 20 { history.removeFirst() }
        var updated: Card?
        store.update { updated = $0.review(card.id, rating: r, now: now) }
        leechNotice = (updated?.isLeech == true && !card.isLeech) ? updated : nil
        done += 1
        if r != .again { remembered += 1 }
        queue.removeFirst()
        // Short steps (minutes) come back in this session, at the end of the line.
        if let u = updated, !u.isSuspended, u.due.timeIntervalSince(now) < 20 * 60 {
            queue.append(u.id)
        }
        typed = ""
        revealed = false
    }
}

/// Daily limits and an explanation of how review works.
struct SettingsView: View {
    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("New cards a day: \(store.data.settings.newCardsPerDay)",
                            value: Binding(get: { store.data.settings.newCardsPerDay },
                                           set: { v in store.update { $0.settings.newCardsPerDay = v } }),
                            in: 0...200, step: 5)
                    Picker("Target recall", selection: Binding(
                        get: { store.data.settings.desiredRetention },
                        set: { v in store.update { $0.settings.desiredRetention = v } })) {
                        Text("85% · fewer reviews").tag(0.85)
                        Text("90% · balanced").tag(0.9)
                        Text("95% · more reviews").tag(0.95)
                    }
                } header: {
                    Text("Daily review")
                } footer: {
                    Text("Recall schedules each card with FSRS, a spaced-repetition model: it shows a card again just before you'd forget it. A higher target means shorter gaps and more reviews.")
                }
                Section {
                    Stepper(store.data.settings.leechThreshold == 0 ? "Leeches: off"
                            : "Leech after \(store.data.settings.leechThreshold) lapses",
                            value: Binding(get: { store.data.settings.leechThreshold },
                                           set: { v in store.update { $0.settings.leechThreshold = v } }),
                            in: 0...20)
                    Picker("When a card becomes a leech", selection: Binding(
                        get: { store.data.settings.leechAction },
                        set: { v in store.update { $0.settings.leechAction = v } })) {
                        Text("Suspend it").tag(StudySettings.LeechAction.suspend)
                        Text("Just flag it").tag(StudySettings.LeechAction.flag)
                    }
                    Toggle("Spread review dates", isOn: Binding(
                        get: { store.data.settings.fuzz },
                        set: { v in store.update { $0.settings.fuzz = v } }))
                } header: {
                    Text("Hard cards")
                } footer: {
                    Text("A leech is a card you keep forgetting; it wastes review time until you rewrite it. Spreading dates stops cards you learned together from always coming back together.")
                }
                Section("How to use it") {
                    Text("Read a chunk, close the book in your head, then make a card for what mattered. Ask one thing per card.")
                    Text("In review, answer from memory before you reveal: type it or say it. Grade honestly; Again is useful, not a failure.")
                    Text("Reviews mix your books together on purpose: switching topics makes recall stronger.")
                }
                .font(.subheadline)
                Section {
                    LabeledContent("Version", value: "0.3")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
