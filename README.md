# TwinMind — iOS Audio Recording & Transcription

A production-quality iOS app that records audio, transcribes in real-time every 30 seconds, and persists everything with SwiftData. Designed for real-world reliability: background recording, audio interruption recovery, offline transcription queue, Live Activity, Siri/Shortcuts, and a Widget.

<p align="center">
  <img src="twinmind/AppImages/image_1.png" width="240" />
  <img src="twinmind/AppImages/image_2.png" width="240" />
  <img src="twinmind/AppImages/image_3.png" width="240" />
</p>

---

## Requirements

- Xcode 26 (or later)
- iOS 26 device (physical device required for microphone + Live Activity)
- Deepgram API key

---

## Setup

1. **Clone / open the project**
   ```bash
   open twinmind.xcodeproj
   ```

2. **Set your signing team** in Xcode → Signing & Capabilities for the `twinmind` target.

3. **Add your Deepgram API key** — run the app and tap the settings icon (⌃) on the Record tab. Paste your API key. It is stored securely in the Keychain.

4. **Build & run** on a physical device (simulator lacks microphone input for AVAudioEngine).

---

## Project Structure

```
twinmind/
├── App/                    # AppDependencies DI container, app entry point
├── Actors/                 # AudioRecorderActor, TranscriptionActor,
│   │                         NetworkManagerActor, DataManagerActor
├── Managers/               # SessionManager, LiveActivityManager, KeychainService
├── Models/                 # SwiftData @Model classes + Sendable DTOs
│   └── DTOs/
├── Services/               # DeepgramAPIService, AppleSpeechFallback
├── Intents/                # StartRecordingIntent, StopRecordingIntent, AppShortcutsProvider
├── LiveActivity/           # RecordingAttributes, RecordingLiveActivityView
├── Widget/                 # WidgetProvider, TwinMindWidget
├── UI/
│   ├── Recording/          # RecordingView, WaveformView
│   ├── Sessions/           # SessionListView, SessionRowView
│   └── Detail/             # SessionDetailView, SegmentRowView
├── Utilities/              # ErrorTypes, DateFormatters, AsyncStream+Extensions
└── Tests/
    ├── Unit/
    └── Integration/
```

---

## Architecture

### Actor-based Concurrency

| Actor | Responsibility |
|---|---|
| `AudioRecorderActor` | Owns AVAudioEngine, PCM tap, file writing, interruption/route-change recovery |
| `TranscriptionActor` | Retry pipeline, offline queue, Apple Speech fallback |
| `NetworkManagerActor` | Deepgram API upload, NWPathMonitor connectivity |
| `DataManagerActor` | All SwiftData I/O via `@ModelActor` background executor |
| `SessionManager` (`@MainActor`) | Coordinates all actors, drives UI state |

### Data Flow

```
AVAudioEngine tap
    → AudioRecorderActor (buffers PCM → writes encrypted .m4a)
    → segmentStream (SegmentReadyPayload)
    → TranscriptionActor (retry + fallback)
    → NetworkManagerActor (Deepgram API)
    → DataManagerActor (persist TranscriptionSegment)
    → updateStream (TranscriptionUpdate)
    → SessionManager (UI state)
    → SwiftUI views (@Observable re-render)
```

---

## Key Design Decisions

### Tap callback thread safety
`AVAudioEngine` tap runs on a real-time audio thread. Rather than hopping to the actor on every buffer (which would introduce ~10 `Task` allocations/second), the tap writes directly to `AVAudioFile` using an `NSLock`-protected pointer. The actor manages file rotation by atomically swapping the pointer under the same lock.

### SwiftData isolation
`DataManagerActor` uses `@ModelActor` which provides a background `ModelContext` with its own serial executor. No `ModelContext` is ever shared across threads. All methods return `Sendable` DTOs.

### Transcription retry
- Attempts 1–5: exponential backoff with jitter (`delay = 2^attempt + random(0..1)` seconds, capped at 30s).
- After 5 consecutive failures: `SFSpeechRecognizer` on-device fallback.
- While offline: segments are persisted with `uploadState = .queued` and re-enqueued when `NWPathMonitor` reports connectivity restored.

### Live Activity updates
`LiveActivityManager` debounces routine updates to 1-second intervals to stay within ActivityKit's rate budget. Interruption state changes bypass the debounce.

---

## Adding the Live Activity Extension

The `RecordingAttributes.swift` and `RecordingLiveActivityView.swift` files are included in the main target. To make the Live Activity visible on the Dynamic Island and Lock Screen:

1. In Xcode: **File → New → Target → Widget Extension**
2. Name it `TwinMindLiveActivity`
3. Add `RecordingAttributes.swift` and `RecordingLiveActivityView.swift` to the extension target
4. Implement a `Widget` body that uses `ActivityConfiguration<RecordingAttributes>`

## Adding the Widget Extension

1. **File → New → Target → Widget Extension**
2. Name it `TwinMindWidget`
3. Add `Widget/WidgetProvider.swift`, `Models/Enums.swift`, and `Models/DTOs/SegmentDTO.swift` to the extension target

---

## Known Limitations

- **Simulator**: AVAudioEngine has no microphone on the iOS Simulator. Test recording on a physical device.
- **Live Activity / Widget**: Require separate Xcode extension targets (see above). The source files are ready; the target configuration is left to the developer.
- **Local model**: The `localWhisper` transcription source enum value is reserved. Plugging in a bundled CoreML model is straightforward by extending `AppleSpeechFallback`.
- **iCloud sync**: Sessions are stored in the app's local SwiftData container and are not synced via iCloud (intentional for privacy).

---

## Testing

```bash
# Run unit + integration tests
xcodebuild test -scheme twinmind -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

Performance tests (`testFetchPerformance`) should be run on a physical device for meaningful timing.

---

## Security

- **API key**: Stored in Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
- **Audio files**: Written with `NSFileProtection.completeUnlessOpen` during recording, upgraded to `NSFileProtection.complete` after segment is sealed
- **Network**: All Deepgram API requests use HTTPS
- **Privacy**: Microphone permission requested only on first record tap; no data sent to third parties beyond the configured Deepgram endpoint
