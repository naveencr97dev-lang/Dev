import PhotosUI
import SwiftUI

/// Writes or corrects a recipe. Ingredients and steps are plain text, one per line, so pasting and dictating work.
struct EditView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var recipe: Recipe
    var found: Found?
    let save: (Recipe) -> Void
    @State private var ingredients = ""
    @State private var steps = ""
    @State private var tags = ""
    @State private var photo: PhotosPickerItem?
    @State private var original: Recipe?
    @State private var asksToLeave = false

    private var checks: [String] {
        guard let f = found, !f.recipe.ingredients.isEmpty || !f.recipe.steps.isEmpty else { return [] }
        var c: [String] = []
        if f.recipe.ingredients.isEmpty { c.append("No ingredients found.") }
        if f.recipe.steps.isEmpty { c.append("No method found.") }
        if f.servingsGuessed { c.append("It doesn't say how many it serves. 4 is a guess.") }
        if !f.isExact { c.append("Ladle sorted this from plain text, so compare the amounts.") }
        return c
    }

    var body: some View {
        Form {
            if !checks.isEmpty {
                Section { ForEach(checks, id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(Theme.ink) } } header: { Text("Please check") }.listRowBackground(Theme.yellow.opacity(0.35))
            }
            Section {
                TextField("Name", text: $recipe.title, axis: .vertical).font(Theme.title(.title3)).accessibilityIdentifier("title")
                HStack {
                    if app.photo(recipe.photo) != nil {
                        Cover(recipe: recipe).frame(width: 72, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                        Spacer()
                        Button("Remove", role: .destructive) { recipe.photo = nil }.buttonStyle(.borderless)
                    }
                    PhotosPicker(selection: $photo, matching: .images) { Text(recipe.photo == nil ? "Add a photo" : "Change").frame(minHeight: 32) }.buttonStyle(.borderless)
                }
            }
            Section {
                Stepper(value: $recipe.servings, in: 1...200, step: 1) { LabeledContent("Serves", value: Amount(recipe.servings).text) }
                minutes("Preparation", $recipe.prepMinutes)
                minutes("Cooking", $recipe.cookMinutes)
            }
            Section { TextField("200 g spaghetti\n2 eggs\nFor the sauce:", text: $ingredients, axis: .vertical).lineLimit(4...60).accessibilityIdentifier("ingredients") } header: { Text("Ingredients") } footer: { Text("One on each line. End a line with a colon to make it a heading.") }
            Section { TextField("Boil the pasta for 9 minutes.", text: $steps, axis: .vertical).lineLimit(4...100).accessibilityIdentifier("steps") } header: { Text("Method") } footer: { Text("One step on each line.") }
            Section("Notes") { TextField("What you'd change next time", text: $recipe.notes, axis: .vertical).lineLimit(2...20) }
            Section { TextField("Dinner, Italian", text: $tags); TextField("Link", text: Binding(get: { recipe.link ?? "" }, set: { recipe.link = $0.trimmed.nilIfEmpty })).keyboardType(.URL).textInputAutocapitalization(.never) } header: { Text("Tags and source") }
        }
        .scrollContentBackground(.hidden).background(Theme.paper)
        .navigationTitle(found != nil ? (checks.isEmpty ? "New recipe" : "Check recipe") : "Edit recipe").navigationBarTitleDisplayMode(.inline).navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if changed { asksToLeave = true } else { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save(built); if found == nil { dismiss() } }.disabled(recipe.title.trimmed.isEmpty || ingredients.trimmed.isEmpty && steps.trimmed.isEmpty) }
        }
        .confirmationDialog("Leave without saving?", isPresented: $asksToLeave, titleVisibility: .visible) { Button("Discard changes", role: .destructive) { dismiss() } }
        .onAppear {
            guard original == nil else { return }
            func text(_ l: [Line]) -> String { l.map { $0.isHeading ? $0.text + ":" : $0.text }.joined(separator: "\n") }
            ingredients = text(recipe.ingredients)
            steps = text(recipe.steps)
            tags = recipe.tags.joined(separator: ", ")
            original = built
        }
        .onChange(of: photo) { _, p in
            guard let p else { return }
            Task { if let d = try? await p.loadTransferable(type: Data.self), let name = await app.keep(d) { recipe.photo = name } }
        }
    }

    private var changed: Bool { original.map { o in o.title != built.title || o.ingredients != built.ingredients || o.steps != built.steps || o.notes != built.notes || o.photo != built.photo || o.servings != built.servings } ?? false }

    private func minutes(_ name: String, _ v: Binding<Int?>) -> some View {
        LabeledContent(name) {
            HStack(spacing: 4) { TextField("0", value: v, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 80).accessibilityLabel(name + " minutes"); Text("min").foregroundStyle(Theme.soft) }
        }
    }

    private var built: Recipe {
        var r = recipe
        func lines(_ s: String, _ old: [Line]) -> [Line] {
            var spare = old
            return s.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }.map { t in
                let heading = t.hasSuffix(":") && t.count < 60, text = heading ? String(t.dropLast()) : t
                // Lines that didn't change keep their identity, and with it their ticks.
                if let n = spare.firstIndex(where: { $0.text == text && $0.isHeading == heading }) { return spare.remove(at: n) }
                return Line(text, heading: heading)
            }
        }
        r.title = r.title.trimmed
        r.ingredients = lines(ingredients, recipe.ingredients)
        r.steps = lines(steps, recipe.steps)
        r.tags = tags.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if let o = original, o.prepMinutes != r.prepMinutes || o.cookMinutes != r.cookMinutes { r.totalMinutes = nil }
        // Corrected ingredients make the site's own figures wrong.
        if let o = original, o.ingredients != r.ingredients || o.servings != r.servings { r.published = nil }
        return r
    }
}
