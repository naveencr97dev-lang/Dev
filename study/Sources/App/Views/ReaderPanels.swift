import SwiftUI
import UIKit

/// A line in a reader's contents list.
struct ReaderTOCItem: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var level: Int
    /// 0-based PDF page or EPUB chapter.
    var location: Int
    var fragment: String?
}

/// Somewhere to jump to in a book.
struct ReaderTarget: Hashable {
    var location: Int
    var fraction: Double? = nil
    var fragment: String? = nil
    /// Text to find and flash on arrival (search hits and highlights).
    var findText: String? = nil
    var occurrence: Int = 0
}

struct ReaderSearchHit: Identifiable, Hashable {
    let id = UUID()
    var location: Int
    var occurrence: Int
    var snippet: String
    var label: String
    /// What was searched for, to find the match again on the page.
    var query: String? = nil
}

extension HighlightColor {
    var color: Color {
        switch self {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .pink: return .pink
        case .purple: return .purple
        }
    }

    var uiColor: UIColor {
        switch self {
        case .yellow: return UIColor.systemYellow.withAlphaComponent(0.45)
        case .green: return UIColor.systemGreen.withAlphaComponent(0.35)
        case .blue: return UIColor.systemBlue.withAlphaComponent(0.3)
        case .pink: return UIColor.systemPink.withAlphaComponent(0.3)
        case .purple: return UIColor.systemPurple.withAlphaComponent(0.3)
        }
    }
}

/// Contents, bookmarks and highlights of one book, like the panel in most reading apps.
struct ContentsSheet: View {
    enum Tab: Hashable { case contents, bookmarks, highlights }

    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    let source: Source
    let toc: [ReaderTOCItem]
    let currentLocation: Int
    /// "Page 12" or "Chapter title · 40%".
    let label: (Int, Double) -> String
    let onJump: (ReaderTarget) -> Void
    @State private var tab: Tab = .contents
    @State private var editing: Highlight?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $tab) {
                    Text("Contents").tag(Tab.contents)
                    Text("Bookmarks").tag(Tab.bookmarks)
                    Text("Highlights").tag(Tab.highlights)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                switch tab {
                case .contents: contents
                case .bookmarks: bookmarks
                case .highlights: highlights
                }
            }
            .navigationTitle(source.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { h in HighlightEditor(highlight: h, pageLabel: label(h.location, 0)) }
        }
    }

    private func jump(_ t: ReaderTarget) {
        dismiss()
        onJump(t)
    }

    @ViewBuilder
    private var contents: some View {
        if toc.isEmpty {
            empty("This book has no table of contents.")
        } else {
            List(toc) { item in
                Button {
                    jump(ReaderTarget(location: item.location, fragment: item.fragment))
                } label: {
                    HStack {
                        Text(item.title)
                            .fontWeight(item.level == 0 ? .medium : .regular)
                            .padding(.leading, CGFloat(min(item.level, 4)) * 16)
                        Spacer()
                        if item.location == currentLocation {
                            Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(Color.accentColor)
                        }
                        if source.kind == .pdf {
                            Text("\(item.location + 1)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var bookmarks: some View {
        let marks = store.data.bookmarks(in: source.id)
        if marks.isEmpty {
            empty("Tap the bookmark button while reading to save your place.")
        } else {
            List {
                ForEach(marks) { b in
                    Button {
                        jump(ReaderTarget(location: b.location, fraction: b.fraction))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(b.location, b.fraction))
                            Text(b.created.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button(role: .destructive) { store.update { $0.removeBookmark(b.id) } } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var highlights: some View {
        let hs = store.data.highlights(in: source.id)
        if hs.isEmpty {
            empty("Select text while reading, then tap the highlighter.")
        } else {
            List {
                ForEach(hs) { h in
                    Button {
                        jump(ReaderTarget(location: h.location, findText: h.text, occurrence: h.occurrence))
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(h.color.color).frame(width: 4)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(h.text).lineLimit(4)
                                if !h.note.isEmpty {
                                    Text(h.note).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                }
                                Text(label(h.location, 0)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button(role: .destructive) { store.update { $0.removeHighlight(h.id) } } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button { editing = h } label: { Label("Edit", systemImage: "pencil") }
                            .tint(.gray)
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private func empty(_ text: String) -> some View {
        VStack {
            Spacer()
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(32)
            Spacer()
        }
    }
}

/// Note, colour, card and delete for one highlight.
struct HighlightEditor: View {
    @EnvironmentObject var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State var highlight: Highlight
    let pageLabel: String
    @State private var card: Card?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(highlight.text)
                } footer: {
                    Text(pageLabel)
                }
                Section("Colour") {
                    HStack(spacing: 16) {
                        ForEach(HighlightColor.allCases, id: \.self) { c in
                            Button {
                                highlight.color = c
                            } label: {
                                Circle()
                                    .fill(c.color)
                                    .frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: highlight.color == c ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.title)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Note") {
                    TextField("Add a note", text: $highlight.note, axis: .vertical)
                        .lineLimit(2...8)
                }
                Section {
                    Button {
                        card = Card(front: "", back: highlight.text, sourceID: highlight.sourceID,
                                    page: store.data.source(highlight.sourceID)?.kind == .pdf ? highlight.location + 1 : nil)
                    } label: {
                        Label("Make a card from this", systemImage: "plus.rectangle.on.rectangle")
                    }
                    Button("Delete highlight", role: .destructive) {
                        store.update { $0.removeHighlight(highlight.id) }
                        dismiss()
                    }
                }
            }
            .navigationTitle("Highlight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.update { $0.updateHighlight(highlight) }
                        dismiss()
                    }
                }
            }
            .sheet(item: $card) { c in CardEditor(card: c, isNew: true) }
        }
    }
}

/// Search inside a book.
struct SearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let search: (String) async -> [ReaderSearchHit]
    let onPick: (ReaderSearchHit) -> Void
    @State private var query = ""
    @State private var hits: [ReaderSearchHit] = []
    @State private var searching = false
    @State private var searched = ""

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
                } else if !searched.isEmpty && hits.isEmpty {
                    Text("No matches for “\(searched)”.").foregroundStyle(.secondary)
                } else if !hits.isEmpty {
                    Section("\(hits.count)\(hits.count >= 200 ? "+" : "") matches") {
                        ForEach(hits) { h in
                            Button {
                                dismiss()
                                onPick(h)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(h.snippet).font(.subheadline).lineLimit(3)
                                    Text(h.label).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search this book")
            .onSubmit(of: .search) { run() }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return }
        searching = true
        Task {
            let found = await search(q)
            hits = found
            searched = q
            searching = false
        }
    }
}

/// Text size, font, theme, spacing and margins (EPUB); page turn (PDF).
struct AppearanceSheet: View {
    @EnvironmentObject var store: StudyStore
    let isPDF: Bool

    private func binding<V>(_ kp: WritableKeyPath<ReaderSettings, V>) -> Binding<V> {
        Binding(get: { store.data.reader[keyPath: kp] }, set: { v in store.update { $0.reader[keyPath: kp] = v } })
    }

    var body: some View {
        NavigationStack {
            Form {
                if isPDF {
                    Section {
                        Picker("Page turn", selection: binding(\.pdfPageTurn)) {
                            Text("Scroll").tag(ReaderSettings.PageTurn.scroll)
                            Text("Pages").tag(ReaderSettings.PageTurn.pages)
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        Text("Pages turns one page at a time, like a book. Scroll reads as one long strip.")
                    }
                } else {
                    Section {
                        HStack {
                            Button { store.update { $0.reader.smallerText() } } label: {
                                Image(systemName: "textformat.size.smaller").frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .accessibilityLabel("Smaller text")
                            Divider()
                            Text("\(store.data.reader.fontSize)%").monospacedDigit().frame(width: 60)
                            Divider()
                            Button { store.update { $0.reader.biggerText() } } label: {
                                Image(systemName: "textformat.size.larger").frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .accessibilityLabel("Larger text")
                        }
                        .buttonStyle(.borderless)
                    }
                    Section("Theme") {
                        HStack(spacing: 12) {
                            ForEach(ReaderSettings.Theme.allCases, id: \.self) { t in themeSwatch(t) }
                        }
                        .padding(.vertical, 4)
                    }
                    Section("Font") {
                        Picker("Font", selection: binding(\.font)) {
                            Text("Original").tag(ReaderSettings.FontChoice.original)
                            Text("Serif").tag(ReaderSettings.FontChoice.serif)
                            Text("Sans").tag(ReaderSettings.FontChoice.sans)
                            Text("Rounded").tag(ReaderSettings.FontChoice.rounded)
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("Layout") {
                        Picker("Line spacing", selection: binding(\.spacing)) {
                            Text("Compact").tag(ReaderSettings.Spacing.compact)
                            Text("Normal").tag(ReaderSettings.Spacing.normal)
                            Text("Relaxed").tag(ReaderSettings.Spacing.relaxed)
                        }
                        Picker("Margins", selection: binding(\.margins)) {
                            Text("Narrow").tag(ReaderSettings.Margins.narrow)
                            Text("Normal").tag(ReaderSettings.Margins.normal)
                            Text("Wide").tag(ReaderSettings.Margins.wide)
                        }
                        Toggle("Justify text", isOn: binding(\.justify))
                    }
                }
            }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents(isPDF ? [.height(220)] : [.medium, .large])
    }

    private func themeSwatch(_ t: ReaderSettings.Theme) -> some View {
        let selected = store.data.reader.theme == t
        let light = ReaderCSS.palette(t, systemDark: false)
        return Button {
            store.update { $0.reader.theme = t }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if t == .auto {
                        HStack(spacing: 0) {
                            Color.white
                            Color.black
                        }
                    } else {
                        Color(hex: light.background)
                    }
                    Text("Aa")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(t == .auto ? Color.gray : Color(hex: light.text))
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor : Color.gray.opacity(0.4), lineWidth: selected ? 2.5 : 0.5))
                Text(t.rawValue.capitalized).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

extension Color {
    /// "#RRGGBB".
    init(hex: String) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
