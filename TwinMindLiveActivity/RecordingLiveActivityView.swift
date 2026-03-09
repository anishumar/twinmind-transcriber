import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Live Activity Views
//
// These views are used by the Live Activity widget extension.
// Add this file to the extension target in addition to the main app.

struct RecordingLiveActivityView: View {
    let context: ActivityViewContext<RecordingAttributes>

    var body: some View {
        lockScreenView
    }

    // MARK: - Lock Screen / StandBy view

    private var lockScreenView: some View {
        VStack(spacing: 8) {
            HStack {
                stateBadge
                Spacer()
                Text(context.state.elapsedFormatted)
                    .font(.system(.headline, design: .monospaced))
                    .foregroundStyle(.primary)
            }

            HStack(spacing: 4) {
                Image(systemName: "mic.fill")
                    .font(.caption)
                Text(context.state.inputDeviceName)
                    .font(.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)

            // Transcription progress bar
            if context.state.totalSegmentCount > 0 {
                VStack(spacing: 2) {
                    ProgressView(
                        value: Double(context.state.transcribedCount),
                        total: Double(context.state.totalSegmentCount)
                    )
                    .tint(stateColor)
                    HStack {
                        Text("\(context.state.transcribedCount)/\(context.state.totalSegmentCount) transcribed")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
        }
        .padding()
        .activityBackgroundTint(Color(.systemBackground))
    }

    // MARK: - Subviews

    private var stateBadge: some View {
        Label {
            Text(stateLabel)
                .font(.caption.weight(.semibold))
        } icon: {
            Circle()
                .fill(stateColor)
                .frame(width: 8, height: 8)
                .overlay {
                    if context.state.recordingState == .recording {
                        Circle()
                            .fill(stateColor.opacity(0.4))
                            .frame(width: 14, height: 14)
                    }
                }
        }
    }

    private var stateLabel: String {
        switch context.state.recordingState {
        case .recording:    return "Recording"
        case .paused:       return "Paused"
        case .stopped:      return "Stopped"
        case .interrupted:  return context.state.interruptionLabel ?? "Interrupted"
        }
    }

    private var stateColor: Color {
        switch context.state.recordingState {
        case .recording:    return .red
        case .paused:       return .orange
        case .stopped:      return .secondary
        case .interrupted:  return .yellow
        }
    }
}

// MARK: - Dynamic Island Views

struct RecordingDynamicIslandCompactLeadingView: View {
    let context: ActivityViewContext<RecordingAttributes>

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "mic.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: context.state.recordingState == .recording)
            Text(context.state.elapsedFormatted)
                .font(.system(.caption2, design: .monospaced))
                .monospacedDigit()
        }
    }
}

struct RecordingDynamicIslandCompactTrailingView: View {
    let context: ActivityViewContext<RecordingAttributes>

    var body: some View {
        if context.state.totalSegmentCount > 0 {
            Text(context.state.transcriptionProgress)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct RecordingDynamicIslandExpandedView: View {
    let context: ActivityViewContext<RecordingAttributes>

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.sessionTitle)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: "mic.fill")
                            .font(.caption2)
                        Text(context.state.inputDeviceName)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Text(context.state.elapsedFormatted)
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
            }

            // Audio level bars
            AudioLevelView(level: context.state.audioLevel)
                .frame(height: 24)

            if context.state.totalSegmentCount > 0 {
                HStack {
                    Text("\(context.state.transcribedCount)/\(context.state.totalSegmentCount) segments transcribed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                ProgressView(
                    value: Double(context.state.transcribedCount),
                    total: Double(max(1, context.state.totalSegmentCount))
                )
                .tint(.blue)
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - RecordingLiveActivityWidget (ActivityConfiguration entry point)

struct RecordingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            RecordingLiveActivityView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    RecordingDynamicIslandExpandedView(context: context)
                }
            } compactLeading: {
                RecordingDynamicIslandCompactLeadingView(context: context)
            } compactTrailing: {
                RecordingDynamicIslandCompactTrailingView(context: context)
            } minimal: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse, isActive: context.state.recordingState == .recording)
            }
        }
    }
}

// MARK: - Audio Level Visualiser

struct AudioLevelView: View {
    let level: Float
    private let barCount = 20

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(0..<barCount, id: \.self) { i in
                    let threshold = Float(i) / Float(barCount)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(threshold < level ? Color.red : Color.secondary.opacity(0.3))
                        .frame(width: (geo.size.width - CGFloat(barCount - 1) * 2) / CGFloat(barCount))
                }
            }
        }
    }
}
