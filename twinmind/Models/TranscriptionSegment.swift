import Foundation
import SwiftData

@Model
final class TranscriptionSegment {
    @Attribute(.unique) var id: UUID
    /// Denormalized from relationship for standalone queries
    var segmentID: UUID
    var text: String
    var confidence: Float
    var language: String
    var sourceRaw: String
    var createdAt: Date

    var segment: AudioSegment?

    init(
        id: UUID = UUID(),
        segmentID: UUID,
        text: String,
        confidence: Float = 1.0,
        language: String = "en",
        source: TranscriptionSource = .deepgram
    ) {
        self.id = id
        self.segmentID = segmentID
        self.text = text
        self.confidence = confidence
        self.language = language
        self.sourceRaw = source.rawValue
        self.createdAt = Date()
    }

    var source: TranscriptionSource {
        get { TranscriptionSource(rawValue: sourceRaw) ?? .deepgram }
        set { sourceRaw = newValue.rawValue }
    }
}
