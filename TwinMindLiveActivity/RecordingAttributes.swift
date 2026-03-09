import ActivityKit
import Foundation

// MARK: - RecordingAttributes
//
// ActivityAttributes defines the static metadata (set at start) and dynamic
// ContentState (updated throughout the session lifetime).
//
// NOTE: This file must also be included in the Live Activity extension target
// when that target is added in Xcode.

struct RecordingAttributes: ActivityAttributes {

    // MARK: - Dynamic content (updated up to ~30×/hour)

    public struct ContentState: Codable, Hashable {
        /// Current phase of the recording session.
        var recordingState: RecordingState
        /// Elapsed seconds — used to drive a live timer in the view.
        var elapsedSeconds: Double
        /// Human-readable name of the active input device.
        var inputDeviceName: String
        /// How many segments have been transcribed.
        var transcribedCount: Int
        /// Total segments created so far in the session.
        var totalSegmentCount: Int
        /// Normalised audio power level [0, 1] for the waveform visualisation.
        var audioLevel: Float
        /// Human-readable interruption label when state == .interrupted.
        var interruptionLabel: String?
    }

    // MARK: - Static metadata (immutable for the activity lifetime)

    var sessionID: UUID
    var sessionTitle: String
}

// MARK: - ContentState helpers

extension RecordingAttributes.ContentState {
    static var idle: Self {
        Self(
            recordingState: .stopped,
            elapsedSeconds: 0,
            inputDeviceName: "iPhone Microphone",
            transcribedCount: 0,
            totalSegmentCount: 0,
            audioLevel: 0
        )
    }

    var transcriptionProgress: String { "\(transcribedCount)/\(totalSegmentCount)" }

    var elapsedFormatted: String { DateFormatters.elapsedString(from: elapsedSeconds) }
}
