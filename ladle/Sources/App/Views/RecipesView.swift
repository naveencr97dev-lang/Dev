import SwiftUI

struct RecipesView: View {
    @EnvironmentObject private var app: AppModel
    enum Order: String, CaseIterable { case newest = "Newest", name = "Name", rating = "Rating", quickest = "Quickest", cooked = "Cooked most" }
    @AppStorage("order") private var order: Order = .newest
    @AppStorage("showsBooks") private var showsBooks = false
    @State private var query = ""
    @State private var tag: String?
    @State private var adding: AddView.Start?
    @State private var opened: [Route] = []
    @State private var showsSettings = false
    @State private var naming: Cookbook?
    @State private var name = ""
    @State private var deleting: Recipe?
    @AppStorage("askedToBackUp") private var asked = 0.0

    enum Route: Hashable { case recipe(UUID), book(UUID) }

    private func sorted(_ r: [Recipe]) -> [Recipe] {
        switch order {
        case .newest: return r.sorted { $0.added > $1.added }
        case .name: return r.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .rating: return r.sorted { $0.rating > $1.rating }
        case .quickest: return r.sorted { ($0.minutes ?? .max) < ($1.minutes ?? .max) }
        case .cooked: return r.sorted { $0.cooked.count > $1.cooked.count }
        }
    }

    var body: some View {
        NavigationStack(path: $opened) {
            ScrollView {
                if app.hasCopiedLink, query.isEmpty { copied.padding(.bottom, 12) }
                if app.kitchen.recipes.isEmpty { welcome } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if query.isEmpty {
                            Picker("Show", selection: $showsBooks) { Text("All recipes").tag(false); Text("Cookbooks").tag(true) }.pickerStyle(.segmented).padding(.horizontal, 16)
                        }
                        if query.isEmpty, needsBackup { reminder }
                        if showsBooks, query.isEmpty { books } else {
                            if query.isEmpty, app.tags.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) { ForEach(app.tags.prefix(20), id: \.self) { t in Chip(text: t, on: tag == t) { tag = tag == t ? nil : t } } }.padding(.horizontal, 16)
                                }
                            }
                            let list = Kitchen.search(sorted(app.kitchen.recipes.filter { tag == nil || $0.tags.contains(tag!) }), query)
                            if list.isEmpty { Empty(icon: "magnifyingglass", title: "No recipes found", text: "Ladle looks in titles, tags and ingredients.").frame(maxWidth: .infinity) }
                            RecipeGrid(recipes: list, opened: $opened, deleting: $deleting)
                        }
                    }.padding(.bottom, 24)
                }
            }
            .background(Theme.paper)
            .navigationTitle("Recipes")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title, tag or ingredient")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { showsSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue) } }
                    } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Sort")
                    Button { adding = .blank } label: { Image(systemName: "plus") }.accessibilityLabel("Add recipe")
                }
            }
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .recipe(let id): RecipeView(id: id)
                case .book(let id): book(id)
                }
            }
        }
        .sheet(item: $adding) { start in
            AddView(start: start) { r in
                adding = nil
                opened = [.recipe(r.id)]
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .onAppear { take(app.incoming) }
        .onChange(of: app.incoming) { _, s in take(s) }
        .alert(naming.map { app.kitchen.cookbooks.contains($0) ? "Rename cookbook" : "New cookbook" } ?? "", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { b in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let n = name.trimmed
                guard !n.isEmpty else { return }
                if let i = app.kitchen.cookbooks.firstIndex(where: { $0.id == b.id }) { app.kitchen.cookbooks[i].name = n } else { app.kitchen.cookbooks.append(Cookbook(n)) }
            }
        }
        .confirmationDialog("Delete “\(deleting?.title ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { r in
            Button("Delete recipe", role: .destructive) { app.delete(r) }
        }
    }

    /// Recipes live only on this phone, so say so now and then: with ten or more, and a month after the last backup or reminder.
    private var needsBackup: Bool {
        let last = max((UserDefaults.standard.object(forKey: "backedUp") as? Date)?.timeIntervalSince1970 ?? 0, asked)
        return app.kitchen.recipes.count >= 10 && Date().timeIntervalSince1970 - last > 30 * 86400
    }

    private var reminder: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep your recipes safe").font(.subheadline.weight(.semibold))
                Text("They're only on this iPhone. Save a backup to iCloud Drive.").font(.footnote)
            }
            Spacer(minLength: 0)
            Button("Back up") { showsSettings = true; asked = Date().timeIntervalSince1970 }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            Button { asked = Date().timeIntervalSince1970 } label: { Image(systemName: "xmark").frame(width: 32, height: 44) }.accessibilityLabel("Not now").foregroundStyle(Theme.soft)
        }.padding(.leading, 12).padding(.vertical, 8).foregroundStyle(Theme.ink).background(Theme.yellow.opacity(0.35)).clipShape(RoundedRectangle(cornerRadius: Theme.radius)).padding(.horizontal, 16)
    }

    /// The link waiting on the clipboard. Only Paste reads it, so iOS doesn't ask for permission.
    private var copied: some View {
        HStack(spacing: 8) {
            Text("Import the link you copied?").font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            PasteButton(payloadType: String.self) { s in DispatchQueue.main.async { app.hidesCopied(); take(s.first) } }.labelStyle(.titleOnly).buttonBorderShape(.capsule)
            Button { app.hidesCopied() } label: { Image(systemName: "xmark").frame(width: 32, height: 44) }.accessibilityLabel("Not now").foregroundStyle(Theme.soft)
        }.padding(.leading, 12).padding(.vertical, 4).foregroundStyle(Theme.ink).background(Theme.sand).clipShape(RoundedRectangle(cornerRadius: Theme.radius)).padding(.horizontal, 16)
    }

    private func take(_ s: String?) {
        guard let s else { return }
        app.incoming = nil
        showsSettings = false
        adding = .text(s)
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Empty(icon: "book", title: "Keep your first recipe", text: "From a website, a video's caption, a photo of a cookbook page, or your own head.")
            Button("Add a recipe") { adding = .blank }.buttonStyle(MainButton())
            Button("Look around with six sample recipes") { app.addSamples() }.frame(minHeight: 44)
        }.padding(24).frame(maxWidth: 420).frame(maxWidth: .infinity)
    }

    private var books: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(app.kitchen.cookbooks) { b in
                let inside = app.kitchen.recipes.filter { $0.cookbooks.contains(b.id) }
                Button { opened.append(.book(b.id)) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 2) {
                            if inside.isEmpty { Theme.sand } else { ForEach(inside.prefix(3)) { Cover(recipe: $0, small: true) } }
                        }.frame(height: 120).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        Text(b.name).font(.headline).foregroundStyle(Theme.ink).lineLimit(1)
                        Text("\(inside.count) recipe\(inside.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(Theme.soft)
                    }
                }.buttonStyle(.plain).accessibilityElement(children: .combine)
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { name = b.name; naming = b }
                    Button("Delete cookbook", systemImage: "trash", role: .destructive) {
                        app.kitchen.cookbooks.removeAll { $0.id == b.id }
                        for r in inside { app.update(r.id) { $0.cookbooks.removeAll { $0 == b.id } } }
                    }
                }
            }
            Button { name = ""; naming = Cookbook("") } label: {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line, lineWidth: 2).frame(height: 120).overlay { Image(systemName: "plus").font(.title2) }
                    Text("New cookbook").font(.headline)
                }.foregroundStyle(Theme.blue)
            }.buttonStyle(.plain)
        }.padding(.horizontal, 16)
    }

    @ViewBuilder private func book(_ id: UUID) -> some View {
        let inside = sorted(app.kitchen.recipes.filter { $0.cookbooks.contains(id) })
        ScrollView {
            if inside.isEmpty { Empty(icon: "book.closed", title: "An empty cookbook", text: "Open a recipe, then choose Cookbooks from its menu.").frame(maxWidth: .infinity) }
            RecipeGrid(recipes: inside, opened: $opened, deleting: $deleting).padding(.vertical, 12)
        }.background(Theme.paper).navigationTitle(app.kitchen.cookbooks.first { $0.id == id }?.name ?? "")
    }
}

struct RecipeGrid: View {
    @EnvironmentObject private var app: AppModel
    let recipes: [Recipe]
    @Binding var opened: [RecipesView.Route]
    @Binding var deleting: Recipe?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(recipes) { r in
                Button { opened.append(.recipe(r.id)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Cover(recipe: r).aspectRatio(1.15, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        // Without a photo, the name is on the cover.
                        if r.photo != nil { Text(r.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading) }
                        HStack(spacing: 6) {
                            if let m = r.minutes { Text(Clock.text(minutes: m)) }
                            if r.rating > 0 { Label("\(r.rating)", systemImage: "star.fill").labelStyle(.titleAndIcon).accessibilityLabel("\(r.rating) stars") }
                            if let s = r.site, r.minutes == nil { Text(s).lineLimit(1) }
                        }.font(.footnote).foregroundStyle(Theme.soft)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityLabel([r.title, r.minutes.map(Clock.text), r.rating > 0 ? "\(r.rating) stars" : nil].compactMap { $0 }.joined(separator: ", ")).accessibilityIdentifier("recipe " + r.title)
                .contextMenu {
                    Button("Add to groceries", systemImage: "basket") { app.shop([(r, 1)]) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = r }
                }
            }
        }.padding(.horizontal, 16)
    }
}
