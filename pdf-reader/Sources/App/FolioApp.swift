import SwiftUI

@main
struct FolioApp: App {
    @StateObject private var library = Library()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .onOpenURL { library.importFiles([$0]) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: library.backUpIfDue()
            case .inactive, .background: library.flush()
            @unknown default: break
            }
        }
    }
}
