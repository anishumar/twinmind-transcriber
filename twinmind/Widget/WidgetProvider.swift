import WidgetKit
import SwiftUI
import SwiftData
import AppIntents

// Provides the current widget family inside RecordingWidgetView
extension EnvironmentValues {
    var widgetFamily: WidgetFamily {
        self[WidgetFamilyKey.self]
    }
}
private struct WidgetFamilyKey: EnvironmentKey {
    static let defaultValue: WidgetFamily = .systemSmall
}

// MARK: - Widget Timeline Entry

struct RecordingWidgetEntry: TimelineEntry {
    let date: Date
    let isRecording: Bool
    let elapsedSeconds: Double
    let sessionTitle: String?
    let transcriptionProgress: String?
}

// MARK: - Timeline Provider

struct RecordingWidgetProvider: TimelineProvider {
    typealias Entry = RecordingWidgetEntry

    func placeholder(in context: Context) -> RecordingWidgetEntry {
        RecordingWidgetEntry(
            date: Date(),
            isRecording: false,
            elapsedSeconds: 0,
            sessionTitle: nil,
            transcriptionProgress: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (RecordingWidgetEntry) -> Void) {
        let entry = RecordingWidgetEntry(
            date: Date(),
            isRecording: false,
            elapsedSeconds: 0,
            sessionTitle: nil,
            transcriptionProgress: nil
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecordingWidgetEntry>) -> Void) {
        // Widgets refresh every 15 minutes when idle; WidgetCenter.reloadAll triggers instant refresh.
        let entry = RecordingWidgetEntry(
            date: Date(),
            isRecording: false,
            elapsedSeconds: 0,
            sessionTitle: nil,
            transcriptionProgress: nil
        )
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - Widget Views

struct RecordingWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: RecordingWidgetEntry

    var body: some View {
        if entry.isRecording {
            activeView
        } else {
            idleView
        }
    }

    // MARK: - Active recording view

    @ViewBuilder
    private var activeView: some View {
        if family == .systemMedium {
            // Medium: timer left, transcription progress right
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    recordingLabel
                    Text(DateFormatters.elapsedString(from: entry.elapsedSeconds))
                        .font(.system(.title, design: .monospaced).weight(.bold))
                        .monospacedDigit()
                    if let title = entry.sessionTitle {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Transcription")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let progress = entry.transcriptionProgress {
                        Text(progress)
                            .font(.title3.weight(.semibold))
                    } else {
                        Text("—")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    Text("segments done")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding()
            .containerBackground(.background, for: .widget)
        } else {
            // Small
            VStack(alignment: .leading, spacing: 6) {
                recordingLabel
                Text(DateFormatters.elapsedString(from: entry.elapsedSeconds))
                    .font(.system(.title2, design: .monospaced).weight(.bold))
                    .monospacedDigit()
                if let progress = entry.transcriptionProgress {
                    Text(progress)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
            .containerBackground(.background, for: .widget)
        }
    }

    private var recordingLabel: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)
            Text("Recording")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
        }
    }

    // MARK: - Idle view

    private var idleView: some View {
        Button(intent: StartRecordingIntent()) {
            VStack(spacing: 8) {
                Image(systemName: "mic.circle.fill")
                    .font(family == .systemMedium ? .system(size: 44) : .largeTitle)
                    .foregroundStyle(.blue)
                Text("Start Recording")
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .containerBackground(.background, for: .widget)
    }
}

// MARK: - Widget Definition
//
// NOTE: Move this struct to a separate Widget Extension target in Xcode:
//   File → New → Target → Widget Extension → "TwinMindWidget"
// Add WidgetProvider.swift, RecordingAttributes.swift, Enums.swift, and
// DateFormatters.swift to that target and set the entry point to TwinMindWidgetBundle.

struct TwinMindWidget: Widget {
    let kind: String = "TwinMindRecordingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RecordingWidgetProvider()) { entry in
            RecordingWidgetView(entry: entry)
        }
        .configurationDisplayName("TwinMind")
        .description("Quickly start or monitor a recording session.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
