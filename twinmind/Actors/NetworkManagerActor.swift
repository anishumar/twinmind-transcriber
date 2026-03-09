import Foundation
import Network

// MARK: - NetworkManagerActor
//
// Handles all outbound network operations. Owns connectivity monitoring and
// exposes a single transcription upload entry-point used by TranscriptionActor.

actor NetworkManagerActor {

    // MARK: - Connectivity stream

    nonisolated let connectivityStream: AsyncStream<Bool>
    private let connectivityContinuation: AsyncStream<Bool>.Continuation

    private var isConnected: Bool = true
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "in.maverick.twinmind.network.monitor")

    // MARK: - Init

    init() {
        let (stream, cont) = AsyncStream<Bool>.makeStream()
        connectivityStream = stream
        connectivityContinuation = cont
        Task { await self.startMonitoring() }
    }

    // MARK: - Connectivity monitoring

    private func startMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { [weak self] in
                await self?.updateConnectivity(connected)
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func updateConnectivity(_ connected: Bool) {
        isConnected = connected
        connectivityContinuation.yield(connected)
    }

    func currentlyConnected() -> Bool { isConnected }

    // MARK: - Transcription upload

    /// Uploads an audio segment to Deepgram and returns a TranscriptionUpdate.
    /// Throws NetworkError or TranscriptionError on failure.
    func uploadSegment(_ payload: SegmentReadyPayload) async throws -> TranscriptionUpdate {
        guard isConnected else { throw TranscriptionError.offline }

        guard let key = KeychainService.shared.deepgramAPIKey, !key.isEmpty else {
            throw TranscriptionError.apiKeyMissing
        }

        let service = DeepgramAPIService(apiKey: key)
        let response = try await service.transcribe(fileURL: payload.url)
        return TranscriptionUpdate(
            segmentID: payload.segmentID,
            sessionID: payload.sessionID,
            segmentIndex: payload.index,
            text: response.text.trimmingCharacters(in: .whitespacesAndNewlines),
            source: .deepgram,
            confidence: Float(response.confidence),
            language: "en"
        )
    }
}
