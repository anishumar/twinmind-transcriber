import Foundation
import SwiftData

// MARK: - DataManagerActor
//
// Single gateway to SwiftData. @ModelActor provides an isolated ModelContext
// with its own background executor — no SQLite contention with the MainActor.
// All methods return Sendable DTOs; SwiftData model objects never cross actor boundaries.

@ModelActor
actor DataManagerActor {

    // MARK: - Session operations

    func insertSession(_ payload: SessionCreationPayload) throws {
        let session = RecordingSession(
            id: payload.id,
            title: payload.title,
            startedAt: payload.startedAt,
            quality: payload.quality
        )
        modelContext.insert(session)
        try modelContext.save()
    }

    func finalizeSession(id: UUID, endedAt: Date, duration: Double, state: SessionState) throws {
        let session = try fetchSessionModel(id: id)
        session.endedAt = endedAt
        session.durationSeconds = duration
        session.sessionState = state
        try modelContext.save()
    }

    func fetchSessions(limit: Int = 50, offset: Int = 0) throws -> [SessionDTO] {
        var descriptor = FetchDescriptor<RecordingSession>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        descriptor.fetchOffset = offset
        let results = try modelContext.fetch(descriptor)
        return results.map(\.dto)
    }

    func searchSessions(query: String) throws -> [SessionDTO] {
        let predicate = #Predicate<RecordingSession> { session in
            session.title.localizedStandardContains(query)
        }
        var descriptor = FetchDescriptor<RecordingSession>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 100
        return try modelContext.fetch(descriptor).map(\.dto)
    }

    func fetchSession(id: UUID) throws -> SessionDTO {
        try fetchSessionModel(id: id).dto
    }

    func deleteSession(id: UUID) throws {
        let session = try fetchSessionModel(id: id)
        // Cascade-delete will remove segments and transcriptions
        modelContext.delete(session)
        try modelContext.save()
    }

    // MARK: - Session state for interrupted-session recovery

    func recoverInterruptedSessions() throws -> [SessionDTO] {
        let predicate = #Predicate<RecordingSession> { $0.stateRaw == "active" }
        let descriptor = FetchDescriptor<RecordingSession>(predicate: predicate)
        let sessions = try modelContext.fetch(descriptor)
        for session in sessions {
            session.sessionState = .interrupted
        }
        try modelContext.save()
        return sessions.map(\.dto)
    }

    // MARK: - Segment operations

    func insertSegment(
        id: UUID,
        sessionID: UUID,
        index: Int,
        startOffset: Double,
        duration: Double = 0,
        audioFilePath: String
    ) throws {
        let segment = AudioSegment(
            id: id,
            sessionID: sessionID,
            index: index,
            startOffset: startOffset,
            durationSeconds: duration,
            audioFilePath: audioFilePath
        )
        // Link to parent session
        if let session = try? fetchSessionModel(id: sessionID) {
            segment.session = session
        }
        modelContext.insert(segment)
        try modelContext.save()
    }

    func updateSegmentDuration(id: UUID, duration: Double) throws {
        let segment = try fetchSegmentModel(id: id)
        segment.durationSeconds = duration
        try modelContext.save()
    }

    func markSegmentQueued(id: UUID) async {
        guard let segment = try? fetchSegmentModel(id: id) else { return }
        segment.uploadState = .queued
        try? modelContext.save()
    }

    func markSegmentFailed(id: UUID, failures: Int) async {
        guard let segment = try? fetchSegmentModel(id: id) else { return }
        segment.uploadState = .failed
        segment.failureCount = failures
        try? modelContext.save()
    }

    func fetchPendingSegments() throws -> [SegmentDTO] {
        let states: [String] = [UploadState.pending.rawValue, UploadState.queued.rawValue]
        let predicate = #Predicate<AudioSegment> { states.contains($0.uploadStateRaw) }
        let descriptor = FetchDescriptor<AudioSegment>(predicate: predicate)
        return try modelContext.fetch(descriptor).map(\.dto)
    }

    func fetchSegments(for sessionID: UUID) throws -> [SegmentDTO] {
        let predicate = #Predicate<AudioSegment> { $0.sessionID == sessionID }
        let descriptor = FetchDescriptor<AudioSegment>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.index)]
        )
        return try modelContext.fetch(descriptor).map(\.dto)
    }

    // MARK: - Transcription operations

    func saveTranscription(
        segmentID: UUID,
        text: String,
        confidence: Float,
        language: String,
        source: TranscriptionSource
    ) async {
        do {
            let transcription = TranscriptionSegment(
                segmentID: segmentID,
                text: text,
                confidence: confidence,
                language: language,
                source: source
            )
            // Link to segment
            if let segment = try? fetchSegmentModel(id: segmentID) {
                transcription.segment = segment
                segment.uploadState = .done
            }
            modelContext.insert(transcription)
            try modelContext.save()
        } catch {
            // Persistence failure is non-fatal; log and continue
            print("[DataManagerActor] Failed to save transcription for segment \(segmentID): \(error)")
        }
    }

    // MARK: - Full-text search in transcriptions

    func searchTranscriptions(query: String) throws -> [SegmentDTO] {
        let predicate = #Predicate<TranscriptionSegment> { $0.text.localizedStandardContains(query) }
        let descriptor = FetchDescriptor<TranscriptionSegment>(predicate: predicate)
        let results = try modelContext.fetch(descriptor)
        let segmentIDs = Set(results.map(\.segmentID))

        let segPredicate = #Predicate<AudioSegment> { segmentIDs.contains($0.id) }
        let segDescriptor = FetchDescriptor<AudioSegment>(predicate: segPredicate)
        return try modelContext.fetch(segDescriptor).map(\.dto)
    }

    /// Returns IDs of sessions that contain at least one transcribed segment matching `query`.
    func sessionIDsMatchingTranscription(query: String) throws -> Set<UUID> {
        let predicate = #Predicate<TranscriptionSegment> { $0.text.localizedStandardContains(query) }
        let descriptor = FetchDescriptor<TranscriptionSegment>(predicate: predicate)
        let matches = try modelContext.fetch(descriptor)
        let segmentIDs = Set(matches.map(\.segmentID))
        guard !segmentIDs.isEmpty else { return [] }

        let segPredicate = #Predicate<AudioSegment> { segmentIDs.contains($0.id) }
        let segDescriptor = FetchDescriptor<AudioSegment>(predicate: segPredicate)
        let segments = try modelContext.fetch(segDescriptor)
        return Set(segments.map(\.sessionID))
    }

    // MARK: - Storage cleanup

    func purgeOldAudioFiles(olderThan days: Int = 30) throws {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let predicate = #Predicate<RecordingSession> { session in
            (session.endedAt ?? session.startedAt) < cutoff
        }
        let descriptor = FetchDescriptor<RecordingSession>(predicate: predicate)
        let sessions = try modelContext.fetch(descriptor)
        for session in sessions {
            for segment in session.segments {
                let fullPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Audio", isDirectory: true)
                    .appendingPathComponent(segment.sessionID.uuidString, isDirectory: true)
                    .appendingPathComponent(segment.audioFilePath)
                try? FileManager.default.removeItem(at: fullPath)
            }
        }
    }

    // MARK: - Private model-fetch helpers

    private func fetchSessionModel(id: UUID) throws -> RecordingSession {
        let predicate = #Predicate<RecordingSession> { $0.id == id }
        let descriptor = FetchDescriptor<RecordingSession>(predicate: predicate)
        guard let session = try modelContext.fetch(descriptor).first else {
            throw StorageError.fileNotFound("Session \(id)")
        }
        return session
    }

    private func fetchSegmentModel(id: UUID) throws -> AudioSegment {
        let predicate = #Predicate<AudioSegment> { $0.id == id }
        let descriptor = FetchDescriptor<AudioSegment>(predicate: predicate)
        guard let segment = try modelContext.fetch(descriptor).first else {
            throw StorageError.fileNotFound("Segment \(id)")
        }
        return segment
    }
}

// MARK: - Model -> DTO conversions (kept with models for colocation)

extension RecordingSession {
    var dto: SessionDTO {
        SessionDTO(
            id: id,
            title: title,
            startedAt: startedAt,
            endedAt: endedAt,
            durationSeconds: durationSeconds,
            state: sessionState,
            segmentCount: segments.count,
            transcribedCount: segments.filter { $0.transcription != nil }.count,
            quality: quality
        )
    }
}

extension AudioSegment {
    var dto: SegmentDTO {
        SegmentDTO(
            id: id,
            sessionID: sessionID,
            index: index,
            startOffset: startOffset,
            durationSeconds: durationSeconds,
            audioFilePath: audioFilePath,
            uploadState: uploadState,
            failureCount: failureCount,
            transcriptionText: transcription?.text,
            transcriptionSource: transcription?.source,
            createdAt: createdAt
        )
    }
}
