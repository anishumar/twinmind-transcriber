import Foundation
import SwiftData

// MARK: - AppDependencies
//
// Single dependency container initialised once at app start.
// Owns the ModelContainer and all actors/managers.
// SessionManager.shared is a convenience accessor used by App Intents
// which must reach the manager without an environment value.

@MainActor
final class AppDependencies {

    static let shared = AppDependencies()

    // MARK: - SwiftData

    let modelContainer: ModelContainer

    // MARK: - Actors

    let dataManager: DataManagerActor
    let audioRecorder: AudioRecorderActor
    let networkManager: NetworkManagerActor
    let transcriptionActor: TranscriptionActor

    // MARK: - Managers

    let sessionManager: SessionManager
    let liveActivityManager: LiveActivityManager

    // MARK: - Init

    private init() {
        let schema = Schema([
            RecordingSession.self,
            AudioSegment.self,
            TranscriptionSegment.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        // Fatal crash if schema migration fails — acceptable for launch
        let container = try! ModelContainer(for: schema, configurations: [config])
        self.modelContainer = container

        self.dataManager = DataManagerActor(modelContainer: container)
        self.audioRecorder = AudioRecorderActor()
        self.networkManager = NetworkManagerActor()
        self.transcriptionActor = TranscriptionActor(
            networkManager: networkManager,
            dataManager: dataManager
        )

        self.liveActivityManager = LiveActivityManager()

        self.sessionManager = SessionManager(
            audioRecorder: audioRecorder,
            transcriptionActor: transcriptionActor,
            dataManager: dataManager,
            networkManager: networkManager
        )
        self.sessionManager.liveActivityManager = liveActivityManager

        // Register IntentBridge handlers so App Intents can reach SessionManager
        // without creating a compile-time dependency from the intent files.
        let sm = self.sessionManager
        IntentBridge.startRecording = { name, quality in
            try await sm.startRecording(name: name, quality: quality)
        }
        IntentBridge.stopRecording = {
            guard let summary = await sm.stopRecording() else { return nil }
            return (summary.sessionID, summary.title, summary.durationFormatted, summary.segmentCount)
        }
    }
}

// MARK: - Global convenience accessor for AppIntents

extension SessionManager {
    /// App Intents execute on background threads without SwiftUI environment access.
    /// This singleton is safe because SessionManager is @MainActor.
    static var shared: SessionManager { AppDependencies.shared.sessionManager }
}
