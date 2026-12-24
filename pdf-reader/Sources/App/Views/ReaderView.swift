import SwiftUI

private struct PageHost: UIViewRepresentable {
    let reader: Reader
    func makeUIView(context: Context) -> UIView { reader.makeView() }
    func updateUIView(_ v: UIView, context: Context) {}
}

/// Opens a book, and swaps a PDF between its text and its original pages.
struct ReaderView: View {
    @EnvironmentObject private var library: Library
    let book: Book
    @State private var reader: Reader?

    init(book: Book, library: Library) { self.book = book }

    var body: some View {
        ZStack {
            if let reader {
                ReadingScreen(reader: reader, switchView: switchView).id(ObjectIdentifier(reader))
            }
        }
        .onAppear { if reader == nil { reader = make() } }
    }

    private func make() -> Reader {
        let now = library.book(book.id) ?? book
        guard now.format == .pdf else { return EPUBReader(book: now, library: library) }
        var asText = now.asText
        if asText == nil, let shelf = library.shelf {
            asText = PrintText.suits(shelf.fileURL(now))
            library.update(now.id) { $0.asText = asText }
        }
        return asText == true ? PDFTextReader(book: now, library: library) : PDFReader(book: now, library: library)
    }

    /// Both views share places and highlights, so you stay on the same page.
    private func switchView() {
        reader?.capture()
        library.flush()
        library.update(book.id) { $0.asText = !($0.asText ?? false) }
        reader = make()
    }
}

/// The page with its bars. Colours follow the page, so the whole screen reads as one surface.
private struct ReadingScreen: View {
    private enum Panel: String, Identifiable { case contents, marks, search, about; var id: String { rawValue } }
    private enum Card { case display, more }

    @EnvironmentObject private var library: Library
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var reader: Reader
    let switchView: () -> Void
    @State private var panel: Panel?
    @State private var card: Card?
    @State private var editing: Highlight?
    @State private var password = ""
    @State private var scrub: Double?
    /// What you last searched for, kept so you can go from result to result.
    @State private var query = ""
    @State private var hits: [SearchHit] = []

    init(reader: Reader, switchView: @escaping () -> Void) {
        _reader = StateObject(wrappedValue: reader)
        self.switchView = switchView
    }

    private var palette: ReaderCSS.Palette { ReaderCSS.palette(library.settings.theme, systemDark: scheme == .dark) }
    private var text: Color { Color(hex: palette.text) }
    private var secondary: Color { Color(hex: palette.secondary) }
    private var bar: Color { Color(hex: palette.bar) }
    private var accent: Color { Color(hex: palette.accent) }
    private var showsBars: Bool { reader.barsVisible && !reader.isLocked }

    var body: some View {
        ZStack {
            Color(hex: palette.background).ignoresSafeArea()
            // The page never moves when the bars show, so your place can't shift.
            PageHost(reader: reader)
            if reader.isLoading { ProgressView().tint(secondary) }
            if let failure = reader.failure {
                ContentUnavailableView("Can't show this", systemImage: "book.closed", description: Text(failure))
                    .background(Color(hex: palette.background))
            }
            if reader.needsPassword { passwordForm }
            if !showsBars, !reader.isLocked, !reader.isLoading, reader.failure == nil { corner }
            if reader.isLocked { lockLayer }
            VStack(spacing: 0) {
                if showsBars { topBar }
                Spacer(minLength: 0).allowsHitTesting(false)
                if showsBars, !reader.hasSelection, let last = reader.history.last { returnButton(last) }
                if reader.hasSelection && !reader.isLocked { selectionBar }
                else if showsBars { bottomBar }
            }
            if let card, showsBars { cardLayer(card) }
        }
        .foregroundStyle(text)
        .tint(accent)
        .preferredColorScheme(library.settings.theme == .auto ? nil : palette.isDark ? .dark : .light)
        .statusBarHidden(!reader.barsVisible)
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
        .onChange(of: reader.barsVisible) { _, on in if !on { card = nil } }
        .onChange(of: reader.tappedHighlight) { _, id in
            if let id, let h = reader.book.highlights.first(where: { $0.id == id }) { editing = h }
            reader.tappedHighlight = nil
        }
        .sheet(item: $panel) { p in
            switch p {
            case .contents: ContentsPanel(reader: reader)
            case .marks: MarksPanel(reader: reader)
            case .search: SearchPanel(reader: reader, query: $query, hits: $hits)
            case .about: BookDetailsView(book: reader.book)
            }
        }
        .sheet(item: $editing) { HighlightEditor(reader: reader, highlight: $0) }
        .alert(item: $library.notice) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    // MARK: Bars

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 19)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            icon("chevron.left", "Library") { dismiss() }
            Text(reader.book.title).font(.headline).lineLimit(1).frame(maxWidth: .infinity)
            icon("textformat.size", "Display") { card = .display }
            icon("ellipsis", "More") { card = .more }
        }
        .padding(.horizontal, 4)
        .background(bar.ignoresSafeArea(edges: [.top, .horizontal]))
    }

    private var bottomBar: some View {
        let place = scrub.map { reader.position(at: $0) }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { panel = .contents } label: {
                    HStack(spacing: 6) {
                        Text(place.map(reader.chapterName) ?? reader.chapter).font(.subheadline.weight(.medium)).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(secondary)
                        Spacer(minLength: 8)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Contents")
                Button { panel = .marks } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark").font(.system(size: 17))
                        let count = reader.book.bookmarks.count + reader.book.highlights.count
                        if count > 0 { Text("\(count)").font(.footnote.weight(.medium)).monospacedDigit() }
                    }
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Notes and bookmarks")
            }
            HStack(spacing: 8) {
                Scrubber(value: scrub ?? reader.progress, marks: reader.book.bookmarks.map { reader.book.share(of: $0.position) },
                         track: secondary.opacity(0.35), fill: accent) { value, done in
                    scrub = value
                    guard done else { return }
                    reader.jump { reader.move(to: reader.position(at: value)) }
                    scrub = nil
                }
                icon("magnifyingglass", "Search") { panel = .search }.padding(.trailing, -12)
            }
            HStack {
                Text(scrub == nil ? reader.left : "")
                Spacer()
                Text(place.map(reader.pageName) ?? reader.pageText).accessibilityIdentifier("place")
            }
            .font(.footnote).foregroundStyle(secondary).monospacedDigit().lineLimit(1).padding(.bottom, 8)
        }
        .padding(.horizontal, 20).padding(.top, 4)
        .background(bar.ignoresSafeArea(edges: [.bottom, .horizontal]))
    }

    private func returnButton(_ last: Position) -> some View {
        Button { reader.goBack() } label: {
            Label(reader.pageName(at: last).components(separatedBy: " of ")[0], systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.medium)).monospacedDigit()
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(bar, in: Capsule())
                .overlay(Capsule().strokeBorder(secondary.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(reader.pageName(at: last))")
        .frame(maxWidth: .infinity, alignment: .trailing).padding(16)
    }

    /// The page's corner: tap to fold it over, as a bookmark.
    private var corner: some View {
        Button { reader.toggleBookmark() } label: {
            Fold()
                .fill(reader.isBookmarked ? accent : .clear)
                .overlay { if !reader.isBookmarked { FoldLine().stroke(secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
                .frame(width: 20, height: 20)
                .frame(width: 44, height: 44, alignment: .topTrailing).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(reader.isBookmarked ? "Remove bookmark" : "Add bookmark")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private var selectionBar: some View {
        HStack(spacing: 4) {
            ForEach(HighlightColor.allCases, id: \.self) { c in
                Button { Task { _ = await reader.highlight(c) } } label: {
                    Circle().fill(c.color).frame(width: 28, height: 28)
                        .overlay { if c == library.settings.highlightColor { Circle().strokeBorder(text, lineWidth: 2) } }
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Highlight \(c.name)")
            }
            Spacer()
            Button("Note") { Task { editing = await reader.highlight(library.settings.highlightColor) } }.frame(minHeight: 44)
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(bar.ignoresSafeArea(edges: [.bottom, .horizontal]))
    }

    // MARK: Cards

    private func cardLayer(_ kind: Card) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.001).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { card = nil }
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton)
            ViewThatFits(in: .vertical) {
                cardBody(kind)
                ScrollView { cardBody(kind) }
            }
            .frame(width: kind == .display ? 340 : 270)
            .background(bar, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(secondary.opacity(0.25)))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
            .padding(.top, 48).padding([.horizontal, .bottom], 12)
        }
    }

    @ViewBuilder private func cardBody(_ kind: Card) -> some View {
        switch kind {
        case .display: DisplayCard(reader: reader, palette: palette, switchView: switchView)
        case .more: moreCard
        }
    }

    private func row(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button { card = nil; action() } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: symbol).foregroundStyle(secondary)
            }
            .padding(.horizontal, 16).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(title)
    }

    private var moreCard: some View {
        VStack(spacing: 0) {
            row(reader.isBookmarked ? "Remove bookmark" : "Add bookmark", reader.isBookmarked ? "bookmark.fill" : "bookmark") { reader.toggleBookmark() }
            Divider()
            row("Table of contents", "list.bullet") { panel = .contents }
            Divider()
            row("Notes & bookmarks", "note.text") { panel = .marks }
            Divider()
            row("Lock page", "lock") { reader.isLocked = true; reader.barsVisible = false }
            Divider()
            row("Share book", "square.and.arrow.up") { if let url = library.shelf?.fileURL(reader.book) { ShareSheet.show([url]) } }
            Divider()
            row("About book", "info.circle") { panel = .about }
        }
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
            .background(bar, in: Capsule())
            .overlay(Capsule().strokeBorder(secondary.opacity(0.3)))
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

private struct Fold: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

private struct FoldLine: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
    }
}

/// How far you are in the book, with a dot for every bookmark. Drag it to move.
private struct Scrubber: View {
    let value: Double
    let marks: [Double]
    let track, fill: Color
    let change: (Double, Bool) -> Void

    var body: some View {
        GeometryReader { g in
            let width = max(1, g.size.width - 16)
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: 3)
                Capsule().fill(fill).frame(width: 8 + width * value, height: 3)
                ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                    Circle().fill(fill).frame(width: 6, height: 6).offset(x: 5 + width * m)
                }
                Circle().fill(fill).frame(width: 16, height: 16).offset(x: width * value)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { change(share($0.location.x, width), false) }
                .onEnded { change(share($0.location.x, width), true) })
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Place in book").accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { d in change(min(1, max(0, value + (d == .increment ? 0.05 : -0.05))), true) }
    }

    private func share(_ x: Double, _ width: Double) -> Double { min(1, max(0, (x - 8) / width)) }
}

/// Everything about how the page looks, in one card.
private struct DisplayCard: View {
    @EnvironmentObject private var library: Library
    @ObservedObject var reader: Reader
    let palette: ReaderCSS.Palette
    let switchView: () -> Void
    @State private var brightness = Double(UIScreen.main.brightness)

    private var secondary: Color { Color(hex: palette.secondary) }
    private var accent: Color { Color(hex: palette.accent) }
    private var isText: Bool { reader is EPUBReader }

    private func set<T>(_ key: WritableKeyPath<ReaderSettings, T>, _ value: T) { library.updateSettings { $0[keyPath: key] = value } }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 48)
    }

    private func option(_ symbol: String, _ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(on ? accent : secondary)
                .frame(width: 44, height: 40)
                .background(on ? accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    var body: some View {
        let s = library.settings
        VStack(spacing: 0) {
            if reader.book.format == .pdf, reader.hasText {
                Picker("View", selection: Binding(get: { isText }, set: { if $0 != isText { switchView() } })) {
                    Text("Text").tag(true)
                    Text("Original pages").tag(false)
                }
                .pickerStyle(.segmented).padding(.vertical, 12)
                Divider()
            }
            if isText {
                row("Font") {
                    Menu {
                        Picker("Font", selection: Binding(get: { s.font }, set: { set(\.font, $0) })) {
                            Text("Serif").tag(ReaderSettings.FontFace.serif)
                            Text("Sans serif").tag(ReaderSettings.FontFace.sans)
                            Text("Rounded").tag(ReaderSettings.FontFace.rounded)
                            if reader.book.format == .epub { Text("Book's own").tag(ReaderSettings.FontFace.original) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text([.serif: "Serif", .sans: "Sans serif", .rounded: "Rounded", .original: "Book's own"][s.font] ?? "Serif")
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .font(.subheadline).frame(minHeight: 44)
                    }
                    .accessibilityLabel("Font")
                }
                Divider()
                row("Alignment") {
                    option("text.justify", "Justified", s.justify) { set(\.justify, true) }
                    option("text.alignleft", "Left", !s.justify) { set(\.justify, false) }
                }
                row("Line spacing") {
                    option("text.justify", "Compact", s.spacing == .compact) { set(\.spacing, .compact) }
                    option("line.3.horizontal", "Normal", s.spacing == .normal) { set(\.spacing, .normal) }
                    option("equal", "Relaxed", s.spacing == .relaxed) { set(\.spacing, .relaxed) }
                }
                row("Margins") {
                    option("rectangle.portrait.inset.filled", "Narrow margins", s.margins == .narrow) { set(\.margins, .narrow) }
                    option("rectangle.portrait", "Normal margins", s.margins == .normal) { set(\.margins, .normal) }
                    option("rectangle.portrait.arrowtriangle.2.inward", "Wide margins", s.margins == .wide) { set(\.margins, .wide) }
                }
            }
            row("Scroll direction") {
                option("arrow.left.and.right", "Pages", reader.isPaged) { set(isText ? \.pagedEPUB : \.pagedPDF, true) }
                option("arrow.up.and.down", "Scroll", !reader.isPaged) { set(isText ? \.pagedEPUB : \.pagedPDF, false) }
            }
            if isText {
                row("Font size") {
                    option("textformat.size.smaller", "Smaller text", false) { set(\.fontSize, max(ReaderSettings.fontSizes.lowerBound, s.fontSize - 10)) }
                    Text("\(s.fontSize)%").font(.subheadline).monospacedDigit().frame(width: 48)
                    option("textformat.size.larger", "Larger text", false) { set(\.fontSize, min(ReaderSettings.fontSizes.upperBound, s.fontSize + 10)) }
                }
            } else {
                Toggle("Trim margins", isOn: Binding(get: { reader.book.trimMargins }, set: { on in
                    library.update(reader.bookID) { $0.trimMargins = on }
                    reader.applyTrim()
                }))
                .font(.subheadline).frame(minHeight: 48)
            }
            if reader.book.format == .epub {
                Toggle("Repair broken text", isOn: Binding(get: { reader.book.repairText }, set: { on in
                    library.update(reader.bookID) { $0.repairText = on }
                    reader.applyRepair()
                }))
                .font(.subheadline).frame(minHeight: 48)
            }
            Divider()
            HStack(spacing: 0) {
                ForEach([ReaderSettings.Theme.light, .sepia, .gray, .dark, .auto], id: \.self) { t in
                    if t != .light { Spacer(minLength: 0) }
                    swatch(t, on: s.theme == t)
                }
            }
            .padding(.vertical, 10)
            HStack(spacing: 12) {
                Image(systemName: "sun.min").foregroundStyle(secondary)
                Slider(value: $brightness, in: 0...1) { Text("Brightness") }
                    .onChange(of: brightness) { _, b in UIScreen.main.brightness = b }
                Image(systemName: "sun.max").foregroundStyle(secondary)
            }
            .frame(minHeight: 48)
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private func swatch(_ t: ReaderSettings.Theme, on: Bool) -> some View {
        let name = [.light: "White", .sepia: "Sepia", .gray: "Gray", .dark: "Black", .auto: "Automatic"][t] ?? ""
        let p = ReaderCSS.palette(t, systemDark: false)
        return Button { set(\.theme, t) } label: {
            ZStack {
                if t == .auto {
                    Image(systemName: "circle.lefthalf.filled").font(.system(size: 22))
                } else {
                    Circle().fill(Color(hex: p.background))
                    Text("A").font(.system(size: 16, design: .serif)).foregroundStyle(Color(hex: p.text))
                }
                Circle().strokeBorder(on ? accent : secondary.opacity(0.4), lineWidth: on ? 2.5 : 1)
            }
            .frame(width: 38, height: 38).frame(width: 46, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Panels

private struct ContentsPanel: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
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
            }
            .listStyle(.plain)
            .navigationTitle("Contents").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear { items = reader.contents() }
    }
}

private struct MarksPanel: View {
    private enum Tab: String, CaseIterable { case highlights = "Highlights", bookmarks = "Bookmarks" }

    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    @State private var tab = Tab.highlights

    private func go(_ action: @escaping () -> Void) {
        reader.jump(action)
        dismiss()
    }

    var body: some View {
        let book = reader.book
        NavigationStack {
            List {
                switch tab {
                case .bookmarks:
                    if book.bookmarks.isEmpty { Text("Tap the top corner of a page to bookmark it.").foregroundStyle(.secondary) }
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
