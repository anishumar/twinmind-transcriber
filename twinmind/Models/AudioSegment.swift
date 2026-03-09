import Foundation
import SwiftData

@Model
final class AudioSegment {
    @Attribute(.unique) var id: UUID
    /// Denormalized for efficient batch fetch without relationship traversal
    var sessionID: UUID
    var index: Int
    var startOffset: Double
    var durationSeconds: Double
    var audioFilePath: String
    var uploadStateRaw: String
    var failureCount: Int
    var createdAt: Date
    /// SHA-256 hex digest for integrity verification
    var checksum: String?

    var session: RecordingSession?

    @Relationship(deleteRule: .cascade, inverse: \TranscriptionSegment.segment)
    var transcription: TranscriptionSegment?

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        index: Int,
        startOffset: Double,
        durationSeconds: Double = 0,
        audioFilePath: String
    ) {
        self.id = id
        self.sessionID = sessionID
        self.index = index
        self.startOffset = startOffset
        self.durationSeconds = durationSeconds
        self.audioFilePath = audioFilePath
        self.uploadStateRaw = UploadState.pending.rawValue
        self.failureCount = 0
        self.createdAt = Date()
    }

    var uploadState: UploadState {
        get { UploadState(rawValue: uploadStateRaw) ?? .pending }
        set { uploadStateRaw = newValue.rawValue }
    }

    var timeLabel: String {
        let minutes = Int(startOffset) / 60
        let seconds = Int(startOffset) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
