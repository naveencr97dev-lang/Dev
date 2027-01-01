import SwiftUI

/// What can I cook with what I have?
struct AtHomeView: View {
    @EnvironmentObject private var app: AppModel
    @State private var new = ""
    @State private var opened: [UUID] = []
    @FocusState private var typing: Bool

    /// Foods the saved recipes use most, which aren't on the list yet.
    private var ideas: [String] {
        let have = Set(app.kitchen.pantry.map { $0.lowercased() })
        let foods = app.kitchen.recipes.flatMap { r in Set(r.parsed.compactMap { i in i.food.flatMap { $0.isStaple || $0.aisle == .spices ? nil : $0.name } }) }
        return Dictionary(grouping: foods) { $0 }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key).filter { !have.contains($0.lowercased()) }.prefix(12).map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }

    var body: some View {
        NavigationStack(path: $opened) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        TextField("What do you have? Chicken, rice…", text: $new).focused($typing).submitLabel(.done).onSubmit { add(new) }.accessibilityIdentifier("have")
                        if !new.trimmed.isEmpty { Button("Add") { add(new) } }
                    }.padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    if !app.kitchen.pantry.isEmpty {
                        Flow { ForEach(app.kitchen.pantry, id: \.self) { p in Chip(text: p + "  ×", on: true) { app.kitchen.pantry.removeAll { $0 == p } }.accessibilityLabel("Remove \(p)") } }
                    }
                    if !ideas.isEmpty {
                        Text("Common in your recipes").font(.subheadline).foregroundStyle(Theme.soft)
                        Flow { ForEach(ideas, id: \.self) { i in Chip(text: i, on: false) { add(i) } } }
                    }
                    let found = app.kitchen.cookable()
                    if app.kitchen.pantry.isEmpty {
                        Empty(icon: "refrigerator", title: "Cook what you have", text: "Add what's in your kitchen. Ladle finds the saved recipes that use it, fewest missing things first.").frame(maxWidth: .infinity)
                    } else if found.isEmpty {
                        Empty(icon: "magnifyingglass", title: "No saved recipe uses these", text: "Add something else, or save a new recipe.").frame(maxWidth: .infinity)
                    } else {
                        Text("You can cook").font(Theme.title(.title3)).padding(.top, 8)
                        ForEach(found) { m in
                            Button { opened.append(m.recipe.id) } label: {
                                HStack(spacing: 12) {
                                    Cover(recipe: m.recipe, small: true).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(m.recipe.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                                        Text(m.missing.isEmpty ? "You have everything" : "Missing " + m.missing.prefix(4).joined(separator: ", ") + (m.missing.count > 4 ? " and \(m.missing.count - 4) more" : "")).font(.subheadline).foregroundStyle(Theme.soft).lineLimit(2).multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                }.padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                            }.buttonStyle(.plain)
                        }
                        Text("Salt, oil, flour and other basics count as there.").font(.footnote).foregroundStyle(Theme.soft)
                    }
                }.padding(16).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            }
            .foregroundStyle(Theme.ink).background(Theme.paper).scrollDismissesKeyboard(.immediately).navigationTitle("At home")
            .toolbar { if !app.kitchen.pantry.isEmpty { Button("Clear") { app.kitchen.pantry = [] } } }
            .navigationDestination(for: UUID.self) { RecipeView(id: $0) }
        }
    }

    private func add(_ s: String) {
        for t in s.components(separatedBy: ",").map(\.trimmed) where !t.isEmpty && !app.kitchen.pantry.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { app.kitchen.pantry.append(t) }
        new = ""
    }
}
