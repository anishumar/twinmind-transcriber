import SwiftUI
import SwiftData
import UIKit

// MARK: - Export payload for share sheet (avoids empty sheet on first tap)
private struct ExportPayload: Identifiable {
    let id = UUID()
    let text: String
}

// MARK: - SessionDetailView
//
// Shows all segments for a session with their transcription status.
// Paginates in pages of 30 segments with a "Load More" button for large sessions.

private let pageSize = 30

struct SessionDetailView: View {
    let session: RecordingSession

    @Query private var allSegments: [AudioSegment]
    @State private var exportPayload: ExportPayload?
    @State private var exportContent: String = ""
    @State private var showCopiedFeedback = false
    @State private var searchText: String = ""
    @State private var displayedCount: Int = pageSize

    init(session: RecordingSession) {
        self.session = session
        let sid = session.id
        _allSegments = Query(
            filter: #Predicate<AudioSegment> { $0.sessionID == sid },
            sort: [SortDescriptor(\.index, order: .reverse)]
        )
    }

    private var segments: [AudioSegment] {
        allSegments.filter { $0.sessionID == session.id }
    }

    private var filteredSegments: [AudioSegment] {
        let sorted = segments.sorted { $0.index > $1.index }
        guard !searchText.isEmpty else { return sorted }
        return sorted.filter {
            $0.transcription?.text.localizedCaseInsensitiveContains(searchText) == true
        }
    }

    private var pagedSegments: [AudioSegment] {
        Array(filteredSegments.prefix(displayedCount))
    }

    private var hasMore: Bool {
        filteredSegments.count > displayedCount
    }

    var body: some View {
        List {
            // Session metadata header
            Section {
                sessionMetadataHeader
            }

            // Segments
            Section {
                if filteredSegments.isEmpty && !searchText.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ForEach(pagedSegments) { segment in
                        SegmentRowView(
                            segment: segment,
                            sessionStartDate: session.startedAt
                        )
                    }
                    if hasMore {
                        Button {
                            displayedCount += pageSize
                        } label: {
                            HStack {
                                Spacer()
                                Text("Load More (\(filteredSegments.count - displayedCount) remaining)")
                                    .font(.subheadline)
                                    .foregroundStyle(.blue)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Load \(min(pageSize, filteredSegments.count - displayedCount)) more segments")
                    }
                }
            } header: {
                Text("Segments (\(segments.count))")
            }
        }
        .onChange(of: searchText) { _, _ in
            displayedCount = pageSize
        }
        .listStyle(.insetGrouped)
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search transcript")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        exportAsText()
                    } label: {
                        Label("Share as Text", systemImage: "doc.text")
                    }
                    Button {
                        copyToClipboard()
                    } label: {
                        Label("Copy to Clipboard", systemImage: "doc.on.clipboard")
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Export session")
            }
        }
        .sheet(item: $exportPayload) { payload in
            ShareSheet(items: [payload.text])
        }
        .overlay(alignment: .top) {
            if showCopiedFeedback {
                Text("Copied to clipboard")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showCopiedFeedback)
    }

    // MARK: - Session header

    private var sessionMetadataHeader: some View {
        let transcribed = segments.filter { $0.transcription != nil }.count
        let total = segments.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(session.durationFormatted, systemImage: "clock")
                Spacer()
                Label(
                    "\(transcribed)/\(total) transcribed",
                    systemImage: "text.bubble"
                )
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            Text(DateFormatters.sessionTitle.string(from: session.startedAt))
                .font(.caption)
                .foregroundStyle(.tertiary)

            if total > 0 {
                ProgressView(
                    value: Double(transcribed),
                    total: Double(total)
                )
                .tint(.blue)
                .accessibilityLabel("Transcription progress: \(transcribed) of \(total) segments")
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Export

    private func prepareExportContent() {
        var lines: [String] = ["# \(session.title)", ""]
        lines.append("Date: \(DateFormatters.sessionTitle.string(from: session.startedAt))")
        lines.append("Duration: \(session.durationFormatted)")
        lines.append("")
        lines.append("## Transcript")
        lines.append("")

        for segment in segments.sorted(by: { $0.index < $1.index }) {
            if let text = segment.transcription?.text {
                let realTime = session.startedAt.addingTimeInterval(segment.startOffset)
                let timeStr = DateFormatters.segmentTime.string(from: realTime)
                lines.append("[\(timeStr)] \(text)")
            }
        }

        exportContent = lines.joined(separator: "\n")
    }

    private func exportAsText() {
        prepareExportContent()
        exportPayload = ExportPayload(text: exportContent)
    }

    private func copyToClipboard() {
        prepareExportContent()
        UIPasteboard.general.string = exportContent
        showCopiedFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run {
                showCopiedFeedback = false
            }
        }
    }
}

// MARK: - ShareSheet wrapper

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
