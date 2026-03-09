import SwiftUI
import SwiftData
import UIKit

// MARK: - SessionListView
//
// Uses @Query for zero-copy, lazily-loaded data from SwiftData.
// Date-section grouping is computed from the sorted result without
// loading all sessions into memory.

struct SessionListView: View {
    @Environment(SessionManager.self) private var sessionManager

    @Query(sort: \RecordingSession.startedAt, order: .reverse)
    private var allSessions: [RecordingSession]

    @State private var searchText: String = ""
    @State private var searchResults: [RecordingSession] = []
    @State private var isSearching: Bool = false
    @State private var selectedSession: RecordingSession?

    private var displaySessions: [RecordingSession] {
        isSearching ? searchResults : allSessions
    }

    private var groupedSessions: [(key: String, value: [RecordingSession])] {
        let grouped = Dictionary(grouping: displaySessions) { session in
            DateFormatters.sectionHeader.string(from: session.startedAt)
        }
        return grouped.sorted { a, b in
            let dateA = displaySessions.first { DateFormatters.sectionHeader.string(from: $0.startedAt) == a.key }?.startedAt ?? Date()
            let dateB = displaySessions.first { DateFormatters.sectionHeader.string(from: $0.startedAt) == b.key }?.startedAt ?? Date()
            return dateA > dateB
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if allSessions.isEmpty && !isSearching {
                    emptyState
                } else {
                    sessionList
                }
            }
            .navigationTitle("Sessions")
            .searchable(text: $searchText, prompt: "Search sessions")
            .onChange(of: searchText) { _, query in
                performSearch(query: query)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !sessionManager.isOnline {
                        Label("Offline", systemImage: "wifi.slash")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationDestination(item: $selectedSession) { session in
                SessionDetailView(session: session)
            }
        }
    }

    // MARK: - Session list

    private var sessionList: some View {
        List {
            ForEach(groupedSessions, id: \.key) { group in
                Section(group.key) {
                    ForEach(group.value) { session in
                        Button {
                            selectedSession = session
                        } label: {
                            SessionRowView(session: session)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { indexSet in
                        deleteSessions(from: group.value, at: indexSet)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await sessionManager.retryQueuedTranscriptions()
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ContentUnavailableView(
            "No Recordings Yet",
            systemImage: "mic.slash",
            description: Text("Start a recording session from the Record tab.")
        )
    }

    // MARK: - Search

    private func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        isSearching = !trimmed.isEmpty
        guard isSearching else {
            searchResults = []
            return
        }
        // Phase 1: instant title match from in-memory @Query results
        let titleMatches = allSessions.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
        }
        let titleMatchIDs = Set(titleMatches.map(\.id))
        searchResults = titleMatches

        // Phase 2: full-text search across TranscriptionSegment.text via DataManagerActor
        let dataManager = sessionManager.dataManager
        Task {
            guard let transcriptionSessionIDs = try? await dataManager.sessionIDsMatchingTranscription(query: trimmed) else { return }
            let additionalSessions = allSessions.filter {
                transcriptionSessionIDs.contains($0.id) && !titleMatchIDs.contains($0.id)
            }
            guard !additionalSessions.isEmpty else { return }
            await MainActor.run {
                // Only update if search text hasn't changed while async work was in flight
                if searchText.trimmingCharacters(in: .whitespaces) == trimmed {
                    searchResults = (titleMatches + additionalSessions)
                        .sorted { $0.startedAt > $1.startedAt }
                }
            }
        }
    }

    // MARK: - Delete

    private func deleteSessions(from sessions: [RecordingSession], at offsets: IndexSet) {
        let dataManager = sessionManager.dataManager
        for index in offsets {
            let sessionID = sessions[index].id
            Task {
                try? await dataManager.deleteSession(id: sessionID)
            }
        }
    }
}

#Preview {
    SessionListView()
        .environment(AppDependencies.shared.sessionManager)
        .modelContainer(AppDependencies.shared.modelContainer)
}
