# TwinMind — Data Model Design

## SwiftData Schema

Three `@Model` classes form a cascade-delete hierarchy:

```
RecordingSession (1)
  └─► AudioSegment (many)          [cascade delete]
        └─► TranscriptionSegment (0..1)  [cascade delete]
```

### RecordingSession

| Property | Type | Notes |
|----------|------|-------|
| `id` | `UUID` | Primary key, set at creation |
| `title` | `String` | User-supplied or auto-generated from date |
| `startedAt` | `Date` | Recording start timestamp |
| `endedAt` | `Date?` | Nil while active |
| `durationSeconds` | `Double` | Set on finalization |
| `stateRaw` | `String` | Backing store for `SessionState` enum |
| `qualityRaw` | `String` | Backing store for `RecordingQuality` enum |
| `segments` | `[AudioSegment]` | Cascade-delete relationship |

Computed properties (`sessionState`, `quality`) bridge the raw string to enums to stay compatible with SwiftData's `Codable` requirements.

### AudioSegment

| Property | Type | Notes |
|----------|------|-------|
| `id` | `UUID` | Primary key |
| `sessionID` | `UUID` | Denormalized for predicate use without join |
| `index` | `Int` | 0-based segment number within session |
| `startOffset` | `Double` | Seconds from session start |
| `durationSeconds` | `Double` | Actual recorded duration |
| `audioFilePath` | `String` | Filename relative to `Documents/Audio/{sessionID}/` |
| `uploadStateRaw` | `String` | `.pending` → `.queued` → `.done` / `.failed` |
| `failureCount` | `Int` | Retry counter for exponential backoff |
| `checksum` | `String?` | SHA-256 of audio file (set after sealing) |
| `transcription` | `TranscriptionSegment?` | Cascade-delete, nil until transcription completes |
| `session` | `RecordingSession?` | Back-reference |

### TranscriptionSegment

| Property | Type | Notes |
|----------|------|-------|
| `id` | `UUID` | Primary key |
| `segmentID` | `UUID` | Denormalized foreign key |
| `text` | `String` | Transcribed text |
| `confidence` | `Float` | 0.0–1.0 confidence score |
| `language` | `String` | BCP-47 language code |
| `sourceRaw` | `String` | `.whisper`, `.deepgram`, `.appleSpeech`, `.localWhisper` |
| `createdAt` | `Date` | Transcription completion timestamp |
| `segment` | `AudioSegment?` | Back-reference |

## DataManagerActor Pattern

`DataManagerActor` is a `@ModelActor`, which means SwiftData assigns it a dedicated background `ModelContext` with its own serial executor. Rules:

1. **No model objects cross actor boundaries.** All public methods return `Sendable` DTOs (`SessionDTO`, `SegmentDTO`, `TranscriptionUpdate`).
2. **The main-thread `@Query` context and the actor context are independent.** SwiftData propagates changes to the main context via `NSPersistentStoreRemoteChange` notifications automatically.
3. **All writes go through this actor.** `SessionListView.deleteSessions` calls `dataManager.deleteSession(id:)` rather than the view's `modelContext` directly.

## Query Optimization

### FetchDescriptor usage

All fetches use `FetchDescriptor` with explicit `sortBy`, `fetchLimit`, and (where applicable) `fetchOffset` to avoid loading the entire store into memory:

```swift
var descriptor = FetchDescriptor<RecordingSession>(
    sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
)
descriptor.fetchLimit = 50
descriptor.fetchOffset = offset
```

### Denormalized sessionID

`AudioSegment.sessionID` is stored as a plain `UUID` column (not just a back-reference) so that predicates like `#Predicate { $0.sessionID == sid }` compile to an indexed column scan rather than a relationship join.

### Full-Text Search

`DataManagerActor.searchTranscriptions(query:)` uses `#Predicate<TranscriptionSegment> { $0.text.localizedStandardContains(query) }`. This is a SQLite `LIKE` scan — for very large datasets an FTS5 virtual table would be faster, but `#Predicate` is sufficient for the expected scale (< 10,000 segments).

`SessionListView` merges session-title results with transcription-content results so searching "climate change" returns sessions whose titles match AND sessions containing that phrase in any segment.

## Interrupted Session Recovery

On app launch, `DataManagerActor.recoverInterruptedSessions()` fetches all sessions with `stateRaw == "active"` and marks them `.interrupted`. This handles both clean termination and crash scenarios.

## Storage Cleanup

`DataManagerActor.purgeOldAudioFiles(olderThan:)` removes audio files from disk for sessions older than N days (default: 30). The `TranscriptionSegment` text and metadata are retained indefinitely.

## Performance

Tested with 1,000 sessions in `DataManagerActorTests.testFetchPerformance()`:
- Paginated fetch (limit 50): < 500ms on device
- Full dataset: acceptable for background use; the UI only loads 50 at a time via `@Query`

## Known Limitations

- **iCloud sync**: Not implemented. SwiftData's CloudKit sync was omitted intentionally for privacy.
- **FTS5**: Full-text search uses `localizedStandardContains` which is a `LIKE %query%` scan. An FTS5 index would be needed at > 100,000 transcription segments.
- **Migration**: No explicit `VersionedSchema` migration defined. Additive schema changes are safe; breaking changes would require a migration plan.
