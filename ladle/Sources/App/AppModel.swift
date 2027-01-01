import EventKit
import SwiftUI
import UserNotifications

struct Notice: Identifiable { let id = UUID(); var title: String; var text: String }

struct CookTimer: Identifiable, Codable, Hashable {
    var id = UUID()
    var label: String
    var ends: Date
}

/// All of the app's data, and everything that changes it.
@MainActor
final class AppModel: ObservableObject {
    @Published var kitchen: Kitchen { didSet { scheduleSave() } }
    @Published var notice: Notice?
    /// A short message that goes away by itself.
    @Published private(set) var toast: String?
    /// Puts back what the toast is about.
    private(set) var undo: (() -> Void)?
    @Published var timers: [CookTimer] = [] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: "timers") } }
    /// A link or text sent by another app or a shortcut.
    @Published var incoming: String?
    @AppStorage("units") var system: UnitSystem = .original
    let store: Store
    private var saving: Task<Void, Never>?, toasting: Task<Void, Never>?
    private let images = NSCache<NSString, UIImage>()

    init() {
        let args = ProcessInfo.processInfo.arguments, fm = FileManager.default
        var folder = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if args.contains("-tour") {
            folder = fm.temporaryDirectory.appendingPathComponent("Tour", isDirectory: true)
            if !args.contains("-keep") { try? fm.removeItem(at: folder) }
        }
        do { store = try Store(folder: folder) } catch { fatalError("Ladle can't use its folder: \(error)") }
        let (k, recovered) = store.load()
        kitchen = k
        if let d = UserDefaults.standard.data(forKey: "timers"), let t = try? JSONDecoder().decode([CookTimer].self, from: d) { timers = t.filter { $0.ends > Date() } }
        if recovered { notice = Notice(title: "Your recipes were restored", text: "The last save was damaged, so Ladle opened the copy before it. The damaged file is kept in the Files app.") }
        if args.contains("-tour") {
            timers = []
            for k in ["units", "order", "showsBooks", "byRecipe", "backedUp", "askedToBackUp"] { UserDefaults.standard.removeObject(forKey: k) }
            if args.contains("-samples"), kitchen.recipes.isEmpty { addSamples() }
        }
    }

    // MARK: The clipboard

    /// A link was copied since Ladle last looked.
    @Published private(set) var hasCopiedLink = false

    /// Asks only whether there's a link, which iOS allows without a prompt.
    func lookAtClipboard() {
        let board = UIPasteboard.general, count = board.changeCount
        guard count != UserDefaults.standard.integer(forKey: "clipboard") else { hasCopiedLink = false; return }
        board.detectPatterns(for: [\.probableWebURL]) { result in
            let has = (try? result.get())?.contains(\.probableWebURL) ?? false
            // The same link may have been imported while this was checked.
            Task { @MainActor in self.hasCopiedLink = has && count != UserDefaults.standard.integer(forKey: "clipboard") }
        }
    }

    func hidesCopied() {
        hasCopiedLink = false
        UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: "clipboard")
    }

    // MARK: Saving

    private func scheduleSave() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func flush() {
        saving?.cancel()
        do { try store.save(kitchen) } catch { notice = Notice(title: "Couldn't save", text: "Your last change isn't stored yet. Is the iPhone full?\n\n\(error.localizedDescription)") }
    }

    func say(_ s: String, undo: (() -> Void)? = nil) {
        self.undo = undo
        toast = s
        UIAccessibility.post(notification: .announcement, argument: s)
        toasting?.cancel()
        toasting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 5))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Recipes

    func recipe(_ id: UUID?) -> Recipe? { id.flatMap { i in kitchen.recipes.first { $0.id == i } } }

    func put(_ r: Recipe) {
        if let n = kitchen.recipes.firstIndex(where: { $0.id == r.id }) { kitchen.recipes[n] = r } else { kitchen.recipes.insert(r, at: 0) }
    }

    func update(_ id: UUID, _ change: (inout Recipe) -> Void) {
        if let n = kitchen.recipes.firstIndex(where: { $0.id == id }) { change(&kitchen.recipes[n]) }
    }

    func delete(_ r: Recipe) {
        kitchen.recipes.removeAll { $0.id == r.id }
        kitchen.plan.removeAll { $0.recipe == r.id }
    }

    /// The recipe already saved from this link, if any.
    func saved(from link: String?) -> Recipe? {
        func bare(_ s: String) -> String {
            var t = s.lowercased()
            for cut in ["?", "#"] { t = t.components(separatedBy: cut)[0] }
            for lead in ["https://", "http://", "www."] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
            return t.hasSuffix("/") ? String(t.dropLast()) : t
        }
        // YouTube tells its videos apart only after the "?".
        guard let link, !link.contains("youtube.com/watch") else { return link.flatMap { l in kitchen.recipes.first { $0.link == l } } }
        return kitchen.recipes.first { $0.link.map(bare) == bare(link) }
    }

    func addSamples() {
        let new = Samples.recipes()
        kitchen.recipes += new
        let book = Cookbook("Weeknights")
        kitchen.cookbooks.append(book)
        for r in new where r.tags.contains("Dinner") { update(r.id) { $0.cookbooks = [book.id] } }
    }

    var tags: [String] {
        Dictionary(grouping: kitchen.recipes.flatMap(\.tags)) { $0 }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key)
    }

    // MARK: Photos

    func photo(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        if let i = images.object(forKey: name as NSString) { return i }
        guard let i = UIImage(contentsOfFile: store.photos.appendingPathComponent(name).path) else { return nil }
        images.setObject(i, forKey: name as NSString)
        return i
    }

    /// Shrinks a photo to screen size and stores it.
    func keep(_ data: Data) async -> String? {
        let name = UUID().uuidString + ".jpg", url = store.photos.appendingPathComponent(name)
        return await Task.detached(priority: .userInitiated) { () -> String? in
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1400] as CFDictionary
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
                  let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.82) else { return nil }
            do { try jpeg.write(to: url, options: .atomic) } catch { return nil }
            return name
        }.value
    }

    // MARK: Groceries

    /// Adds the ingredients of some recipes, and offers to take them off again.
    func shop(_ list: [(recipe: Recipe, scale: Double)]) {
        let twice = list.count == 1 && kitchen.groceries.contains { $0.recipe == list[0].recipe.id && !$0.done }
        let new = list.flatMap { r, scale in r.ingredients.filter { !$0.isHeading }.map { GroceryLine($0.text, scale: scale, recipe: r.id, title: r.title) } }
        kitchen.groceries += new
        say(twice ? "Added again, so the amounts went up" : list.count == 1 ? "Added to groceries" : "\(list.count) meals added to groceries") { [weak self] in
            let ids = Set(new.map(\.id))
            self?.kitchen.groceries.removeAll { ids.contains($0.id) }
        }
    }

    func undoLast() {
        undo?()
        undo = nil
        toast = nil
    }

    func setDone(_ item: GroceryItem, _ done: Bool) {
        for n in kitchen.groceries.indices where item.lines.contains(kitchen.groceries[n].id) { kitchen.groceries[n].done = done }
    }

    func removeGroceries(_ item: GroceryItem) { kitchen.groceries.removeAll { item.lines.contains($0.id) } }

    func sendToReminders() async {
        let events = EKEventStore()
        guard (try? await events.requestFullAccessToReminders()) == true else {
            notice = Notice(title: "Ladle can't reach Reminders", text: "Allow it in Settings › Privacy & Security › Reminders.")
            return
        }
        do {
            let name = "Groceries"
            let list: EKCalendar
            if let have = events.calendars(for: .reminder).first(where: { $0.title == name && $0.allowsContentModifications }) { list = have } else {
                list = EKCalendar(for: .reminder, eventStore: events)
                list.title = name
                guard let source = events.defaultCalendarForNewReminders()?.source ?? events.sources.first else { throw CocoaError(.fileNoSuchFile) }
                list.source = source
                try events.saveCalendar(list, commit: true)
            }
            // Sending twice shouldn't double the list.
            let open = await withCheckedContinuation { (c: CheckedContinuation<Set<String>, Never>) in
                events.fetchReminders(matching: events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])) { c.resume(returning: Set(($0 ?? []).compactMap(\.title))) }
            }
            let items = Groceries.items(kitchen.groceries, system: system).filter { !$0.done && !open.contains($0.text) }
            for i in items {
                let r = EKReminder(eventStore: events)
                r.title = i.text
                r.calendar = list
                try events.save(r, commit: false)
            }
            try events.commit()
            say(items.isEmpty ? "Already in Reminders" : "\(items.count) sent to Reminders")
        } catch { notice = Notice(title: "Couldn't add to Reminders", text: error.localizedDescription) }
    }

    // MARK: Plan

    func planned(_ day: String) -> [PlanItem] {
        kitchen.plan.filter { $0.day == day }.sorted { Meal.allCases.firstIndex(of: $0.meal)! < Meal.allCases.firstIndex(of: $1.meal)! }
    }

    /// Repeats a week's meals in another week, leaving what's planned there.
    func copyWeek(from a: [Date], to b: [Date]) -> Int {
        let new = zip(a, b).flatMap { old, new in planned(Day.key(old)).map { PlanItem(day: Day.key(new), meal: $0.meal, recipe: $0.recipe, note: $0.note, servings: $0.servings) } }
        kitchen.plan += new
        return new.count
    }

    // MARK: Timers

    func start(_ seconds: Int, _ label: String) {
        let t = CookTimer(label: label, ends: Date().addingTimeInterval(Double(seconds)))
        timers.append(t)
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, timers.contains(t) else { return }
            let c = UNMutableNotificationContent()
            c.title = "Timer done"
            c.body = label
            c.sound = .default
            c.interruptionLevel = .timeSensitive
            try? await center.add(UNNotificationRequest(identifier: t.id.uuidString, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, t.ends.timeIntervalSinceNow), repeats: false)))
        }
    }

    func stop(_ t: CookTimer) {
        timers.removeAll { $0.id == t.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [t.id.uuidString])
    }

    // MARK: Backup

    func backup() async -> URL? {
        flush()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ladle backup \(Day.key(Date())).zip")
        let (store, kitchen) = (store, kitchen)
        do { try await Task.detached { try store.export(kitchen, to: url) }.value } catch {
            notice = Notice(title: "Couldn't make the backup", text: error.localizedDescription)
            return nil
        }
        UserDefaults.standard.set(Date(), forKey: "backedUp")
        return url
    }

    func restore(_ url: URL) async {
        let store = store
        do {
            let k = try await Task.detached { try store.restore(from: url) }.value
            let n = kitchen.merge(k)
            notice = Notice(title: n == 0 ? "Nothing new in this backup" : "\(n) recipe\(n == 1 ? "" : "s") added", text: n == 0 ? "All its recipes are already here." : "Your own recipes weren't changed.")
        } catch { notice = Notice(title: "This isn't a Ladle backup", text: "Choose the ZIP file that Ladle made.") }
    }
}

@main
struct LadleApp: App {
    @StateObject private var app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(app).tint(Theme.blue).preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
                .onOpenURL { url in
                    let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    app.incoming = q?.first { $0.name == "url" || $0.name == "text" }?.value
                    // The share button also copies the link; it has arrived, so don't offer it again.
                    app.hidesCopied()
                }
        }
        .onChange(of: phase) { _, p in if p == .active { app.lookAtClipboard() } else { app.flush() } }
    }
}

extension AppModel { static let shared = AppModel() }

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            RecipesView().tabItem { Label("Recipes", systemImage: "book") }.tag(0)
            PlanView().tabItem { Label("Meal plan", systemImage: "calendar") }.tag(1)
            GroceriesView().tabItem { Label("Groceries", systemImage: "basket") }.tag(2).badge(app.kitchen.groceries.isEmpty ? 0 : Groceries.items(app.kitchen.groceries).filter { !$0.done }.count)
            AtHomeView().tabItem { Label("At home", systemImage: "refrigerator") }.tag(3)
        }
        .overlay(alignment: .bottom) {
            if let t = app.toast {
                HStack(spacing: 12) {
                    Text(t)
                    if app.undo != nil { Button("Undo") { app.undoLast() }.fontWeight(.bold).foregroundStyle(Theme.yellow.opacity(0.95)).frame(minHeight: 32) }
                }.font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, app.undo == nil ? 10 : 4).background(Color(UIColor(rgb: 0x2A221C))).foregroundStyle(.white).clipShape(Capsule())
                    .padding(.bottom, 72).transition(.opacity).allowsHitTesting(app.undo != nil)
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.toast)
        .onChange(of: app.incoming) { _, s in if s != nil { tab = 0 } }
        .alert(app.notice?.title ?? "", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } }), presenting: app.notice) { _ in Button("OK") {} } message: { Text($0.text) }
    }
}
