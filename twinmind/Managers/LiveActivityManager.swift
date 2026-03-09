import ActivityKit
import Foundation

// MARK: - LiveActivityManager
//
// @MainActor class that manages a single Activity<RecordingAttributes> lifecycle.
// Updates are debounced to 1-second intervals to stay within ActivityKit's
// update-rate budget. Critical state changes (interruptions) bypass the debounce.

@MainActor
final class LiveActivityManager {

    private var activity: Activity<RecordingAttributes>?
    private var lastUpdateDate: Date = .distantPast
    private var pendingUpdateTask: Task<Void, Never>?

    /// Minimum seconds between routine updates (rate-limit guard).
    private let updateInterval: TimeInterval = 1.0

    // MARK: - Lifecycle

    func startActivity(session: SessionDTO, inputDevice: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let attributes = RecordingAttributes(
            sessionID: session.id,
            sessionTitle: session.title
        )
        let state = RecordingAttributes.ContentState(
            recordingState: .recording,
            elapsedSeconds: 0,
            inputDeviceName: inputDevice,
            transcribedCount: 0,
            totalSegmentCount: 0,
            audioLevel: 0
        )

        do {
            activity = try Activity.request(
                attributes: attributes,
                contentState: state,
                pushType: nil
            )
        } catch {
            print("[LiveActivityManager] Failed to start activity: \(error)")
        }
    }

    func endActivity() {
        pendingUpdateTask?.cancel()
        let state = RecordingAttributes.ContentState.idle
        Task {
            await activity?.end(
                ActivityContent(state: state, staleDate: nil),
                dismissalPolicy: .after(Date().addingTimeInterval(5))
            )
            activity = nil
        }
    }

    // MARK: - State updates

    func update(
        state audioState: AudioState,
        elapsed: Double,
        inputDevice: String,
        transcribed: Int,
        total: Int,
        level: Float
    ) {
        let recordingState = RecordingState(audioState: audioState)
        let interruptionLabel: String? = {
            if case .interrupted(let reason) = audioState { return reason.rawValue }
            return nil
        }()

        let content = RecordingAttributes.ContentState(
            recordingState: recordingState,
            elapsedSeconds: elapsed,
            inputDeviceName: inputDevice,
            transcribedCount: transcribed,
            totalSegmentCount: total,
            audioLevel: level,
            interruptionLabel: interruptionLabel
        )

        // Interruptions bypass debounce for immediacy
        if case .interrupted = audioState {
            pushUpdate(content)
            return
        }

        scheduleDebounced(content: content)
    }

    // MARK: - Private

    private func scheduleDebounced(content: RecordingAttributes.ContentState) {
        pendingUpdateTask?.cancel()
        pendingUpdateTask = Task { [weak self] in
            guard let self else { return }
            let now = Date()
            let timeSinceLast = now.timeIntervalSince(lastUpdateDate)
            if timeSinceLast < updateInterval {
                let delay = updateInterval - timeSinceLast
                try? await Task.sleep(for: .seconds(delay))
            }
            if !Task.isCancelled {
                pushUpdate(content)
            }
        }
    }

    private func pushUpdate(_ content: RecordingAttributes.ContentState) {
        lastUpdateDate = Date()
        Task {
            await activity?.update(ActivityContent(state: content, staleDate: nil))
        }
    }
}

// MARK: - RecordingState conversion from AudioState

extension RecordingState {
    init(audioState: AudioState) {
        switch audioState {
        case .recording:      self = .recording
        case .paused:         self = .paused
        case .interrupted:    self = .interrupted
        case .idle, .stopped: self = .stopped
        }
    }
}
