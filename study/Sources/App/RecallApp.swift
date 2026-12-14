import SwiftUI

@main
struct RecallApp: App {
    @StateObject private var store = StudyStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { store.save() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: StudyStore
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            TodayView(openLibrary: { tab = 1 })
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(0)
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(1)
            CardsView()
                .tabItem { Label("Cards", systemImage: "rectangle.on.rectangle") }
                .tag(2)
        }
        .alert(store.lastError ?? "", isPresented: Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }
}
