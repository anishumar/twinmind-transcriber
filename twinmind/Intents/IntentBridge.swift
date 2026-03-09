import Foundation

// MARK: - IntentBridge
//
// A static closure registry that decouples the AppIntent perform() bodies from
// SessionManager. The main app registers handlers in AppDependencies.init();
// the widget extension never registers anything (and never calls perform() anyway —
// the system routes App Intent execution to the main app process at runtime).
//
// This file must be added to BOTH the main app target and any extension target
// (TwinMindWidget, TwinMindLiveActivity) that compiles the intent files.

enum IntentBridge {
    // MARK: - Handlers (set by the main app at launch)

    /// Returns the new session's UUID on success.
    nonisolated(unsafe) static var startRecording: ((String?, RecordingQuality) async throws -> UUID)?

    /// Returns (sessionID, title, durationFormatted, segmentCount) or nil if nothing is active.
    nonisolated(unsafe) static var stopRecording: (() async -> (id: UUID, title: String, duration: String, segments: Int)?)?
}
