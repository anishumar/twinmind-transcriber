import AVFoundation
import Accelerate
import Foundation

// MARK: - AudioRecorderActor
//
// Owns the entire AVAudioEngine lifecycle. All audio engine state (start/stop/pause,
// interruption recovery, route-change handling, file writing) is coordinated here.
//
// Thread-safety contract:
//   • Actor methods run on the actor's serial executor.
//   • AVAudioEngine tap callback runs on a high-priority audio I/O thread.
//   • `currentWriteFile` is protected by `fileLock` to guard the critical section
//     between the tap (writer) and the actor (file rotation).

actor AudioRecorderActor {

    // MARK: - Public streams

    /// Emits audio state transitions consumed by SessionManager.
    nonisolated let stateStream: AsyncStream<AudioState>
    /// Emits completed segment payloads for the TranscriptionActor.
    nonisolated let segmentStream: AsyncStream<SegmentReadyPayload>
    /// Emits normalised audio power level [0, 1] for the waveform UI (≈10 Hz).
    nonisolated let levelStream: AsyncStream<Float>

    // MARK: - Private continuations

    private let stateContinuation: AsyncStream<AudioState>.Continuation
    private let segmentContinuation: AsyncStream<SegmentReadyPayload>.Continuation
    private let levelContinuation: AsyncStream<Float>.Continuation

    // MARK: - Audio engine

    private var engine: AVAudioEngine?
    private let session: AVAudioSession = .sharedInstance()

    // MARK: - Current session state

    private var currentSessionID: UUID?
    private var currentSegmentIndex: Int = 0
    private var sessionStartDate: Date?
    private var segmentStartOffset: Double = 0

    // MARK: - Segment timer

    private var segmentTimerTask: Task<Void, Never>?
    private var segmentDuration: Double = 30.0

    // MARK: - Audio quality

    private var quality: RecordingQuality = .standard

    // MARK: - File writing (guarded by fileLock for tap-vs-actor cross-thread safety)

    private let fileLock = NSLock()
    /// Written from the audio tap thread; rotated by actor during segment sealing.
    nonisolated(unsafe) private var currentWriteFile: AVAudioFile?
    nonisolated(unsafe) private var currentSegmentURL: URL?

    // MARK: - Notification observers

    private var interruptionObserverTask: Task<Void, Never>?
    private var routeChangeObserverTask: Task<Void, Never>?
    private var mediaServicesResetTask: Task<Void, Never>?

    // MARK: - State

    private var audioState: AudioState = .idle
    private var pendingRouteChangeRecovery = false

    // MARK: - Init

    init() {
        let (ss, sc) = AsyncStream<AudioState>.makeStream()
        let (segs, segc) = AsyncStream<SegmentReadyPayload>.makeStream()
        let (ls, lc) = AsyncStream<Float>.makeStream()
        stateStream = ss
        segmentStream = segs
        levelStream = ls
        stateContinuation = sc
        segmentContinuation = segc
        levelContinuation = lc
    }

    // MARK: - Public API

    func startRecording(
        sessionID: UUID,
        quality: RecordingQuality = .standard
    ) async throws {
        guard audioState == .idle || audioState == .stopped else {
            throw RecordingError.alreadyRecording
        }
        guard await checkMicrophonePermission() else {
            throw RecordingError.permissionDenied
        }
        try checkStorageAvailability()

        self.quality = quality
        currentSessionID = sessionID
        currentSegmentIndex = 0
        segmentStartOffset = 0
        sessionStartDate = Date()

        try configureAudioSession()
        try startEngine()
        registerNotificationObservers()
        startSegmentTimer()
        updateState(.recording)
        print("[DEBUG] Recording started. Transcription = after each 30s segment only (no live streaming). Look for [AFTER 30s] Segment sealed → [TRANSCRIBE] → [AFTER 30s] Transcribed → [UI] Received.")
    }

    func stopRecording() async -> Double {
        let elapsed = elapsedSessionTime()
        segmentTimerTask?.cancel()
        segmentTimerTask = nil
        await sealCurrentSegment(isLast: true)
        stopEngine()
        deactivateAudioSession()
        cancelObservers()
        updateState(.stopped)
        currentSessionID = nil
        return elapsed
    }

    func pauseRecording() async {
        guard audioState == .recording else { return }
        segmentTimerTask?.cancel()
        segmentTimerTask = nil
        await sealCurrentSegment(isLast: false)
        engine?.pause()
        updateState(.paused)
    }

    func resumeRecording() async throws {
        guard audioState == .paused else { return }
        try session.setActive(true)
        try engine?.start()
        startSegmentTimer()
        updateState(.recording)
    }

    func currentElapsedSeconds() -> Double { elapsedSessionTime() }

    // MARK: - Audio Session Configuration

    private func configureAudioSession() throws {
        do {
            // On device, avoid .mixWithOthers if it causes SessionCore errors; record-only doesn't need it.
            try session.setCategory(.record, mode: .default)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("[AudioRecorder] Session config failed: \(error.localizedDescription) (\((error as NSError).code))")
            throw RecordingError.audioSessionFailed(error)
        }
    }

    private func deactivateAudioSession() {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Engine Lifecycle

    private func startEngine() throws {
        let eng = AVAudioEngine()
        engine = eng

        let inputNode = eng.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        // Open the first segment file before installing the tap
        openNewSegmentFile(format: format)

        // Tap callback runs on a real-time audio thread — write directly to file
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) {
            [weak self] buffer, _ in
            guard let self else { return }
            self.writeBufferToFile(buffer)
            let level = self.computePowerLevel(buffer)
            self.levelContinuation.yield(level)
        }

        eng.prepare()
        do {
            try eng.start()
        } catch {
            engine = nil
            print("[AudioRecorder] Engine start failed: \(error.localizedDescription) (\((error as NSError).code))")
            throw RecordingError.engineStartFailed(error)
        }
    }

    private func stopEngine() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        fileLock.lock()
        currentWriteFile = nil
        currentSegmentURL = nil
        fileLock.unlock()
    }

    private func restartEngine() async {
        stopEngine()
        do {
            try startEngine()
        } catch {
            updateState(.interrupted(reason: .unknown))
        }
    }

    // MARK: - Tap-safe file writing (called from audio I/O thread)

    /// Must never be actor-isolated — called from the audio tap on a real-time thread.
    nonisolated private func writeBufferToFile(_ buffer: AVAudioPCMBuffer) {
        fileLock.lock()
        defer { fileLock.unlock() }
        try? currentWriteFile?.write(from: buffer)
    }

    // MARK: - Segment management

    private func openNewSegmentFile(format: AVAudioFormat) {
        guard let sessionID = currentSessionID else { return }
        let url = segmentFileURL(sessionID: sessionID, index: currentSegmentIndex)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        fileLock.lock()
        currentWriteFile = try? AVAudioFile(forWriting: url, settings: settings)
        currentSegmentURL = url
        fileLock.unlock()

        // Apply file-level encryption immediately
        try? (url as NSURL).setResourceValue(
            URLFileProtection.completeUnlessOpen,
            forKey: .fileProtectionKey
        )
    }

    private func sealCurrentSegment(isLast: Bool) async {
        fileLock.lock()
        let sealedURL = currentSegmentURL
        currentWriteFile = nil
        currentSegmentURL = nil
        fileLock.unlock()

        guard let url = sealedURL,
              let sessionID = currentSessionID,
              FileManager.default.fileExists(atPath: url.path) else { return }

        // Upgrade to full protection once writing is complete
        try? (url as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)

        let duration = isLast ? elapsedSinceSegmentStart() : segmentDuration
        let payload = SegmentReadyPayload(
            segmentID: UUID(),
            sessionID: sessionID,
            url: url,
            index: currentSegmentIndex,
            startOffset: segmentStartOffset,
            duration: duration
        )
        // DEBUG: Segment sealed (every 30s) — sent for transcription
        print("[DEBUG] [AFTER 30s] Segment sealed → index=\(currentSegmentIndex), startOffset=\(String(format: "%.1f", segmentStartOffset))s, duration=\(String(format: "%.1f", duration))s, file=\(url.lastPathComponent)")
        segmentContinuation.yield(payload)

        if !isLast {
            currentSegmentIndex += 1
            segmentStartOffset += segmentDuration
            guard let eng = engine else { return }
            let format = eng.inputNode.outputFormat(forBus: 0)
            openNewSegmentFile(format: format)
        }
    }

    private func startSegmentTimer() {
        segmentTimerTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(segmentDuration))
                if Task.isCancelled { break }
                await sealCurrentSegment(isLast: false)
            }
        }
    }

    // MARK: - Notification observers

    private func registerNotificationObservers() {
        interruptionObserverTask = Task { [weak self] in
            guard let self else { return }
            for await note in NotificationCenter.default.stream(
                for: AVAudioSession.interruptionNotification
            ) {
                await self.handleInterruption(note)
            }
        }

        routeChangeObserverTask = Task { [weak self] in
            guard let self else { return }
            for await note in NotificationCenter.default.stream(
                for: AVAudioSession.routeChangeNotification
            ) {
                await self.handleRouteChange(note)
            }
        }

        mediaServicesResetTask = Task { [weak self] in
            guard let self else { return }
            for await _ in NotificationCenter.default.stream(
                for: AVAudioSession.mediaServicesWereResetNotification
            ) {
                await self.handleMediaServicesReset()
            }
        }
    }

    private func cancelObservers() {
        interruptionObserverTask?.cancel()
        routeChangeObserverTask?.cancel()
        mediaServicesResetTask?.cancel()
        interruptionObserverTask = nil
        routeChangeObserverTask = nil
        mediaServicesResetTask = nil
    }

    // MARK: - Interruption handling

    private func handleInterruption(_ notification: Notification) async {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else { return }

        switch type {
        case .began:
            // iOS pauses the engine automatically; update our state
            segmentTimerTask?.cancel()
            segmentTimerTask = nil
            let reason = interruptionReason(from: userInfo)
            updateState(.interrupted(reason: reason))

        case .ended:
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume) {
                do {
                    try session.setActive(true)
                    try engine?.start()
                    startSegmentTimer()
                    updateState(.recording)
                } catch {
                    updateState(.interrupted(reason: .unknown))
                }
            }
            // If shouldResume is absent, wait for user to manually resume

        @unknown default:
            break
        }
    }

    private func interruptionReason(from userInfo: [AnyHashable: Any]) -> InterruptionReason {
        if #available(iOS 14.5, *) {
            if let reasonValue = userInfo[AVAudioSessionInterruptionReasonKey] as? UInt,
               let reason = AVAudioSession.InterruptionReason(rawValue: reasonValue) {
                switch reason {
                case .default:    return .unknown
                case .appWasSuspended: return .appSuspended
                case .builtInMicMuted: return .unknown
                @unknown default:  return .unknown
                }
            }
        }
        return .unknown
    }

    // MARK: - Route change handling

    private func handleRouteChange(_ notification: Notification) async {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        else { return }

        switch reason {
        case .oldDeviceUnavailable:
            // Device removed (e.g. headphones unplugged) — restart engine on new route
            guard audioState == .recording else { return }
            await sealCurrentSegment(isLast: false)
            await restartEngine()
            startSegmentTimer()
            updateState(.recording)

        case .newDeviceAvailable:
            // New device connected — AVAudioEngine auto-routes, nothing needed
            break

        case .categoryChange:
            // Another app changed the category; reconfigure if we're still recording
            if audioState == .recording {
                try? configureAudioSession()
            }

        default:
            break
        }
    }

    // MARK: - Media services reset

    private func handleMediaServicesReset() async {
        // Must fully rebuild engine and session after reset
        engine = nil
        fileLock.lock()
        currentWriteFile = nil
        currentSegmentURL = nil
        fileLock.unlock()
        updateState(.interrupted(reason: .mediaServicesReset))

        do {
            try configureAudioSession()
            try startEngine()
            startSegmentTimer()
            updateState(.recording)
        } catch {
            updateState(.stopped)
        }
    }

    // MARK: - Helpers

    private func elapsedSessionTime() -> Double {
        guard let start = sessionStartDate else { return 0 }
        return Date().timeIntervalSince(start)
    }

    private func elapsedSinceSegmentStart() -> Double {
        max(0, elapsedSessionTime() - segmentStartOffset)
    }

    private func segmentFileURL(sessionID: UUID, index: Int) -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Audio", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("segment_\(String(format: "%04d", index)).m4a")
    }

    private func checkMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied:  return false
        case .undetermined:
            return await withCheckedContinuation { cont in
                AVAudioApplication.requestRecordPermission { granted in
                    cont.resume(returning: granted)
                }
            }
        @unknown default: return false
        }
    }

    private func checkStorageAvailability() throws {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let available = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage) ?? 0
        // Require at least 100 MB free
        guard available > 100 * 1_024 * 1_024 else {
            throw RecordingError.insufficientStorage
        }
    }

    private func computePowerLevel(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
        // Convert to 0..1 roughly mapping -60dB..0dB
        let db = 20 * log10(max(rms, 1e-9))
        return Float(max(0, min(1, (db + 60) / 60)))
    }

    private func updateState(_ newState: AudioState) {
        audioState = newState
        stateContinuation.yield(newState)
    }

    var currentInputDeviceName: String {
        session.currentRoute.inputs.first?.portName ?? "Unknown"
    }
}
