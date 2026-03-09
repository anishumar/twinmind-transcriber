import Foundation

// MARK: - Segment DTO (Sendable snapshot crossing actor boundaries)

struct SegmentDTO: Sendable, Identifiable, Hashable {
    let id: UUID
    let sessionID: UUID
    let index: Int
    let startOffset: Double
    let durationSeconds: Double
    let audioFilePath: String
    let uploadState: UploadState
    let failureCount: Int
    let transcriptionText: String?
    let transcriptionSource: TranscriptionSource?
    let createdAt: Date

    var timeLabel: String {
        let minutes = Int(startOffset) / 60
        let seconds = Int(startOffset) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var durationFormatted: String {
        String(format: "%.0fs", durationSeconds)
    }

    var isTranscribed: Bool { transcriptionText != nil }

    var displayText: String {
        transcriptionText ?? (uploadState == .pending || uploadState == .queued ? "Queued…" : "Transcribing…")
    }
}

// MARK: - Segment ready payload (emitted when a new segment is sealed)

struct SegmentReadyPayload: Sendable {
    let segmentID: UUID
    let sessionID: UUID
    let url: URL
    let index: Int
    let startOffset: Double
    let duration: Double
}

// MARK: - Transcription update (emitted when transcription completes)

struct TranscriptionUpdate: Sendable {
    let segmentID: UUID
    let sessionID: UUID
    let segmentIndex: Int
    let text: String
    let source: TranscriptionSource
    let confidence: Float
    let language: String
}
