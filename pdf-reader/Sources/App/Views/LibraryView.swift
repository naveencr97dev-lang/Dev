import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    private enum Filter: Hashable { case all, unfinished, finished, collection(String) }

    @EnvironmentObject private var library: Library
    @AppStorage("sort") private var sort = LibrarySort.recent
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var reading: Book?
    @State private var editing: Book?
    @State private var showImporter = false
    @State private var showLink = false
    @State private var showSettings = false

    private var shown: [Book] {
        let q = query.trimmed
        return sort.sorted(library.books.filter { b in
            switch filter {
            case .all: break
            case .unfinished: if b.finished != nil { return false }
            case .finished: if b.finished == nil { return false }
            case .collection(let c): if !b.collections.contains(c) { return false }
            }
            return q.isEmpty || b.title.localizedStandardContains(q) || (b.author ?? "").localizedStandardContains(q)
        })
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .toolbar { toolbar }
        }
        .sheet(isPresented: $showImporter) {
            FilePicker(types: [.pdf, .epub], multiple: true) { library.importFiles($0) }.ignoresSafeArea()
        }
        .sheet(isPresented: $showLink) { AddLinkView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $editing) { BookDetailsView(book: $0) }
        .fullScreenCover(item: $reading) { ReaderView(book: $0, library: library) }
        // While a book is open its own screen shows notices, as this one is covered.
        .alert(item: Binding(get: { reading == nil ? library.notice : nil }, set: { library.notice = $0 })) {
            Alert(title: Text($0.title), message: Text($0.text))
        }
        .onChange(of: library.collections) { _, all in
            if case .collection(let c) = filter, !all.contains(c) { filter = .all }
        }
    }

    private var title: String {
        switch filter {
        case .all: return "Library"
        case .unfinished: return "Not finished"
        case .finished: return "Finished"
        case .collection(let c): return c
        }
    }

    @ViewBuilder private var content: some View {
        if let error = library.loadError {
            ContentUnavailableView {
                Label("Your library couldn't be opened", systemImage: "exclamationmark.triangle")
            } description: {
                Text("\(error)\nNothing was changed or deleted.")
            } actions: {
                Button("Try Again") { library.load() }.buttonStyle(.borderedProminent)
            }
        } else if library.books.isEmpty && library.jobs.isEmpty {
            ContentUnavailableView {
                Label("No books yet", systemImage: "books.vertical")
            } description: {
                Text("Add a PDF or EPUB from Files or a web link. In Safari, download a book, then share it to Folio.")
            } actions: {
                Button("Choose Files") { showImporter = true }.buttonStyle(.borderedProminent)
                Button("Paste a Link") { showLink = true }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(library.jobs) { JobRow(job: $0) }
                    if shown.isEmpty, library.jobs.isEmpty {
                        Text(query.isEmpty ? "No books here." : "No books match \u{201C}\(query)\u{201D}.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 60)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 16, alignment: .top)], spacing: 20) {
                        ForEach(shown) { book in
                            Button { reading = book } label: { BookCell(book: book) }
                                .buttonStyle(.plain)
                                .contextMenu { menu(for: book) }
                        }
                    }
                }
                .padding(16)
            }
            .searchable(text: $query, prompt: "Title or author")
        }
    }

    @ViewBuilder private func menu(for book: Book) -> some View {
        Button { editing = book } label: { Label("Details", systemImage: "info.circle") }
        Button {
            library.updateDetails(book.id) { $0.finished = $0.finished == nil ? Date() : nil }
        } label: {
            Label(book.finished == nil ? "Mark as Finished" : "Mark as Not Finished", systemImage: "checkmark.circle")
        }
        if let url = library.shelf?.fileURL(book) {
            ShareLink(item: url) { Label("Share Book File", systemImage: "square.and.arrow.up") }
        }
        Button(role: .destructive) { library.delete(book.id) } label: { Label("Delete", systemImage: "trash") }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Show", selection: $filter) {
                    Text("All books").tag(Filter.all)
                    Text("Not finished").tag(Filter.unfinished)
                    Text("Finished").tag(Filter.finished)
                    ForEach(library.collections, id: \.self) { Text($0).tag(Filter.collection($0)) }
                }
                Picker("Sort by", selection: $sort) {
                    Text("Recent").tag(LibrarySort.recent)
                    Text("Title").tag(LibrarySort.title)
                    Text("Author").tag(LibrarySort.author)
                    Text("Date added").tag(LibrarySort.added)
                }
            } label: { Image(systemName: "line.3.horizontal.decrease") }.accessibilityLabel("Show and sort")
            Menu {
                Button { showImporter = true } label: { Label("Choose Files", systemImage: "folder") }
                Button { showLink = true } label: { Label("Paste a Link", systemImage: "link") }
            } label: { Image(systemName: "plus") }.accessibilityLabel("Add books")
        }
    }
}

private struct BookCell: View {
    let book: Book

    private var status: String {
        if book.finished != nil { return "Finished" }
        return book.lastOpened == nil ? "New" : "\(Int((book.progress * 100).rounded(.down)))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(book: book)
            Text(book.title).font(.subheadline.weight(.medium)).lineLimit(2).padding(.top, 2)
            if let author = book.author { Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text("\(status) · \(book.format.rawValue.uppercased())").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("book-\(book.title)")
    }
}

private struct JobRow: View {
    @EnvironmentObject private var library: Library
    let job: Library.Job

    var body: some View {
        HStack(spacing: 12) {
            if let p = job.progress, p > 0, p < 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloading from \(job.name)").font(.subheadline).lineLimit(1)
                    ProgressView(value: p)
                }
            } else {
                ProgressView()
                Text("Adding \(job.name)").font(.subheadline).lineLimit(1)
                Spacer()
            }
            if job.task != nil { Button("Cancel") { library.cancel(job.id) }.font(.subheadline) }
        }
    }
}

struct AddLinkView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var url: URL? { BookSniffer.downloadURL(from: text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://", text: $text)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focused).submitLabel(.go).onSubmit(add)
                    PasteButton(payloadType: String.self) { items in
                        if let first = items.first { Task { @MainActor in text = first } }
                    }
                } footer: {
                    Text("Use the address of the PDF or EPUB file itself. If a link opens a web page, download the book in Safari and share it to Folio.")
                }
            }
            .navigationTitle("Add from a Link").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Download", action: add).disabled(url == nil) }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }

    private func add() {
        guard let url else { return }
        library.download(url)
        dismiss()
    }
}

struct BookDetailsView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @State private var title: String
    @State private var author: String
    @State private var chosen: Set<String>
    @State private var newCollection = ""

    init(book: Book) {
        self.book = book
        _title = State(initialValue: book.title)
        _author = State(initialValue: book.author ?? "")
        _chosen = State(initialValue: Set(book.collections))
    }

    private var all: [String] { Array(Set(library.collections).union(chosen)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    TextField("Author", text: $author)
                }
                Section("Collections") {
                    ForEach(all, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { chosen.contains(name) }, set: { if $0 { chosen.insert(name) } else { chosen.remove(name) } }))
                    }
                    TextField("New collection", text: $newCollection).onSubmit(addCollection)
                }
                Section {
                    LabeledContent("File", value: book.originalName)
                    LabeledContent("Added", value: book.added.formatted(date: .abbreviated, time: .omitted))
                    LabeledContent(book.format == .pdf ? "Pages" : "Chapters", value: "\(book.sectionCount)")
                    LabeledContent("Highlights", value: "\(book.highlights.count)")
                }
            }
            .navigationTitle("Details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(title.trimmed.isEmpty) }
            }
        }
    }

    private func addCollection() {
        if let name = newCollection.trimmed.nilIfEmpty { chosen.insert(name) }
        newCollection = ""
    }

    private func save() {
        addCollection()
        library.updateDetails(book.id) {
            $0.title = title.trimmed
            $0.author = author.trimmed.nilIfEmpty
            $0.collections = chosen.sorted()
        }
        dismiss()
    }
}

struct SettingsView: View {
    private enum Picking { case backup, restore }

    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var picking = Picking.backup
    @State private var showPicker = false
    @State private var showFilePicker = false
    @State private var backupFile: URL?
    @State private var trash: [Book] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if library.isBackingUp {
                        HStack { Text("Working…"); Spacer(); ProgressView() }
                    } else {
                        Button("Save a Backup File") { Task { backupFile = await library.makeBackupFile() } }.disabled(library.books.isEmpty)
                        Button("Restore from a Backup File") { showFilePicker = true }
                    }
                    if let date = library.lastBackup {
                        LabeledContent("Last backup", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                } header: { Text("Backup") } footer: {
                    Text("Deleting Folio deletes its library. Save the backup file outside Folio, such as in iCloud Drive.")
                }
                Section {
                    if library.hasBackupFolder { Button("Back Up Now") { library.backUp(); dismiss() } }
                    Button(library.hasBackupFolder ? "Change Backup Folder" : "Choose Backup Folder") { pick(.backup) }
                    Button("Restore from a Folder") { pick(.restore) }
                } header: { Text("Daily backup") } footer: {
                    Text("Folio backs up to this folder once a day, when you open it. If choosing a folder does nothing, iOS doesn't allow it for the way Folio was signed. Use a backup file instead.")
                }
                .disabled(library.isBackingUp)
                Section("Reading") {
                    Toggle("Keep screen on", isOn: Binding(get: { library.settings.keepAwake }, set: { v in library.updateSettings { $0.keepAwake = v } }))
                }
                Section {
                    if trash.isEmpty { Text("Nothing here").foregroundStyle(.secondary) }
                    ForEach(trash) { book in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(book.title).lineLimit(1)
                                if let d = book.deleted {
                                    Text("Deleted \(d.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Restore") { library.restore(book.id); trash = library.trashed() }.buttonStyle(.borderless)
                        }
                        .swipeActions {
                            Button("Delete Forever", role: .destructive) { library.deleteForever(book.id); trash = library.trashed() }
                        }
                    }
                } header: { Text("Recently Deleted") } footer: { Text("Books are kept for \(Shelf.trashDays) days, with your place and notes.") }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { trash = library.trashed() }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url): if picking == .backup { library.setBackupFolder(url) } else { library.restoreBackup(from: url) }
                case .failure(let error): library.notice = Library.Notice(title: "Couldn't use that folder", text: error.localizedDescription)
                }
                dismiss()
            }
            .sheet(isPresented: $showFilePicker) {
                FilePicker(types: [.zip]) { urls in
                    if let url = urls.first { library.restoreBackup(from: url) }
                    dismiss()
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: Binding(get: { backupFile != nil }, set: { if !$0 { backupFile = nil } })) {
                if let backupFile { ShareSheet(items: [backupFile]) { if $0 { library.backupFileSaved() } } }
            }
        }
    }

    private func pick(_ p: Picking) {
        picking = p
        showPicker = true
    }
}
