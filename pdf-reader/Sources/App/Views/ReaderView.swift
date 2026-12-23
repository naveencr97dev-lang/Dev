import SwiftUI

private struct PageHost: UIViewRepresentable {
    let reader: Reader
    func makeUIView(context: Context) -> UIView { reader.makeView() }
    func updateUIView(_ v: UIView, context: Context) {}
}

struct ReaderView: View {
    private enum Panel: String, Identifiable { case contents, search, display; var id: String { rawValue } }

    @EnvironmentObject private var library: Library
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var reader: Reader
    @State private var panel: Panel?
    @State private var editing: Highlight?
    @State private var password = ""
    @State private var scrub: Double?
    /// What you last searched for, kept so you can go from result to result.
    @State private var query = ""
    @State private var hits: [SearchHit] = []

    init(book: Book, library: Library) {
        _reader = StateObject(wrappedValue: book.format == .pdf ? PDFReader(book: book, library: library) : EPUBReader(book: book, library: library))
    }

    private var palette: ReaderCSS.Palette { ReaderCSS.palette(library.settings.theme, systemDark: scheme == .dark) }

    var body: some View {
        ZStack {
            Color(hex: palette.background).ignoresSafeArea()
            // The page never moves when the bars show, so your place can't shift.
            PageHost(reader: reader)
            if reader.isLoading { ProgressView() }
            if let failure = reader.failure {
                ContentUnavailableView("Can't show this", systemImage: "book.closed", description: Text(failure))
                    .background(Color(hex: palette.background))
            }
            if reader.needsPassword { passwordForm }
            if reader.isLocked { lockLayer }
            VStack(spacing: 0) {
                if reader.barsVisible && !reader.isLocked { topBar }
                Spacer(minLength: 0).allowsHitTesting(false)
                if reader.hasSelection && !reader.isLocked { selectionBar }
                else if reader.barsVisible && !reader.isLocked { bottomBar }
            }
        }
        .preferredColorScheme(library.settings.theme == .auto ? nil : palette.isDark ? .dark : .light)
        .persistentSystemOverlays(reader.barsVisible ? .automatic : .hidden)
        .onAppear {
            reader.apply(library.settings, dark: scheme == .dark)
            library.setPlace(reader.place, in: reader.bookID)
            UIApplication.shared.isIdleTimerDisabled = library.settings.keepAwake
        }
        .onDisappear {
            reader.capture()
            reader.close()
            library.flush()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: library.settings) { _, s in reader.apply(s, dark: scheme == .dark) }
        .onChange(of: scheme) { _, s in reader.apply(library.settings, dark: s == .dark) }
        .onChange(of: phase) { _, p in if p != .active { reader.capture(); library.flush() } }
        .onChange(of: reader.tappedHighlight) { _, id in
            if let id, let h = reader.book.highlights.first(where: { $0.id == id }) { editing = h }
            reader.tappedHighlight = nil
        }
        .sheet(item: $panel) { p in
            switch p {
            case .contents: ContentsPanel(reader: reader)
            case .search: SearchPanel(reader: reader, query: $query, hits: $hits)
            case .display: DisplayPanel(reader: reader)
            }
        }
        .sheet(item: $editing) { HighlightEditor(reader: reader, highlight: $0) }
        .alert(item: $library.notice) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    // MARK: Bars

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 18)).frame(width: 44, height: 44) }
            .accessibilityLabel(label)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            icon("chevron.left", "Library") { dismiss() }
            Text(reader.book.title).font(.subheadline.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            icon(reader.isBookmarked ? "bookmark.fill" : "bookmark", reader.isBookmarked ? "Remove bookmark" : "Add bookmark") { reader.toggleBookmark() }
            icon("list.bullet", "Contents") { panel = .contents }
            icon("magnifyingglass", "Search") { panel = .search }
            icon("textformat.size", "Display") { panel = .display }
            icon("lock.open", "Lock page") { reader.isLocked = true; reader.barsVisible = false }
        }
        .padding(.horizontal, 4)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var bottomBar: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(get: { scrub ?? reader.progress }, set: { scrub = $0 }), in: 0...1) { dragging in
                guard !dragging, let s = scrub else { return }
                reader.jump { reader.move(to: reader.position(at: s)) }
                scrub = nil
            }
            .accessibilityLabel("Place in book")
            HStack {
                if !reader.history.isEmpty {
                    Button { reader.goBack() } label: { Label("Back", systemImage: "arrow.uturn.backward") }
                }
                Spacer()
                Text(scrub.map { reader.book.sectionName(reader.position(at: $0).section) } ?? reader.label)
                    .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).accessibilityIdentifier("place")
            }
            .font(.footnote).frame(minHeight: 28)
        }
        .padding(.horizontal, 16).padding(.top, 4)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var selectionBar: some View {
        HStack(spacing: 4) {
            ForEach(HighlightColor.allCases, id: \.self) { c in
                Button { Task { _ = await reader.highlight(c) } } label: {
                    Circle().fill(c.color).frame(width: 28, height: 28)
                        .overlay { if c == library.settings.highlightColor { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Highlight \(c.name)")
            }
            Spacer()
            Button("Note") { Task { editing = await reader.highlight(library.settings.highlightColor) } }.frame(minHeight: 44)
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// Sits over the page so stray touches do nothing. Only these buttons work.
    private var lockLayer: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture {}
            HStack(spacing: 0) {
                icon("chevron.left", "Previous page") { reader.turn(-1) }
                icon("lock.fill", "Unlock page") { reader.isLocked = false; reader.barsVisible = true }
                icon("chevron.right", "Next page") { reader.turn(1) }
            }
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 8)
        }
    }

    private var passwordForm: some View {
        VStack(spacing: 12) {
            Text("This PDF needs a password").font(.headline)
            SecureField("Password", text: $password).textFieldStyle(.roundedBorder).onSubmit(unlock)
            Button("Open", action: unlock).buttonStyle(.borderedProminent).disabled(password.isEmpty)
        }
        .padding(24).frame(maxWidth: 340)
    }

    private func unlock() {
        reader.unlock(password)
        password = ""
    }
}

// MARK: - Panels

private struct ContentsPanel: View {
    private enum Tab: String, CaseIterable { case contents = "Contents", bookmarks = "Bookmarks", highlights = "Highlights" }

    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    @State private var tab = Tab.contents
    @State private var items: [ContentsItem] = []
    @State private var pageText = ""

    private func go(_ action: @escaping () -> Void) {
        reader.jump(action)
        dismiss()
    }

    var body: some View {
        let book = reader.book
        NavigationStack {
            List {
                switch tab {
                case .contents:
                    if book.format == .pdf {
                        HStack {
                            TextField("Go to page (1–\(book.sectionCount))", text: $pageText).keyboardType(.numberPad)
                            Button("Go") {
                                if let n = Int(pageText) { go { reader.move(to: Position(section: min(max(n, 1), book.sectionCount) - 1)) } }
                            }.disabled(Int(pageText) == nil)
                        }
                    }
                    if items.isEmpty { Text("This book has no table of contents.").foregroundStyle(.secondary) }
                    ForEach(items) { item in
                        Button { go { reader.open(item) } } label: {
                            HStack {
                                Text(item.title).padding(.leading, CGFloat(min(item.level, 5)) * 16)
                                Spacer()
                                if book.format == .pdf { Text("\(item.section + 1)").foregroundStyle(.secondary).monospacedDigit() }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                case .bookmarks:
                    if book.bookmarks.isEmpty { Text("Tap the bookmark while reading to save a place.").foregroundStyle(.secondary) }
                    ForEach(book.sortedBookmarks) { b in
                        Button(b.label) { go { reader.move(to: b.position) } }.foregroundStyle(.primary)
                            .swipeActions { Button("Delete", role: .destructive) { library.update(book.id) { $0.removeBookmark(b.id) } } }
                    }
                case .highlights:
                    if book.highlights.isEmpty { Text("Select text while reading, then tap a colour.").foregroundStyle(.secondary) }
                    ForEach(book.sortedHighlights) { h in
                        Button { go { reader.open(h) } } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(h.color.color).frame(width: 10, height: 10).padding(.top, 6).accessibilityLabel(h.color.name)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(h.quote).lineLimit(4)
                                    if !h.note.isEmpty { Text(h.note).font(.subheadline).foregroundStyle(.secondary) }
                                    Text(book.sectionName(h.section)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                library.update(book.id) { $0.removeHighlight(h.id) }
                                reader.drawHighlights()
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                }
                ToolbarItem(placement: .bottomBar) {
                    if tab == .highlights, !book.highlights.isEmpty {
                        Button { ShareSheet.show([book.notebookMarkdown()]) } label: { Label("Export Highlights", systemImage: "square.and.arrow.up") }.labelStyle(.titleAndIcon)
                    }
                }
            }
        }
        .onAppear { items = reader.contents() }
    }
}

private struct SearchPanel: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    @Binding var query: String
    @Binding var hits: [SearchHit]
    @State private var searching = false
    @State private var searched = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                if searching { HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) } }
                else if searched && hits.isEmpty {
                    Text(reader.book.format == .pdf ? "Nothing found. Scanned PDFs are pictures, so their words can't be searched." : "Nothing found.")
                        .foregroundStyle(.secondary)
                } else if hits.count >= 300 { Text("Showing the first 300 matches.").foregroundStyle(.secondary) }
                ForEach(Array(hits.enumerated()), id: \.offset) { _, hit in
                    Button { reader.jump { reader.open(hit) }; dismiss() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.snippet).lineLimit(3)
                            Text(reader.book.sectionName(hit.section)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search in this book")
            .onSubmit(of: .search, run)
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onDisappear { task?.cancel() }
    }

    private func run() {
        task?.cancel()
        hits = []
        searching = true
        task = Task {
            let found = await reader.search(query)
            if Task.isCancelled { return }
            hits = found
            searching = false
            searched = true
        }
    }
}

private struct DisplayPanel: View {
    @EnvironmentObject private var library: Library
    @ObservedObject var reader: Reader

    private func setting<T>(_ key: WritableKeyPath<ReaderSettings, T>) -> Binding<T> {
        Binding(get: { library.settings[keyPath: key] }, set: { v in library.updateSettings { $0[keyPath: key] = v } })
    }

    var body: some View {
        let isPDF = reader.book.format == .pdf
        Form {
            Picker("Page colour", selection: setting(\.theme)) {
                Text("Automatic").tag(ReaderSettings.Theme.auto)
                Text("White").tag(ReaderSettings.Theme.light)
                Text("Sepia").tag(ReaderSettings.Theme.sepia)
                if !isPDF { Text("Gray").tag(ReaderSettings.Theme.gray) }
                Text("Black").tag(ReaderSettings.Theme.dark)
            }
            Picker("Move through the book", selection: setting(isPDF ? \.pagedPDF : \.pagedEPUB)) {
                Text("Scroll").tag(false)
                Text("Pages").tag(true)
            }
            if isPDF {
                Section {
                    Toggle("Trim margins", isOn: Binding(get: { reader.book.trimMargins }, set: { on in
                        library.update(reader.bookID) { $0.trimMargins = on }
                        reader.applyTrim()
                    }))
                } footer: { Text("Hides the blank edges so the text is larger. Remembered for this book; the file isn't changed.") }
            } else {
                Stepper("Text size: \(library.settings.fontSize)%", value: setting(\.fontSize), in: ReaderSettings.fontSizes, step: 10)
                Picker("Font", selection: setting(\.font)) {
                    Text("Book's own").tag(ReaderSettings.FontFace.original)
                    Text("Serif").tag(ReaderSettings.FontFace.serif)
                    Text("Sans serif").tag(ReaderSettings.FontFace.sans)
                    Text("Rounded").tag(ReaderSettings.FontFace.rounded)
                }
                Picker("Line spacing", selection: setting(\.spacing)) {
                    ForEach(ReaderSettings.Spacing.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Picker("Margins", selection: setting(\.margins)) {
                    ForEach(ReaderSettings.Margins.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Toggle("Justify text", isOn: setting(\.justify))
                Section {
                    Toggle("Repair broken text", isOn: Binding(get: { reader.book.repairText }, set: { on in
                        library.update(reader.bookID) { $0.repairText = on }
                        reader.applyRepair()
                    }))
                } footer: { Text("For books converted from print: joins split lines and words, and hides page numbers and headers. Other books look the same. The file isn't changed.") }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

private struct HighlightEditor: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    let highlight: Highlight
    @State private var note: String
    @State private var color: HighlightColor

    init(reader: Reader, highlight: Highlight) {
        self.reader = reader
        self.highlight = highlight
        _note = State(initialValue: highlight.note)
        _color = State(initialValue: highlight.color)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(highlight.quote).lineLimit(6).textSelection(.enabled) }
                Section { TextField("Note", text: $note, axis: .vertical).lineLimit(3...10) }
                Section {
                    Picker("Colour", selection: $color) { ForEach(HighlightColor.allCases, id: \.self) { Text($0.name).tag($0) } }
                    Button("Delete Highlight", role: .destructive) {
                        library.update(reader.bookID) { $0.removeHighlight(highlight.id) }
                        reader.drawHighlights()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Highlight").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(note != highlight.note)
    }

    private func save() {
        library.update(reader.bookID) {
            guard let i = $0.highlights.firstIndex(where: { $0.id == highlight.id }) else { return }
            $0.highlights[i].note = note.trimmed
            $0.highlights[i].color = color
            $0.highlights[i].modified = Date()
        }
        reader.drawHighlights()
        dismiss()
    }
}
