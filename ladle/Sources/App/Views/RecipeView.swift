import SwiftUI

struct RecipeView: View {
    let id: UUID
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var servings: Double?
    @State private var ticked: Set<UUID> = []
    @State private var cooking = false
    @State private var editing = false
    @State private var planning = false
    @State private var asking = false
    @State private var choosingBooks = false
    @State private var explains = false
    @State private var shared: Shared?
    @State private var deleting = false

    var body: some View {
        if let r = app.recipe(id) { content(r) } else { Color.clear.onAppear { dismiss() } }
    }

    private func content(_ r: Recipe) -> some View {
        let scale = (servings ?? r.servings) / r.servings
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if r.photo != nil { Cover(recipe: r).frame(height: 260).clipShape(RoundedRectangle(cornerRadius: Theme.radius)) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(r.title).font(Theme.title(.title)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 12) {
                        if let m = r.minutes { Label(Clock.text(minutes: m), systemImage: "clock") }
                        if let s = r.site, let u = r.link.flatMap({ URL(string: $0) }) { Link(destination: u) { Label(s, systemImage: "link").lineLimit(1) }.foregroundStyle(Theme.blue) }
                    }.font(.subheadline).foregroundStyle(Theme.soft)
                    Stars(rating: Binding(get: { r.rating }, set: { n in app.update(id) { $0.rating = n } }))
                }
                let linkOnly = r.ingredients.isEmpty && r.steps.isEmpty
                if linkOnly {
                    Text("Only the link is saved. Open it to cook from it, or add the recipe with Edit.").foregroundStyle(Theme.soft)
                    if let u = r.link.flatMap({ URL(string: $0) }) { Link("Open the link", destination: u).buttonStyle(MainButton()) }
                } else {
                Button { cooking = true } label: { Label("Start cooking", systemImage: "play.fill") }.buttonStyle(MainButton()).disabled(r.steps.isEmpty)
                HStack(spacing: 8) {
                    Button { app.shop([(r, scale)]) } label: { Label("Groceries", systemImage: "basket").frame(maxWidth: .infinity) }.accessibilityIdentifier("shop")
                    Button { planning = true } label: { Label("Plan", systemImage: "calendar").frame(maxWidth: .infinity) }.accessibilityIdentifier("plan")
                }.buttonStyle(QuietButton()).lineLimit(1).minimumScaleFactor(0.6)
                ingredients(r, scale)
                steps(r)
                nutrition(r)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Notes").font(Theme.title(.title3))
                    TextField("What you'd change next time", text: Binding(get: { r.notes }, set: { t in app.update(id) { $0.notes = t } }), axis: .vertical).padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    if let last = r.cooked.last { Text("Cooked \(r.cooked.count) time\(r.cooked.count == 1 ? "" : "s"), last on \(last.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(Theme.soft) }
                }
            }.padding(16).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.ink).background(Theme.paper).navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if Smart.isReady { Button { asking = true } label: { Image(systemName: "questionmark.bubble") }.accessibilityLabel("Ask about this recipe") }
                Menu {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Button("Cookbooks", systemImage: "book.closed") { choosingBooks = true }
                    Button("Share", systemImage: "square.and.arrow.up") { shared = Shared(items: [r.plainText(scale: scale, system: app.system)]) }
                    Button("Print or save as PDF", systemImage: "printer") { PrintJob.run(r, scale: scale, system: app.system) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More")
            }
        }
        .fullScreenCover(isPresented: $cooking) { CookView(recipe: r, scale: scale) }
        .sheet(isPresented: $editing) { NavigationStack { EditView(recipe: r) { app.put($0); app.flush() } } }
        .sheet(isPresented: $planning) { PlanPicker(recipe: r, servings: servings ?? r.servings).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $asking) { AskView(recipe: r, system: app.system).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $choosingBooks) { BookPicker(id: id).presentationDetents([.medium, .large]) }
        .sheet(item: $shared) { ShareSheet(items: $0.items) }
        .confirmationDialog("Delete “\(r.title)”?", isPresented: $deleting, titleVisibility: .visible) { Button("Delete recipe", role: .destructive) { app.delete(r) } }
    }

    private func ingredients(_ r: Recipe, _ scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Ingredients").font(Theme.title(.title3))
                Spacer()
                Menu {
                    Picker("Units", selection: $app.system) { Text("As written").tag(UnitSystem.original); Text("Metric").tag(UnitSystem.metric); Text("US").tag(UnitSystem.us) }
                } label: { Label(app.system == .original ? "Units" : app.system == .metric ? "Metric" : "US", systemImage: "arrow.left.arrow.right").font(.subheadline.weight(.medium)).frame(minHeight: 44) }.accessibilityIdentifier("units")
            }
            HStack(spacing: 8) {
                let n = servings ?? r.servings
                Button { servings = max(1, (n - 1).rounded(.up)) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }.disabled(n <= 1).accessibilityLabel("Fewer servings")
                Text("\(Amount(n).text) serving\(n == 1 ? "" : "s")").font(.headline).monospacedDigit().frame(minWidth: 96)
                Button { servings = min(200, (n + 1).rounded(.down)) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }.accessibilityLabel("More servings")
                Spacer()
                if scale != 1 { Button("Reset") { servings = nil }.font(.subheadline).frame(minHeight: 44).padding(.trailing, 12) }
            }.background(Theme.sand).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            if let y = r.yield { Text(scale == 1 ? "Makes \(y)" : "The recipe as written makes \(y)").font(.footnote).foregroundStyle(Theme.soft) }
            VStack(spacing: 0) {
                ForEach(r.ingredients) { l in
                    if l.isHeading { Text(l.text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16).padding(.bottom, 4) } else {
                        IngredientRow(line: l, scale: scale, on: ticked.contains(l.id)) { if ticked.remove(l.id) == nil { ticked.insert(l.id) } }
                        Divider().overlay(Theme.line)
                    }
                }
            }
        }
    }

    private func steps(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Method").font(Theme.title(.title3))
            if r.steps.isEmpty { Text("No steps yet. Add them with Edit.").foregroundStyle(Theme.soft) }
            let numbers = Dictionary(uniqueKeysWithValues: r.steps.filter { !$0.isHeading }.enumerated().map { ($1.id, $0 + 1) })
            ForEach(r.steps) { s in
                if s.isHeading { Text(s.text).font(.headline) } else {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(numbers[s.id] ?? 0)").font(Theme.title(.title3)).foregroundStyle(Theme.blue).frame(minWidth: 24, alignment: .leading)
                        Text(Measures.temperatures(s.text, system: app.system)).lineSpacing(3)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private func nutrition(_ r: Recipe) -> some View {
        let e = r.estimate
        // A site's figures for a loaf are often for a slice, so they're used only when the servings are people.
        if let n = r.yield == nil ? r.published ?? (e.isUseful ? e.perServing : nil) : (e.isUseful ? e.perServing : nil) {
            let own = r.published == nil || r.yield != nil
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Nutrition").font(Theme.title(.title3))
                    Spacer()
                    Text(r.yield == nil ? "per serving" : "per 1 of \(r.yield!)").font(.subheadline).foregroundStyle(Theme.soft)
                }
                HStack(spacing: 20) {
                    ring(n).frame(width: 96, height: 96)
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        fact("Protein", n.protein, Theme.tiles[3]); fact("Carbs", n.carbs, Theme.yellow); fact("Fat", n.fat, Theme.tiles[1]); fact("Fibre", n.fibre, nil)
                    }
                }
                if own {
                    Button(explains ? "Hide how this was worked out" : e.missed.isEmpty ? "Estimate. How was this worked out?" : "Estimate without \(e.missed.count) ingredient\(e.missed.count == 1 ? "" : "s"). Which?") { explains.toggle() }.font(.footnote).frame(minHeight: 44)
                    if explains {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(e.missed, id: \.self) { Text("Not counted: \($0)") }
                            ForEach(Array(e.counted.enumerated()), id: \.offset) { _, c in HStack { Text(c.line).lineLimit(1); Spacer(); Text("\(Int(c.grams.rounded())) g, \(Int(c.kcal.rounded())) kcal").monospacedDigit() } }
                            Text("Typical values for raw ingredients, for the whole recipe. Brands differ. Not for medical use.").padding(.top, 4)
                        }.font(.footnote).foregroundStyle(Theme.soft)
                    }
                } else { Text("Figures from \(r.site ?? "the recipe").").font(.footnote).foregroundStyle(Theme.soft) }
            }.padding(16).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }

    private func ring(_ n: Nutrition) -> some View {
        let parts = [(n.protein * 4, Theme.tiles[3]), (n.carbs * 4, Theme.yellow), (n.fat * 9, Theme.tiles[1])], all = max(1, parts.reduce(0) { $0 + $1.0 })
        return ZStack {
            ForEach(0..<3, id: \.self) { i in
                let from = parts[..<i].reduce(0) { $0 + $1.0 } / all
                Circle().trim(from: from, to: from + parts[i].0 / all).stroke(parts[i].1, style: StrokeStyle(lineWidth: 10)).rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) { Text("\(Int(n.kcal.rounded()))").font(.title3.weight(.semibold)).monospacedDigit(); Text("kcal").font(.caption).foregroundStyle(Theme.soft) }
        }.padding(5).accessibilityElement().accessibilityLabel("\(Int(n.kcal.rounded())) calories")
    }

    private func fact(_ name: String, _ v: Double, _ c: Color?) -> some View {
        GridRow {
            HStack(spacing: 8) { Circle().fill(c ?? .clear).frame(width: 10, height: 10); Text(name).foregroundStyle(Theme.soft) }
            Text("\(Int(v.rounded())) g").fontWeight(.semibold).monospacedDigit().gridColumnAlignment(.trailing)
        }.font(.subheadline)
    }
}

struct IngredientRow: View {
    @EnvironmentObject private var app: AppModel
    let line: Line, scale: Double, on: Bool, tap: () -> Void
    var body: some View {
        let (amount, rest) = Ingredient(line.text).parts(scale: scale, system: app.system)
        Button(action: tap) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.blue : Theme.soft)
                (Text(amount).fontWeight(.semibold) + Text(amount.isEmpty ? rest : " " + rest)).strikethrough(on).foregroundStyle(on ? Theme.soft : Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }.padding(.vertical, 11).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Stars: View {
    @Binding var rating: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { n in
                Button { rating = rating == n ? 0 : n } label: { Image(systemName: n <= rating ? "star.fill" : "star").foregroundStyle(n <= rating ? Theme.dynamic(0xE0A800, 0xE9BE3C) : Theme.soft).frame(width: 36, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("\(n) star\(n == 1 ? "" : "s")").accessibilityAddTraits(n == rating ? .isSelected : [])
            }
        }.padding(.leading, -8)
    }
}

struct BookPicker: View {
    let id: UUID
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack {
            List {
                ForEach(app.kitchen.cookbooks) { b in
                    let on = app.recipe(id)?.cookbooks.contains(b.id) ?? false
                    Button { app.update(id) { if on { $0.cookbooks.removeAll { $0 == b.id } } else { $0.cookbooks.append(b.id) } } } label: {
                        HStack { Text(b.name).foregroundStyle(Theme.ink); Spacer(); if on { Image(systemName: "checkmark") } }
                    }.accessibilityAddTraits(on ? .isSelected : [])
                }
                HStack {
                    TextField("New cookbook", text: $name).onSubmit(add)
                    Button("Add", action: add).disabled(name.trimmed.isEmpty)
                }
            }.navigationTitle("Cookbooks").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }
    }
    private func add() {
        guard !name.trimmed.isEmpty else { return }
        let b = Cookbook(name.trimmed)
        app.kitchen.cookbooks.append(b)
        app.update(id) { $0.cookbooks.append(b.id) }
        name = ""
    }
}

struct AskView: View {
    @StateObject private var helper: Smart.Helper
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    init(recipe: Recipe, system: UnitSystem) { _helper = StateObject(wrappedValue: Smart.Helper(recipe, system: system)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if helper.said.isEmpty {
                        Flow { ForEach(["What can I prepare ahead?", "What goes well with it?", "How do I store leftovers?", "How can I make it milder?"], id: \.self) { q in Chip(text: q, on: false) { ask(q) } } }
                    }
                    ForEach(Array(helper.said.enumerated()), id: \.offset) { _, s in
                        VStack(alignment: .leading, spacing: 6) { Text(s.question).font(.headline); if let a = s.answer { Text(a) } else { ProgressView() } }
                    }
                    Text("Answers come from Apple's model on your iPhone and can be wrong.").font(.footnote).foregroundStyle(Theme.soft)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Ask about this recipe", text: $question).onSubmit { ask(question) }.padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    Button { ask(question) } label: { Image(systemName: "arrow.up").font(.headline).frame(width: 44, height: 44).background(Theme.blue).foregroundStyle(Theme.onBlue).clipShape(Circle()) }.disabled(question.trimmed.isEmpty || helper.isThinking).accessibilityLabel("Ask")
                }.padding(12).background(Theme.paper)
            }
            .background(Theme.paper).navigationTitle("Ask").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }
    }
    private func ask(_ q: String) {
        guard !q.trimmed.isEmpty, !helper.isThinking else { return }
        question = ""
        Task { await helper.ask(q.trimmed) }
    }
}

/// The system print screen, which can also save a PDF.
enum PrintJob {
    @MainActor static func run(_ r: Recipe, scale: Double, system: UnitSystem) {
        let c = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = r.title
        c.printInfo = info
        let text = NSMutableAttributedString(string: r.plainText(scale: scale, system: system), attributes: [.font: UIFont(descriptor: UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body).withDesign(.serif)!, size: 12)])
        text.addAttribute(.font, value: UIFont(descriptor: UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title1).withDesign(.serif)!, size: 20), range: NSRange(location: 0, length: (r.title as NSString).length))
        let f = UISimpleTextPrintFormatter(attributedText: text)
        f.perPageContentInsets = UIEdgeInsets(top: 54, left: 54, bottom: 54, right: 54)
        c.printFormatter = f
        c.present(animated: true)
    }
}
