import SwiftUI

struct GroceriesView: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage("byRecipe") private var byRecipe = false
    @State private var new = ""
    @State private var shared: Shared?
    @State private var clearing = false
    @FocusState private var typing: Bool

    var body: some View {
        let all = Groceries.items(app.kitchen.groceries, system: app.system), open = all.filter { !$0.done }, done = all.filter(\.done)
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Add something", text: $new).focused($typing).submitLabel(.done).onSubmit(add).accessibilityIdentifier("grocery")
                        if !new.trimmed.isEmpty { Button("Add", action: add).buttonStyle(.borderless) }
                    }
                }.listRowBackground(Theme.card)
                if all.isEmpty {
                    Empty(icon: "basket", title: "Nothing to buy", text: "Add a recipe's ingredients with its Groceries button, or a whole week from the meal plan.").frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
                if byRecipe {
                    ForEach(recipes, id: \.id) { r in
                        Section {
                            ForEach(Groceries.items(app.kitchen.groceries.filter { $0.recipe == r.id && !$0.done }, system: app.system)) { row($0) }
                        } header: {
                            HStack {
                                Text(r.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).textCase(nil)
                                Spacer()
                                if r.id != nil { Button("Remove") { app.kitchen.groceries.removeAll { $0.recipe == r.id } }.font(.footnote).textCase(nil).accessibilityLabel("Remove \(r.title)") }
                            }
                        }.listRowBackground(Theme.card)
                    }
                } else {
                    ForEach(Aisle.allCases, id: \.self) { a in
                        let items = open.filter { $0.aisle == a && !$0.isStaple }
                        if !items.isEmpty { Section { ForEach(items) { row($0) } } header: { head(a.rawValue) }.listRowBackground(Theme.card) }
                    }
                    let staples = open.filter(\.isStaple)
                    if !staples.isEmpty { Section { ForEach(staples) { row($0) } } header: { head("Check at home first") }.listRowBackground(Theme.card) }
                }
                if !done.isEmpty { Section { ForEach(done) { row($0) } } header: { head("In the basket") }.listRowBackground(Theme.card) }
            }
            .listStyle(.insetGrouped).listSectionSpacing(12).scrollContentBackground(.hidden).background(Theme.paper).scrollDismissesKeyboard(.immediately)
            .navigationTitle("Groceries")
            .toolbar {
                Menu {
                    Picker("Group by", selection: $byRecipe) { Label("By aisle", systemImage: "cart").tag(false); Label("By recipe", systemImage: "book").tag(true) }
                    Divider()
                    Button("Send to Reminders", systemImage: "checklist") { Task { await app.sendToReminders() } }.disabled(open.isEmpty)
                    Button("Share list", systemImage: "square.and.arrow.up") { shared = Shared(items: [text(open)]) }.disabled(open.isEmpty)
                    Divider()
                    Button("Clear what's in the basket", systemImage: "checkmark.circle") { app.kitchen.groceries.removeAll(where: \.done) }.disabled(done.isEmpty)
                    Button("Clear everything", systemImage: "trash", role: .destructive) { clearing = true }.disabled(all.isEmpty)
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More")
            }
            .sheet(item: $shared) { ShareSheet(items: $0.items) }
            .confirmationDialog("Clear the whole list?", isPresented: $clearing, titleVisibility: .visible) { Button("Clear list", role: .destructive) { app.kitchen.groceries = [] } }
        }
    }

    private var recipes: [(id: UUID?, title: String)] {
        app.kitchen.groceries.filter { !$0.done }.reduce(into: []) { a, l in if !a.contains(where: { $0.id == l.recipe }) { a.append((l.recipe, l.recipeTitle ?? "Added by hand")) } }
    }

    private func head(_ s: String) -> some View { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).textCase(nil) }

    private func row(_ i: GroceryItem) -> some View {
        Button { withAnimation { app.setDone(i, !i.done) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: i.done ? "checkmark.circle.fill" : "circle").foregroundStyle(i.done ? Theme.blue : Theme.soft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.name).strikethrough(i.done).foregroundStyle(i.done ? Theme.soft : Theme.ink)
                    if !i.recipes.isEmpty, !byRecipe { Text(i.recipes.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.soft).lineLimit(1) }
                }
                Spacer()
                Text(i.amount).font(.subheadline.weight(.medium)).foregroundStyle(i.done ? Theme.soft : Theme.ink).multilineTextAlignment(.trailing)
            }.frame(minHeight: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).sensoryFeedback(.selection, trigger: i.done).accessibilityAddTraits(i.done ? .isSelected : [])
        .swipeActions { Button("Delete", role: .destructive) { app.removeGroceries(i) } }
        .contextMenu { Menu("Move to aisle") { ForEach(Aisle.allCases, id: \.self) { a in Button(a.rawValue) { for n in app.kitchen.groceries.indices where i.lines.contains(app.kitchen.groceries[n].id) { app.kitchen.groceries[n].aisle = a } } } } }
    }

    private func add() {
        // "milk, eggs and bread" is three things.
        for t in new.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(\.trimmed) where !t.isEmpty { app.kitchen.groceries.append(GroceryLine(t)) }
        new = ""
        typing = true
    }

    private func text(_ items: [GroceryItem]) -> String {
        Aisle.allCases.compactMap { a in
            let i = items.filter { $0.aisle == a }
            return i.isEmpty ? nil : a.rawValue + "\n" + i.map { "• " + $0.text }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
