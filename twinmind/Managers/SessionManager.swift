import Foundation
import SwiftUI
import SwiftData
import WidgetKit

// MARK: - SessionManager
//
// The single @MainActor coordinator that drives the UI and wires together
// all actors. The UI exclusively reads from this object's published state.

@MainActor
@Observable
final class SessionManager {

    // MARK: - Published state (read by SwiftUI)

    var audioState: AudioState = .idle
    var currentSession: SessionDTO?
    var transcribedCount: Int = 0
    var totalSegmentCount: Int = 0
    var audioLevel: Float = 0
    var elapsedSeconds: Double = 0
    var inputDeviceName: String = "iPhone Microphone"
    var appError: AppErrorBox?
    var isOnline: Bool = true

    private var sessionStartDate: Date?

    // MARK: - Dependencies

    let audioRecorder: AudioRecorderActor
    let transcriptionActor: TranscriptionActor
    let dataManager: DataManagerActor
    let networkManager: NetworkManagerActor
    var liveActivityManager: LiveActivityManager?

    // MARK: - Internal

    private var elapsedTimer: Task<Void, Never>?
    private var stateObserverTask: Task<Void, Never>?
    private var segmentObserverTask: Task<Void, Never>?
    private var levelObserverTask: Task<Void, Never>?
    private var transcriptionObserverTask: Task<Void, Never>?
    private var connectivityObserverTask: Task<Void, Never>?

    // MARK: - Init

    init(
        audioRecorder: AudioRecorderActor,
        transcriptionActor: TranscriptionActor,
        dataManager: DataManagerActor,
        networkManager: NetworkManagerActor = NetworkManagerActor()
    ) {
        self.audioRecorder = audioRecorder
        self.transcriptionActor = transcriptionActor
        self.dataManager = dataManager
        self.networkManager = networkManager
        startObservers()
        Task { await recoverInterruptedSessions() }
    }

    // MARK: - Recording control

    func startRecording(
        name: String? = nil,
        quality: RecordingQuality = .standard
    ) async throws -> UUID {
        let sessionID = UUID()
        let title = name ?? DateFormatters.defaultSessionTitle()

        do {
            let payload = SessionCreationPayload(
                id: sessionID,
                title: title,
                quality: quality,
                startedAt: Date()
            )
            try await dataManager.insertSession(payload)

            try await audioRecorder.startRecording(sessionID: sessionID, quality: quality)

            let sessionDTO = SessionDTO(
                id: sessionID,
                title: title,
                startedAt: Date(),
                endedAt: nil,
                durationSeconds: 0,
                state: .active,
                segmentCount: 0,
                transcribedCount: 0,
                quality: quality
            )
            currentSession = sessionDTO
            transcribedCount = 0
            totalSegmentCount = 0
            elapsedSeconds = 0
            sessionStartDate = Date()

            startElapsedTimer()
            liveActivityManager?.startActivity(session: sessionDTO, inputDevice: inputDeviceName)
            WidgetSharedStore.write(isRecording: true, elapsedSeconds: 0, sessionStartDate: sessionStartDate, sessionTitle: title, transcribedCount: 0, totalSegmentCount: 0)
            WidgetCenter.shared.reloadAllTimelines()
            return sessionID

        } catch {
            if let le = error as? any LocalizedError {
                appError = AppErrorBox(error: le)
            }
            throw error
        }
    }

    func stopRecording() async -> SessionSummaryDTO? {
        let isActive: Bool
        switch audioState {
        case .recording, .paused: isActive = true
        default: isActive = false
        }
        guard isActive else { return nil }

        let duration = await audioRecorder.stopRecording()
        elapsedTimer?.cancel()
        elapsedTimer = nil

        guard let session = currentSession else { return nil }

        try? await dataManager.finalizeSession(
            id: session.id,
            endedAt: Date(),
            duration: duration,
            state: .completed
        )

        let summary = SessionSummaryDTO(
            sessionID: session.id,
            title: session.title,
            durationFormatted: DateFormatters.elapsedString(from: duration),
            segmentCount: totalSegmentCount,
            transcribedCount: transcribedCount
        )

        liveActivityManager?.endActivity()
        currentSession = nil
        WidgetSharedStore.write(isRecording: false, sessionStartDate: nil)
        WidgetCenter.shared.reloadAllTimelines()
        return summary
    }

    func pauseRecording() async {
        await audioRecorder.pauseRecording()
    }

    func retryQueuedTranscriptions() async {
        await transcriptionActor.retryQueuedSegments()
    }

    func resumeRecording() async throws {
        try await audioRecorder.resumeRecording()
    }

    // MARK: - Observers

    private func startObservers() {
        // Audio state changes
        stateObserverTask = Task { [weak self] in
            guard let self else { return }
            for await state in await self.audioRecorder.stateStream {
                // Fetch device name on actor before hopping to MainActor
                let deviceName = await self.audioRecorder.currentInputDeviceName
                await MainActor.run {
                    self.audioState = state
                    self.inputDeviceName = deviceName
                    let isRecording = (state == .recording || state == .paused)
                    WidgetSharedStore.write(
                        isRecording: isRecording,
                        elapsedSeconds: self.elapsedSeconds,
                        sessionStartDate: isRecording ? self.sessionStartDate : nil,
                        sessionTitle: self.currentSession?.title,
                        transcribedCount: self.transcribedCount,
                        totalSegmentCount: self.totalSegmentCount
                    )
                    self.liveActivityManager?.update(
                        state: state,
                        elapsed: self.elapsedSeconds,
                        inputDevice: deviceName,
                        transcribed: self.transcribedCount,
                        total: self.totalSegmentCount,
                        level: self.audioLevel
                    )
                }
            }
        }

        // New segment ready — route to TranscriptionActor and persist
        segmentObserverTask = Task { [weak self] in
            guard let self else { return }
            for await payload in await self.audioRecorder.segmentStream {
                await MainActor.run { self.totalSegmentCount += 1 }

                // Persist segment record (include duration so UI shows correct seconds)
                try? await self.dataManager.insertSegment(
                    id: payload.segmentID,
                    sessionID: payload.sessionID,
                    index: payload.index,
                    startOffset: payload.startOffset,
                    duration: payload.duration,
                    audioFilePath: payload.url.lastPathComponent
                )

                // Kick off transcription
                await self.transcriptionActor.enqueue(payload)
            }
        }

        // Audio level for waveform
        levelObserverTask = Task { [weak self] in
            guard let self else { return }
            for await level in await self.audioRecorder.levelStream {
                await MainActor.run { self.audioLevel = level }
            }
        }

        // Transcription updates
        transcriptionObserverTask = Task { [weak self] in
            guard let self else { return }
            for await update in await self.transcriptionActor.updateStream {
                await MainActor.run {
                    self.transcribedCount += 1
                    let isRec = self.audioState == .recording || self.audioState == .paused
                    WidgetSharedStore.write(
                        isRecording: isRec,
                        elapsedSeconds: self.elapsedSeconds,
                        sessionStartDate: isRec ? self.sessionStartDate : nil,
                        sessionTitle: self.currentSession?.title,
                        transcribedCount: self.transcribedCount,
                        totalSegmentCount: self.totalSegmentCount
                    )
                    // DEBUG: UI received transcribed text (same as "after 30s" — no live streaming in this app)
                    print("[DEBUG] [UI] Received transcription #\(self.transcribedCount): segment \(update.segmentIndex) → \"\(update.text)\"")
                    self.liveActivityManager?.update(
                        state: self.audioState,
                        elapsed: self.elapsedSeconds,
                        inputDevice: self.inputDeviceName,
                        transcribed: self.transcribedCount,
                        total: self.totalSegmentCount,
                        level: self.audioLevel
                    )
                }
            }
        }

        // Network connectivity banner
        connectivityObserverTask = Task { [weak self] in
            guard let self else { return }
            for await connected in await self.networkManager.connectivityStream {
                await MainActor.run { self.isOnline = connected }
            }
        }
    }

    // MARK: - Elapsed timer

    private func startElapsedTimer() {
        elapsedTimer?.cancel()
        let start = Date()
        elapsedTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { break }
                let elapsed = Date().timeIntervalSince(start)
                await MainActor.run {
                    self?.elapsedSeconds = elapsed
                    if let s = self, s.audioState == .recording || s.audioState == .paused {
                        WidgetSharedStore.write(
                            isRecording: true,
                            elapsedSeconds: elapsed,
                            sessionStartDate: s.sessionStartDate,
                            sessionTitle: s.currentSession?.title,
                            transcribedCount: s.transcribedCount,
                            totalSegmentCount: s.totalSegmentCount
                        )
                    }
                }
            }
        }
    }

    // MARK: - Interrupted session recovery

    private func recoverInterruptedSessions() async {
        _ = try? await dataManager.recoverInterruptedSessions()
    }
}
