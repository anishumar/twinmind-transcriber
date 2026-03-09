import Foundation
import SwiftData

@Model
final class RecordingSession {
    @Attribute(.unique) var id: UUID
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var durationSeconds: Double
    var stateRaw: String
    var qualityRaw: String

    @Relationship(deleteRule: .cascade, inverse: \AudioSegment.session)
    var segments: [AudioSegment]

    init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date = Date(),
        quality: RecordingQuality = .standard
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.durationSeconds = 0
        self.stateRaw = SessionState.active.rawValue
        self.qualityRaw = quality.rawValue
        self.segments = []
    }

    var sessionState: SessionState {
        get { SessionState(rawValue: stateRaw) ?? .active }
        set { stateRaw = newValue.rawValue }
    }

    var quality: RecordingQuality {
        get { RecordingQuality(rawValue: qualityRaw) ?? .standard }
        set { qualityRaw = newValue.rawValue }
    }

    var transcribedCount: Int {
        segments.filter { $0.transcription != nil }.count
    }

    var totalSegmentCount: Int {
        segments.count
    }

    var durationFormatted: String {
        let d = Int(durationSeconds)
        let h = d / 3600
        let m = (d % 3600) / 60
        let s = d % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}
