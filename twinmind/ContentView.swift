import SwiftUI
import SwiftData

// MARK: - ContentView
//
// Root tab controller. Injects SessionManager from the environment
// provided by twinmindApp.

struct ContentView: View {
    @Environment(SessionManager.self) private var sessionManager

    var body: some View {
        TabView {
            Tab("Record", systemImage: "mic.fill") {
                RecordingView()
            }
            Tab("Sessions", systemImage: "list.bullet") {
                SessionListView()
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(AppDependencies.shared.sessionManager)
        .modelContainer(AppDependencies.shared.modelContainer)
}
