import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var shared: Shared?
    @State private var restoring = false
    @State private var working = false
    private var backedUp: Date? { UserDefaults.standard.object(forKey: "backedUp") as? Date }

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Show amounts", selection: $app.system) { Text("As written").tag(UnitSystem.original); Text("Metric").tag(UnitSystem.metric); Text("US").tag(UnitSystem.us) }
                }
                Section {
                    Button(working ? "Making the backup" : "Back up everything") { working = true; Task { if let u = await app.backup() { shared = Shared(items: [u]) }; working = false } }.disabled(working || app.kitchen.recipes.isEmpty)
                    Button("Restore from a backup") { restoring = true }
                } header: { Text("Backup") } footer: {
                    Text("One ZIP with all recipes, photos, cookbooks and plans, and a page to print. Save it to iCloud Drive, and restore it on a new phone. Ladle also keeps a daily copy for the last seven days you used it.\(backedUp.map { "\n\nLast backup: " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")")
                }
                Section {
                    NavigationLink("Save from other apps") { ShareHelp() }
                    LabeledContent("Apple Intelligence") { if case .off(let why) = Smart.state { Text(why).font(.footnote) } else { Text("Ready") } }
                } footer: { Text("Ladle has no account, no ads and no tracking. Your recipes stay on this iPhone. Apple Intelligence, which sorts messy captions and answers questions, runs on it too.") }
                Section { LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
            }
            .scrollContentBackground(.hidden).background(Theme.paper).navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
            .sheet(item: $shared) { ShareSheet(items: $0.items) }
            .sheet(isPresented: $restoring) { FilePicker(types: [.zip]) { u in restoring = false; if let u = u.first { dismiss(); Task { await app.restore(u) } } }.ignoresSafeArea() }
        }
    }
}

struct ShareHelp: View {
    var body: some View {
        List {
            Section("Any app, in two taps") {
                Text("Tap Share, then Copy Link. In Ladle, tap + and Paste.")
            }
            Section {
                ForEach(Array(["Open the Shortcuts app and tap +.", "Search for Ladle and choose Save Recipe to Ladle.", "Tap Link or text, then choose Shortcut Input.", "Tap the i button and turn on Show in Share Sheet.", "Name it Save to Ladle."].enumerated()), id: \.offset) { n, s in Label(s, systemImage: "\(n + 1).circle") }
            } header: { Text("Straight from the Share menu") } footer: { Text("You set this up once. After that, Save to Ladle is in the Share menu of Safari, Instagram, TikTok and YouTube.") }
            Section("When a video has no caption") { Text("Pause on the ingredients and take a screenshot. In Ladle, tap + and Read screenshots.") }
        }.scrollContentBackground(.hidden).background(Theme.paper).navigationTitle("Save from other apps").navigationBarTitleDisplayMode(.inline)
    }
}
