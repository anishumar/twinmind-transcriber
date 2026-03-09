# TwinMind — Architecture Document

## Overview

TwinMind uses a layered, actor-based architecture where all mutable state is owned by a dedicated Swift actor or `@MainActor` class. No shared mutable state crosses actor boundaries; all inter-actor communication uses `Sendable` value types (DTOs).

```
┌─────────────────────────────────────┐
│         SwiftUI Views               │  @MainActor, read-only
│  RecordingView / SessionListView    │
└────────────────┬────────────────────┘
                 │  @Observable bindings
┌────────────────▼────────────────────┐
│         SessionManager              │  @MainActor — single source of truth
│   Coordinates actors, drives UI     │
└──┬──────┬──────┬──────┬─────────────┘
   │      │      │      │   AsyncStream pipelines
   ▼      ▼      ▼      ▼
AudioRecorder  Transcription  DataManager  NetworkManager
   Actor          Actor          Actor        Actor
```

## Layers

### 1. View Layer (SwiftUI)

All views are `@MainActor`-isolated and read state exclusively from `SessionManager` via the `@Observable` macro. Views never hold actor references directly; they call methods on `SessionManager` which orchestrates the actors.

### 2. SessionManager (`@MainActor @Observable`)

The single coordinator. Responsibilities:
- Start/stop/pause recording via `AudioRecorderActor`
- Observe `AsyncStream` outputs from all actors
- Drive `LiveActivityManager` and `WidgetCenter` updates
- Expose error state for SwiftUI alert binding
- Write shared state to `WidgetSharedStore` (App Group)

### 3. Actors

| Actor | Role | Isolation |
|-------|------|-----------|
| `AudioRecorderActor` | Owns `AVAudioEngine`, PCM tap, file writing, segment rotation, interruption/route-change recovery | Swift actor |
| `TranscriptionActor` | Retry pipeline (Deepgram → Apple Speech), offline queue, concurrent uploads | Swift actor |
| `DataManagerActor` | All SwiftData I/O via `@ModelActor` background executor | `@ModelActor` |
| `NetworkManagerActor` | Deepgram API uploads, `NWPathMonitor` connectivity stream | Swift actor |

### 4. Services (stateless)

`DeepgramAPIService` and `AppleSpeechFallback` are stateless `Sendable` structs/actors called by `TranscriptionActor`. They have no retained state.

### 5. Extensions

- **TwinMindWidget** — WidgetKit extension sharing state via App Group `UserDefaults` (`WidgetSharedStore`)
- **TwinMindLiveActivity** — ActivityKit extension using `RecordingAttributes`/`RecordingLiveActivityWidget`

## Data Flow

```
AVAudioEngine (audio tap thread)
  └─► AudioRecorderActor (NSLock-guarded file write)
        └─► segmentStream: AsyncStream<SegmentReadyPayload>
              └─► TranscriptionActor.enqueue()
                    ├─► NetworkManagerActor.uploadSegment() [Deepgram]
                    │     └─► exponential backoff, offline queue
                    └─► AppleSpeechFallback (after 5 consecutive API failures)
                          └─► updateStream: AsyncStream<TranscriptionUpdate>
                                └─► SessionManager (MainActor)
                                      ├─► DataManagerActor.saveTranscription()
                                      ├─► LiveActivityManager.update()
                                      └─► WidgetCenter.reloadAllTimelines()
```

## Concurrency Model

- **Actor isolation**: Each actor owns its mutable state; no `@unchecked Sendable` hacks.
- **Tap thread safety**: `AVAudioEngine` tap runs on a real-time audio thread. To avoid `Task` allocation per buffer, audio writes happen directly under an `NSLock` (`fileLock`). File rotation is the only actor-isolated operation.
- **DTO boundary**: `DataManagerActor` (`@ModelActor`) never exposes `@Model` objects across actor boundaries. All methods return `Sendable` DTOs.
- **IntentBridge**: Static closure registry decouples `AppIntent.perform()` from `SessionManager`. This avoids a compile-time dependency from intent files (compiled in two targets) onto `SessionManager`.

## Key Design Decisions

### Why AsyncStream instead of Combine?
Swift Concurrency's structured `async/await` integrates natively with actors. `AsyncStream` has clear ownership (one producer, one consumer), is cancellable, and avoids the Combine scheduler complexity.

### Why @ModelActor?
`@ModelActor` gives `DataManagerActor` its own background `ModelContext` with a serial executor. This eliminates all SQLite thread-safety concerns — the main-thread `ModelContext` (used by `@Query` views) and the actor's context never share state.

### Why WidgetSharedStore (App Group UserDefaults)?
The widget extension runs in a separate process. App Group `UserDefaults` is the only synchronous, sandboxed IPC mechanism available in widget extensions. The store only contains lightweight scalar values; audio data stays in the app's documents directory.
