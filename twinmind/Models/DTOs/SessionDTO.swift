import Foundation

// MARK: - Session DTO (Sendable snapshot crossing actor boundaries)

struct SessionDTO: Sendable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let startedAt: Date
    let endedAt: Date?
    let durationSeconds: Double
    let state: SessionState
    let segmentCount: Int
    let transcribedCount: Int
    let quality: RecordingQuality

    var durationFormatted: String {
        let d = Int(durationSeconds)
        let h = d / 3600
        let m = (d % 3600) / 60
        let s = d % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    var transcriptionProgress: String { "\(transcribedCount)/\(segmentCount)" }

    var transcriptionCompleted: Bool { segmentCount > 0 && transcribedCount == segmentCount }
}

// MARK: - Session Summary (returned by StopRecordingIntent)

struct SessionSummaryDTO: Sendable, Hashable {
    let sessionID: UUID
    let title: String
    let durationFormatted: String
    let segmentCount: Int
    let transcribedCount: Int
}

// MARK: - Creation payload

struct SessionCreationPayload: Sendable {
    let id: UUID
    let title: String
    let quality: RecordingQuality
    let startedAt: Date
}
