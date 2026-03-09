import Foundation

// MARK: - AppErrorBox
//
// Wraps any LocalizedError with an identity UUID so it can be used
// with SwiftUI's onChange(of:) which requires Equatable.

struct AppErrorBox: Equatable, Identifiable {
    let id = UUID()
    let error: any LocalizedError

    static func == (lhs: AppErrorBox, rhs: AppErrorBox) -> Bool {
        lhs.id == rhs.id
    }
}


// MARK: - Recording Errors

enum RecordingError: LocalizedError, Sendable {
    case permissionDenied
    case engineStartFailed(Error)
    case insufficientStorage
    case segmentWriteFailed(Error)
    case audioSessionFailed(Error)
    case alreadyRecording
    case notRecording
    case mediaServicesReset

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access denied. Please enable in Settings."
        case .engineStartFailed(let e):
            return "Audio engine failed to start: \(e.localizedDescription)"
        case .insufficientStorage:
            return "Insufficient storage space to continue recording."
        case .segmentWriteFailed(let e):
            return "Failed to write audio segment: \(e.localizedDescription)"
        case .audioSessionFailed(let e):
            return "Audio session error: \(e.localizedDescription)"
        case .alreadyRecording:
            return "A recording is already in progress."
        case .notRecording:
            return "No active recording."
        case .mediaServicesReset:
            return "Audio media services were reset. Reconnecting…"
        }
    }
}

// MARK: - Transcription Errors

enum TranscriptionError: LocalizedError, Sendable {
    case apiKeyMissing
    case uploadFailed(Error)
    case decodingFailed
    case rateLimited
    case serverError(Int)
    case offline
    case maxRetriesExceeded
    case speechRecognizerUnavailable
    case audioFileNotFound

    var errorDescription: String? {
        switch self {
        case .apiKeyMissing:
            return "No transcription API key. Add Deepgram key in Settings."
        case .uploadFailed(let e):
            return "Upload failed: \(e.localizedDescription)"
        case .decodingFailed:
            return "Failed to decode transcription response."
        case .rateLimited:
            return "API rate limit exceeded. Will retry."
        case .serverError(let code):
            return "Server error \(code)."
        case .offline:
            return "No network connection. Segment queued for later."
        case .maxRetriesExceeded:
            return "Transcription failed after maximum retries."
        case .speechRecognizerUnavailable:
            return "On-device speech recognizer unavailable."
        case .audioFileNotFound:
            return "Audio segment file not found."
        }
    }
}

// MARK: - Network Errors

enum NetworkError: LocalizedError, Sendable {
    case noConnection
    case timeout
    case invalidResponse
    case httpError(Int, Data?)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .noConnection:
            return "No internet connection."
        case .timeout:
            return "Request timed out."
        case .invalidResponse:
            return "Invalid server response."
        case .httpError(let code, _):
            return "HTTP error \(code)."
        case .encodingFailed:
            return "Request encoding failed."
        }
    }
}

// MARK: - Storage Errors

enum StorageError: LocalizedError, Sendable {
    case insufficientSpace
    case writePermissionDenied
    case fileNotFound(String)
    case corruptedData(String)
    case checksumMismatch

    var errorDescription: String? {
        switch self {
        case .insufficientSpace:
            return "Not enough storage space."
        case .writePermissionDenied:
            return "Cannot write to storage."
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .corruptedData(let reason):
            return "Data appears corrupted: \(reason)"
        case .checksumMismatch:
            return "Audio file checksum verification failed."
        }
    }
}

// MARK: - Intent Errors

enum IntentError: LocalizedError, Sendable {
    case noActiveRecording
    case failedToStart(String)

    var errorDescription: String? {
        switch self {
        case .noActiveRecording:
            return "No recording is currently active."
        case .failedToStart(let reason):
            return "Failed to start recording: \(reason)"
        }
    }
}
