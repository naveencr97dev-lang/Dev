import SwiftUI

/// Home: what to review now, what you were reading, and how you're doing.
struct TodayView: View {
    @EnvironmentObject var store: StudyStore
    var openLibrary: () -> Void
    @State private var reviewing = false
    @State private var showSettings = false
    @State private var now = Date()

    private var data: StudyData { store.data }

    var body: some View {
        NavigationStack {
            List {
                reviewSection
                continueSection
                progressSection
                weakSection
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: UUID.self) { id in SourceDestination(sourceID: id) }
            .onAppear { now = Date() }
            .fullScreenCover(isPresented: $reviewing, onDismiss: { now = Date() }) {
                ReviewView(only: nil)
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    // MARK: Sections

    private var reviewSection: some View {
        let queue = data.queue(now: now)
        let due = data.dueCount(now: now)
        let fresh = queue.count - min(due, queue.count)
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                if queue.isEmpty {
                    Text("All caught up")
                        .font(.title2.weight(.semibold))
                    Text(caughtUpDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(queue.count)")
                            .font(.system(size: 44, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(queue.count == 1 ? "card to review" : "cards to review")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(due) due · \(fresh) new · about \(minutes(queue.count)) min")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        reviewing = true
                    } label: {
                        Text("Start review")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var caughtUpDetail: String {
        let tomorrow = data.dueTomorrow(now: now)
        if data.cards.isEmpty { return "Import a book and make cards while you read." }
        if let next = data.nextDue(now: now), Calendar.current.isDateInToday(next) {
            return "Next card in \(intervalLabel(from: now, to: next))."
        }
        return tomorrow > 0 ? "\(tomorrow) cards due tomorrow." : "Nothing due tomorrow. Read on and add cards."
    }

    @ViewBuilder
    private var continueSection: some View {
        let reading = data.recentSources.filter { $0.kind.isBook }.prefix(3)
        Section("Continue reading") {
            if reading.isEmpty {
                Button {
                    openLibrary()
                } label: {
                    Label("Import a PDF or EPUB", systemImage: "doc.badge.plus")
                }
            } else {
                ForEach(Array(reading)) { s in
                    NavigationLink(value: s.id) { SourceRow(source: s) }
                }
            }
        }
    }

    private var progressSection: some View {
        Section("Progress") {
            StatRow(title: "Streak", value: data.streak(now: now) == 1 ? "1 day" : "\(data.streak(now: now)) days",
                    systemImage: "flame")
            StatRow(title: "Read today", value: readText, systemImage: "book")
            StatRow(title: "Reviewed today", value: "\(data.reviewsToday(now: now))", systemImage: "checkmark.circle")
            StatRow(title: "Recall, last 30 days",
                    value: data.retention(now: now).map { "\(Int(($0 * 100).rounded()))%" } ?? "No data yet",
                    systemImage: "brain")
            StatRow(title: "Cards", value: data.suspendedCount > 0 ? "\(data.cards.count) · \(data.suspendedCount) suspended"
                                                                 : "\(data.cards.count)",
                    systemImage: "rectangle.on.rectangle")
        }
    }

    @ViewBuilder
    private var weakSection: some View {
        let weak = data.weakCards(limit: 3)
        if !weak.isEmpty {
            Section {
                ForEach(weak) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.question).lineLimit(2)
                        Text("Forgotten \(c.lapses)×").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Weak spots")
            } footer: {
                Text("Reread these in the source, or rewrite the card so it asks one thing.")
            }
        }
    }

    private var readText: String {
        let m = data.readingToday(now: now) / 60
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }

    private func minutes(_ cards: Int) -> Int { max(1, Int((Double(cards) * 8 / 60).rounded(.up))) }
}

struct StatRow: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Text(value).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}
