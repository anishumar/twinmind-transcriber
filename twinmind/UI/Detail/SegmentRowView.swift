import SwiftUI

// MARK: - SegmentRowView

struct SegmentRowView: View {
    let segment: AudioSegment
    /// When set, shows real clock time in 24-hour format (e.g. "01:25", "13:30")
    var sessionStartDate: Date?

    private var timeLabel: String {
        if let start = sessionStartDate {
            let realTime = start.addingTimeInterval(segment.startOffset)
            return DateFormatters.segmentTime.string(from: realTime)
        }
        return segment.timeLabel
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Timestamp pill
            Text(timeLabel)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                // Transcription text or status
                transcriptionContent

                // Footer: duration + source badge
                HStack(spacing: 8) {
                    Text("\(Int(segment.durationSeconds))s")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    if let source = segment.transcription?.source {
                        sourceBadge(source)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let time = timeLabel
        let status: String
        if let text = segment.transcription?.text, !text.isEmpty {
            status = text
        } else {
            switch segment.uploadState {
            case .pending, .uploading: status = "Transcribing"
            case .queued:              status = "Queued, offline"
            case .failed:              status = "Transcription failed"
            case .done:                status = "No transcription text"
            }
        }
        return "Segment at \(time). \(status). Duration \(Int(segment.durationSeconds)) seconds."
    }

    @ViewBuilder
    private var transcriptionContent: some View {
        if let text = segment.transcription?.text, !text.isEmpty {
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            switch segment.uploadState {
            case .pending, .uploading:
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Transcribing…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            case .queued:
                Label("Queued (offline)", systemImage: "wifi.slash")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            case .failed:
                Label("Transcription failed", systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            case .done:
                Text("No transcription text")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .italic()
            }
        }
    }

    private func sourceBadge(_ source: TranscriptionSource) -> some View {
        Text(source.displayName)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(.secondarySystemBackground), in: Capsule())
            .foregroundStyle(.secondary)
    }
}
