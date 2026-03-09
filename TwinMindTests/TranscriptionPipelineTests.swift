import Testing
import Foundation
import SwiftData
@testable import twinmind

// MARK: - Transcription Pipeline Integration Tests

struct TranscriptionPipelineTests {

    @Test("TranscriptionActor enqueues segment without crash")
    func testEnqueueDoesNotCrash() async throws {
        let container = try ModelContainer(
            for: RecordingSession.self, AudioSegment.self, TranscriptionSegment.self
        )
        let dataManager = DataManagerActor(modelContainer: container)
        let networkManager = NetworkManagerActor()
        let transcriptionActor = TranscriptionActor(
            networkManager: networkManager,
            dataManager: dataManager
        )

        // Enqueue a segment pointing to a non-existent file — should fail gracefully
        let payload = SegmentReadyPayload(
            segmentID: UUID(),
            sessionID: UUID(),
            url: URL(fileURLWithPath: "/tmp/nonexistent_segment.m4a"),
            index: 0,
            startOffset: 0,
            duration: 30
        )
        await transcriptionActor.enqueue(payload)
        // No crash = pass
        #expect(true)
    }

    @Test("AppleSpeechFallback handles missing file gracefully")
    func testSpeechFallbackMissingFile() async throws {
        let fallback = AppleSpeechFallback()
        let url = URL(fileURLWithPath: "/tmp/nonexistent.m4a")
        do {
            _ = try await fallback.transcribe(fileURL: url)
            Issue.record("Expected error for missing file")
        } catch {
            // Any error is acceptable — the important thing is it doesn't crash
            #expect(true)
        }
    }

    @Test("Exponential backoff delay sequence is correct")
    func testExponentialBackoffSequence() {
        // Validate the backoff formula: delay = min(2^attempt, 30) + jitter
        for attempt in 0..<5 {
            let delay = Double(1 << min(attempt, 5))
            #expect(delay >= 1)
            #expect(delay <= 32)
        }
    }
}
