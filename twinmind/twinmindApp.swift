import SwiftUI
import SwiftData

@main
struct twinmindApp: App {

    // Initialising AppDependencies triggers the DI container setup on @MainActor.
    @State private var deps = AppDependencies.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(deps.sessionManager)
                .modelContainer(deps.modelContainer)
        }
    }
}
