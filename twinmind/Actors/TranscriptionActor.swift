import Foundation

// MARK: - TranscriptionActor
//
// Drives the transcription pipeline:
// - Deepgram API first (retry with exponential backoff)
// - Offline queuing when network unavailable
// - Fallback to Apple Speech when no Deepgram key or after 5+ consecutive API failures

actor TranscriptionActor {

    // MARK: - Public stream

    nonisolated let updateStream: AsyncStream<TranscriptionUpdate>
    private let updateContinuation: AsyncStream<TranscriptionUpdate>.Continuation

    // MARK: - Dependencies

    private let networkManager: NetworkManagerActor
    private let dataManager: DataManagerActor
    private let speechFallback = AppleSpeechFallbackSerializer()

    // MARK: - State

    private let maxRetries = 5
    private var consecutiveFailures = 0
    private var pendingOfflineSegments: [SegmentReadyPayload] = []
    private let maxConcurrentUploads = 3
    private let segmentInputStream: AsyncStream<SegmentReadyPayload>
    private var queueContinuation: AsyncStream<SegmentReadyPayload>.Continuation?

    // MARK: - Init

    init(networkManager: NetworkManagerActor, dataManager: DataManagerActor) {
        self.networkManager = networkManager
        self.dataManager = dataManager

        let (us, uc) = AsyncStream<TranscriptionUpdate>.makeStream()
        updateStream = us
        updateContinuation = uc

        let (ss, sc) = AsyncStream<SegmentReadyPayload>.makeStream(
            bufferingPolicy: .bufferingNewest(16)
        )
        segmentInputStream = ss
        queueContinuation = sc

        Task { await self.startProcessingLoop() }
        Task { await self.observeConnectivity() }
    }

    // MARK: - Enqueue a new segment

    func enqueue(_ payload: SegmentReadyPayload) {
        queueContinuation?.yield(payload)
    }

    // MARK: - Retry persisted queued/pending segments (e.g. triggered by pull-to-refresh)

    func retryQueuedSegments() async {
        guard let pending = try? await dataManager.fetchPendingSegments() else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for seg in pending {
            let url = docs
                .appendingPathComponent("Audio", isDirectory: true)
                .appendingPathComponent(seg.sessionID.uuidString, isDirectory: true)
                .appendingPathComponent(seg.audioFilePath)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let payload = SegmentReadyPayload(
                segmentID: seg.id,
                sessionID: seg.sessionID,
                url: url,
                index: seg.index,
                startOffset: seg.startOffset,
                duration: seg.durationSeconds
            )
            enqueue(payload)
        }
    }

    // MARK: - Processing loop

    private func startProcessingLoop() async {
        await withTaskGroup(of: Void.self) { group in
            var inFlight = 0

            for await payload in segmentInputStream {
                // Throttle concurrent uploads
                while inFlight >= maxConcurrentUploads {
                    await group.next()
                    inFlight -= 1
                }
                inFlight += 1
                group.addTask { [weak self] in
                    await self?.process(payload)
                }
            }

            // Drain remaining tasks
            for await _ in group {}
        }
    }

    private func process(_ payload: SegmentReadyPayload) async {
        print("[TRANSCRIBE] Starting segment index=\(payload.index), startOffset=\(String(format: "%.1f", payload.startOffset))s")

        // Offline: queue for later
        let online = await networkManager.currentlyConnected()
        if !online {
            await queueOffline(payload)
            return
        }

        // No Deepgram API key: fall back to Apple Speech immediately
        let hasDeepgram = (KeychainService.shared.deepgramAPIKey ?? "").isEmpty == false
        if !hasDeepgram {
            await transcribeWithFallback(payload)
            return
        }

        // Try Deepgram API with retries (exponential backoff)
        for attempt in 0..<maxRetries {
            do {
                let update = try await networkManager.uploadSegment(payload)
                consecutiveFailures = 0
                await saveTranscription(update, segmentID: payload.segmentID)
                updateContinuation.yield(update)
                print("[TRANSCRIBE] Segment \(payload.index) done (\(update.source.displayName)): \"\(update.text.prefix(50))...\"")
                return
            } catch TranscriptionError.offline {
                await queueOffline(payload)
                return
            } catch TranscriptionError.apiKeyMissing {
                await transcribeWithFallback(payload)
                return
            } catch NetworkError.noConnection, NetworkError.timeout {
                await queueOffline(payload)
                return
            } catch TranscriptionError.rateLimited {
                let delay = pow(2.0, Double(attempt))
                try? await Task.sleep(for: .seconds(delay))
                continue
            } catch {
                let delay = pow(2.0, Double(attempt))
                if attempt < maxRetries - 1 {
                    try? await Task.sleep(for: .seconds(delay))
                    continue
                }
                break
            }
        }

        // 5+ consecutive failures (or max retries for this segment): fall back to Apple Speech
        consecutiveFailures += 1
        print("[TRANSCRIBE] API failed \(consecutiveFailures)x, falling back to Apple Speech for segment \(payload.index)")
        await transcribeWithFallback(payload)
    }

    // MARK: - Offline queue

    private func queueOffline(_ payload: SegmentReadyPayload) async {
        pendingOfflineSegments.append(payload)
        await dataManager.markSegmentQueued(id: payload.segmentID)
    }

    private func drainOfflineQueue() async {
        let queued = pendingOfflineSegments
        pendingOfflineSegments.removeAll()
        for payload in queued {
            enqueue(payload)
        }
    }

    private func observeConnectivity() async {
        for await connected in await networkManager.connectivityStream {
            if connected && !pendingOfflineSegments.isEmpty {
                await drainOfflineQueue()
            }
        }
    }

    // MARK: - Apple Speech fallback

    private func transcribeWithFallback(_ payload: SegmentReadyPayload) async {
        do {
            let text = try await speechFallback.transcribe(fileURL: payload.url)
            consecutiveFailures = 0  // Reset on Apple Speech success
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let update = TranscriptionUpdate(
                segmentID: payload.segmentID,
                sessionID: payload.sessionID,
                segmentIndex: payload.index,
                text: trimmed,
                source: .appleSpeech,
                confidence: 0.8,
                language: "en"
            )
            await saveTranscription(update, segmentID: payload.segmentID)
            updateContinuation.yield(update)
            // DEBUG: Transcribed text (after 30s segment)
            if trimmed.isEmpty {
                print("[DEBUG] [AFTER 30s] Transcribed segment \(payload.index): \"\" (empty)")
            } else {
                print("[DEBUG] [AFTER 30s] Transcribed segment \(payload.index): \"\(trimmed)\"")
            }
        } catch {
            // Short/silent segments often fail with Apple Speech. Save as "no speech" so we don't show "Transcription failed".
            let noSpeech = TranscriptionUpdate(
                segmentID: payload.segmentID,
                sessionID: payload.sessionID,
                segmentIndex: payload.index,
                text: "",
                source: .appleSpeech,
                confidence: 0,
                language: "en"
            )
            await saveTranscription(noSpeech, segmentID: payload.segmentID)
            updateContinuation.yield(noSpeech)
            // DEBUG: Apple Speech threw (silence/short) — stored as empty
            print("[DEBUG] [AFTER 30s] Segment \(payload.index): (no speech / recognizer error) → stored as empty. Error: \(error.localizedDescription)")
        }
    }

    // MARK: - Data persistence helpers

    private func saveTranscription(_ update: TranscriptionUpdate, segmentID: UUID) async {
        await dataManager.saveTranscription(
            segmentID: segmentID,
            text: update.text,
            confidence: update.confidence,
            language: update.language,
            source: update.source
        )
    }

    private func markSegmentFailed(_ id: UUID, failures: Int) async {
        await dataManager.markSegmentFailed(id: id, failures: failures)
    }
}
