import Foundation

// MARK: - Session State

enum SessionState: String, Codable, Sendable, CaseIterable {
    case active
    case paused
    case completed
    case interrupted
}

// MARK: - Audio State (rich enum for internal state machine)

enum AudioState: Sendable, Equatable {
    case idle
    case recording
    case paused
    case interrupted(reason: InterruptionReason)
    case stopped

    static func == (lhs: AudioState, rhs: AudioState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.recording, .recording), (.paused, .paused), (.stopped, .stopped):
            return true
        case (.interrupted(let a), .interrupted(let b)):
            return a == b
        default:
            return false
        }
    }
}

enum InterruptionReason: String, Sendable, Equatable, Codable {
    case phoneCall = "Phone Call"
    case siri = "Siri"
    case alarm = "Alarm"
    case appSuspended = "App Suspended"
    case mediaServicesReset = "Media Services Reset"
    case unknown = "Unknown"
}

// MARK: - Recording State (serialisable subset for Live Activity)

enum RecordingState: String, Codable, Sendable, Equatable {
    case recording
    case paused
    case stopped
    case interrupted
}

// MARK: - Upload State

enum UploadState: String, Codable, Sendable, CaseIterable {
    case pending
    case uploading
    case done
    case failed
    case queued   // queued offline — will retry on connectivity restore
}

// MARK: - Transcription Source

enum TranscriptionSource: String, Codable, Sendable, CaseIterable {
    case whisper
    case deepgram
    case appleSpeech
    case localWhisper

    var displayName: String {
        switch self {
        case .whisper: return "Whisper API"
        case .deepgram: return "Deepgram"
        case .appleSpeech: return "Apple Speech"
        case .localWhisper: return "Local Whisper"
        }
    }
}

// MARK: - Recording Quality

enum RecordingQuality: String, Codable, Sendable, CaseIterable, Identifiable {
    case low
    case standard
    case high

    var id: String { rawValue }

    var sampleRate: Double {
        switch self {
        case .low:      return 22050
        case .standard: return 44100
        case .high:     return 48000
        }
    }

    var bitDepth: Int { 16 }

    var displayName: String {
        switch self {
        case .low:      return "Low (22 kHz)"
        case .standard: return "Standard (44.1 kHz)"
        case .high:     return "High (48 kHz)"
        }
    }
}
