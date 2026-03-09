import Testing
import SwiftData
import Foundation
@testable import twinmind

// MARK: - DataManagerActor Unit Tests

struct DataManagerActorTests {

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([RecordingSession.self, AudioSegment.self, TranscriptionSegment.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Session CRUD

    @Test("Insert and fetch session round-trip")
    func testInsertFetchSession() async throws {
        let container = try makeContainer()
        let manager = DataManagerActor(modelContainer: container)

        let id = UUID()
        let payload = SessionCreationPayload(
            id: id,
            title: "Test Session",
            quality: .standard,
            startedAt: Date()
        )
        try await manager.insertSession(payload)

        let sessions = try await manager.fetchSessions()
        #expect(sessions.count == 1)
        #expect(sessions[0].id == id)
        #expect(sessions[0].title == "Test Session")
    }

    @Test("Finalize session updates state and duration")
    func testFinalizeSession() async throws {
        let container = try makeContainer()
        let manager = DataManagerActor(modelContainer: container)

        let id = UUID()
        try await manager.insertSession(SessionCreationPayload(
            id: id, title: "Finalize Test", quality: .standard, startedAt: Date()
        ))

        let endDate = Date().addingTimeInterval(60)
        try await manager.finalizeSession(id: id, endedAt: endDate, duration: 60, state: .completed)

        let session = try await manager.fetchSession(id: id)
        #expect(session.state == .completed)
        #expect(abs(session.durationSeconds - 60) < 0.1)
    }

    @Test("Insert segment links to session")
    func testInsertSegment() async throws {
        let container = try makeContainer()
        let manager = DataManagerActor(modelContainer: container)

        let sessionID = UUID()
        try await manager.insertSession(SessionCreationPayload(
            id: sessionID, title: "Seg Test", quality: .standard, startedAt: Date()
        ))

        let segID = UUID()
        try await manager.insertSegment(
            id: segID,
            sessionID: sessionID,
            index: 0,
            startOffset: 0,
            audioFilePath: "test.m4a"
        )

        let segments = try await manager.fetchSegments(for: sessionID)
        #expect(segments.count == 1)
        #expect(segments[0].id == segID)
    }

    @Test("Recovery marks active sessions as interrupted")
    func testInterruptedSessionRecovery() async throws {
        let container = try makeContainer()
        let manager = DataManagerActor(modelContainer: container)

        try await manager.insertSession(SessionCreationPayload(
            id: UUID(), title: "Active Session", quality: .standard, startedAt: Date()
        ))

        let recovered = try await manager.recoverInterruptedSessions()
        #expect(recovered.count == 1)
        #expect(recovered[0].state == .interrupted)
    }

    // MARK: - Performance

    @Test("Fetch 1000 sessions completes under 500ms")
    func testFetchPerformance() async throws {
        let container = try makeContainer()
        let manager = DataManagerActor(modelContainer: container)

        // Insert 1000 sessions in a batch
        for i in 0..<1000 {
            try await manager.insertSession(SessionCreationPayload(
                id: UUID(),
                title: "Session \(i)",
                quality: .standard,
                startedAt: Date().addingTimeInterval(Double(-i * 60))
            ))
        }

        let start = ContinuousClock.now
        let sessions = try await manager.fetchSessions(limit: 50, offset: 0)
        let elapsed = ContinuousClock.now - start

        #expect(sessions.count == 50)
        #expect(elapsed < .milliseconds(500), "Fetch took \(elapsed) — exceeds 500ms threshold")
    }
}
