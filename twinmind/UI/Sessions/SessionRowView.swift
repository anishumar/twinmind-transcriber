import SwiftUI

// MARK: - SessionRowView

struct SessionRowView: View {
    let session: RecordingSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                stateBadge
            }

            HStack(spacing: 12) {
                Label(session.durationFormatted, systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if session.totalSegmentCount > 0 {
                    Label(
                        "\(session.transcribedCount)/\(session.totalSegmentCount)",
                        systemImage: "text.bubble"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityDescription)
    }

    private var stateBadge: some View {
        Group {
            switch session.sessionState {
            case .active:
                Label("Live", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            case .interrupted:
                Label("Interrupted", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            case .paused:
                Label("Paused", systemImage: "pause.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            case .completed:
                EmptyView()
            }
        }
    }

    private var accessibilityDescription: String {
        "\(session.title), \(session.durationFormatted), \(session.transcribedCount) of \(session.totalSegmentCount) segments transcribed"
    }
}
