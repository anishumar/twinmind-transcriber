import WidgetKit
import SwiftUI
import SwiftData
import AppIntents

// MARK: - Widget Timeline Entry

struct RecordingWidgetEntry: TimelineEntry {
    let date: Date
    let isRecording: Bool
    let elapsedSeconds: Double
    let sessionStartDate: Date?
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
            sessionStartDate: nil,
            sessionTitle: nil,
            transcriptionProgress: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (RecordingWidgetEntry) -> Void) {
        let entry = RecordingWidgetEntry(
            date: Date(),
            isRecording: false,
            elapsedSeconds: 0,
            sessionStartDate: nil,
            sessionTitle: nil,
            transcriptionProgress: nil
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecordingWidgetEntry>) -> Void) {
        let state = WidgetSharedStore.read()
        let progress = state.totalSegmentCount > 0
            ? "\(state.transcribedCount)/\(state.totalSegmentCount)"
            : nil

        if state.isRecording, let startDate = state.sessionStartDate {
            // Text(date, style: .timer) stops at ~1:59. Reload before that so timer continues.
            let now = Date()
            let entry = RecordingWidgetEntry(
                date: now,
                isRecording: true,
                elapsedSeconds: state.elapsedSeconds,
                sessionStartDate: startDate,
                sessionTitle: state.sessionTitle,
                transcriptionProgress: progress
            )
            let nextReload = Calendar.current.date(byAdding: .second, value: 50, to: now) ?? now
            completion(Timeline(entries: [entry], policy: .after(nextReload)))
        } else {
            let entry = RecordingWidgetEntry(
                date: Date(),
                isRecording: false,
                elapsedSeconds: 0,
                sessionStartDate: nil,
                sessionTitle: nil,
                transcriptionProgress: nil
            )
            let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }
}

// MARK: - Widget Views

struct RecordingWidgetView: View {
    let entry: RecordingWidgetEntry

    var body: some View {
        if entry.isRecording {
            activeView
        } else {
            idleView
        }
    }

    @ViewBuilder
    private var elapsedTimeView: some View {
        if let startDate = entry.sessionStartDate {
            // System updates this every second automatically
            Text(startDate, style: .timer)
                .font(.system(.title2, design: .monospaced).weight(.bold))
                .monospacedDigit()
        } else {
            Text(DateFormatters.elapsedString(from: entry.elapsedSeconds))
                .font(.system(.title2, design: .monospaced).weight(.bold))
                .monospacedDigit()
        }
    }

    private var activeView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
                Text("Recording")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            }
            elapsedTimeView
            if let progress = entry.transcriptionProgress {
                Text(progress)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                Button(intent: StopRecordingIntent()) {
                    Label("Stop", systemImage: "stop.circle.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.plain)
                Link(destination: URL(string: "twinmind://")!) {
                    Label("Open TwinMind", systemImage: "arrow.up.forward.app")
                        .font(.caption.weight(.medium))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding()
        .containerBackground(.background, for: .widget)
    }

    private var idleView: some View {
        VStack(spacing: 12) {
            Button(intent: StartRecordingIntent()) {
                VStack(spacing: 6) {
                    Image(systemName: "mic.circle.fill")
                        .font(.title)
                        .foregroundStyle(.blue)
                    Text("Start Recording")
                        .font(.caption2.weight(.medium))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            Link(destination: URL(string: "twinmind://")!) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.caption2)
                    Text("Open TwinMind")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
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
