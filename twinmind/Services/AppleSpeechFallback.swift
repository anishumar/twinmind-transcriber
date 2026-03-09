import Foundation
import Speech

// MARK: - Apple Speech Fallback Serializer

/// Serializes Apple Speech recognition (one task at a time) for fallback when Deepgram is unavailable or fails.
/// SFSpeechRecognizer allows only one recognition task per device.
actor AppleSpeechFallbackSerializer: Sendable {
    private let fallback = AppleSpeechFallback()

    func transcribe(fileURL: URL) async throws -> String {
        try await fallback.transcribe(fileURL: fileURL)
    }
}

// MARK: - Apple Speech Fallback

/// Wraps SFSpeechRecognizer for on-device transcription when Deepgram API
/// is not configured or has failed consecutively for 5+ attempts. Runs recognition on its own task.
struct AppleSpeechFallback: Sendable {

    func transcribe(fileURL: URL) async throws -> String {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status != .authorized {
            let granted = await requestSpeechAuthorization()
            guard granted else { throw TranscriptionError.speechRecognizerUnavailable }
        }

        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            throw TranscriptionError.speechRecognizerUnavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.shouldReportPartialResults = true  // Get all segments so we can accumulate full 30s
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition

        return try await withCheckedThrowingContinuation { cont in
            var fullTranscript = ""
            var hasResumed = false
            func resumeOnce(returning value: String) {
                guard !hasResumed else { return }
                hasResumed = true
                cont.resume(returning: value)
            }
            func resumeOnce(throwing error: Error) {
                guard !hasResumed else { return }
                hasResumed = true
                cont.resume(throwing: error)
            }

            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    resumeOnce(throwing: error)
                    return
                }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.isEmpty {
                        fullTranscript = text
                    }
                } else {
                    // result == nil: recognition task ended.
                    resumeOnce(returning: fullTranscript.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }

            // If recognizer never sends result==nil, resume with best we have after 35s.
            Task {
                try? await Task.sleep(for: .seconds(35))
                resumeOnce(returning: fullTranscript.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }
}
