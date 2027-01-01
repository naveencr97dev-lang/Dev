import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var app: AppModel
    @State private var shown = Date()
    @State private var adding: String?
    @State private var opened: [UUID] = []

    private var days: [Date] { Day.week(of: shown) }
    private func move(_ n: Int) { shown = Calendar.current.date(byAdding: .day, value: 7 * n, to: shown)! }

    var body: some View {
        let today = Day.key(Date()), items = days.flatMap { app.planned(Day.key($0)) }
        NavigationStack(path: $opened) {
            ScrollViewReader { scroll in
                List {
                    Section {
                        HStack {
                            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous week")
                            Spacer()
                            VStack(spacing: 0) {
                                Text(days.contains { Day.key($0) == today } ? "This week" : days[0].formatted(.dateTime.year().month(.wide))).font(.headline)
                                Text("\(days[0].formatted(.dateTime.day().month())) – \(days[6].formatted(.dateTime.day().month()))").font(.footnote).foregroundStyle(Theme.soft)
                            }
                            Spacer()
                            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("Next week")
                        }.buttonStyle(.borderless)
                    }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    ForEach(days, id: \.self) { d in
                        let key = Day.key(d)
                        Section {
                            ForEach(app.planned(key)) { row($0) }.onDelete { at in let p = app.planned(key); for i in at { app.kitchen.plan.removeAll { $0.id == p[i].id } } }
                            Button { adding = key } label: { Label("Add a meal", systemImage: "plus").frame(minHeight: 32) }.accessibilityIdentifier("add \(key)")
                        } header: {
                            Text(d.formatted(.dateTime.weekday(.wide).day().month())).font(.subheadline.weight(key == today ? .bold : .medium)).foregroundStyle(key == today ? Theme.blue : Theme.ink).textCase(nil)
                        }.id(key).listRowBackground(Theme.card)
                    }
                }
                .listStyle(.insetGrouped).listSectionSpacing(12).scrollContentBackground(.hidden).background(Theme.paper)
                .onAppear { scroll.scrollTo(today, anchor: .top) }
            }
            .navigationTitle("Meal plan")
            .toolbar {
                Menu {
                    Button("Add this week to groceries", systemImage: "basket") { shop(items) }.disabled(items.allSatisfy { $0.recipe == nil })
                    Button("Copy last week here", systemImage: "doc.on.doc") {
                        let n = app.copyWeek(from: Day.week(of: Calendar.current.date(byAdding: .day, value: -7, to: shown)!), to: days)
                        app.say(n == 0 ? "Nothing was planned last week" : "\(n) meal\(n == 1 ? "" : "s") copied")
                    }
                    Button("Go to today", systemImage: "calendar") { shown = Date() }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More")
            }
            .navigationDestination(for: UUID.self) { RecipeView(id: $0) }
            .sheet(item: Binding(get: { adding.map(DayKey.init) }, set: { adding = $0?.id })) { MealPicker(day: $0.id) }
        }
    }
    private struct DayKey: Identifiable { let id: String }

    private func row(_ p: PlanItem) -> some View {
        let r = app.recipe(p.recipe)
        return Button { if let r { opened.append(r.id) } } label: {
            HStack(spacing: 12) {
                if let r { Cover(recipe: r, small: true).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 8)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(r?.title ?? p.note).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    HStack(spacing: 8) {
                        Text(p.meal.rawValue).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 2).background(Theme.tint(p.meal)).clipShape(Capsule())
                        if r != nil { Text("for \(Amount(p.servings).text)").font(.caption).foregroundStyle(Theme.soft) }
                    }.foregroundStyle(Theme.ink)
                }
                Spacer()
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
        .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { app.kitchen.plan.removeAll { $0.id == p.id } } }
    }

    private func shop(_ items: [PlanItem]) {
        var n = 0
        for p in items { if let r = app.recipe(p.recipe) { app.shop(r, scale: p.servings / r.servings); n += 1 } }
        app.say("\(n) meal\(n == 1 ? "" : "s") added to groceries")
    }
}

/// Chooses a recipe or a few words for a day.
struct MealPicker: View {
    let day: String
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var meal = Meal.dinner
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if !query.trimmed.isEmpty { Button("Add “\(query.trimmed)” as a note", systemImage: "text.badge.plus") { add(nil) } }
                ForEach(Kitchen.search(app.kitchen.recipes, query)) { r in
                    Button { add(r) } label: {
                        HStack(spacing: 12) { Cover(recipe: r, small: true).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8)); Text(r.title).foregroundStyle(Theme.ink); Spacer(); if let m = r.minutes { Text(Clock.text(minutes: m)).font(.footnote).foregroundStyle(Theme.soft) } }
                    }.accessibilityIdentifier("pick " + r.title)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Recipe, or “Leftovers”")
            .navigationTitle(Day.date(day)?.formatted(.dateTime.weekday(.wide).day().month()) ?? "").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
    private func add(_ r: Recipe?) {
        app.kitchen.plan.append(PlanItem(day: day, meal: meal, recipe: r?.id, note: r == nil ? query.trimmed : "", servings: r?.servings ?? 1))
        dismiss()
    }
}

/// Plans an open recipe: pick a day and a meal.
struct PlanPicker: View {
    let recipe: Recipe, servings: Double
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var meal = Meal.dinner
    var body: some View {
        NavigationStack {
            List {
                Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                ForEach(0..<14, id: \.self) { n in
                    let d = Calendar.current.date(byAdding: .day, value: n, to: Date())!, key = Day.key(d), have = app.planned(key)
                    Button {
                        app.kitchen.plan.append(PlanItem(day: key, meal: meal, recipe: recipe.id, servings: servings))
                        app.say("Planned for \(n == 0 ? "today" : d.formatted(.dateTime.weekday(.wide)))")
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n == 0 ? "Today" : n == 1 ? "Tomorrow" : d.formatted(.dateTime.weekday(.wide).day().month())).foregroundStyle(Theme.ink)
                            if !have.isEmpty { Text(have.map { app.recipe($0.recipe)?.title ?? $0.note }.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.soft).lineLimit(1) }
                        }
                    }.accessibilityIdentifier("day \(n)")
                }
            }.navigationTitle("Plan for \(Amount(servings).text)").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
