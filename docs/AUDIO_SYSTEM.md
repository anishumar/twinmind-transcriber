# TwinMind — Audio System Design

## Overview

Audio recording is owned entirely by `AudioRecorderActor`. The actor manages the full `AVAudioEngine` lifecycle — session configuration, tap setup, segment rotation, file writing, and all recovery paths.

## AVAudioSession Configuration

```swift
try session.setCategory(.playAndRecord,
    mode: .default,
    options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
try session.setActive(true)
```

- `.playAndRecord` enables simultaneous in-ear monitoring and keeps the session alive during route changes.
- `.allowBluetooth` / `.allowBluetoothA2DP` permits recording from AirPods and other Bluetooth devices.
- Sample rate and bit depth are configured via `RecordingQuality`:

| Quality | Sample Rate | Bit Depth | Format |
|---------|-------------|-----------|--------|
| `.draft` | 16,000 Hz | 16-bit | PCM (converted to AAC/m4a) |
| `.standard` | 44,100 Hz | 16-bit | PCM (converted to AAC/m4a) |
| `.high` | 48,000 Hz | 24-bit | PCM (converted to AAC/m4a) |

The hardware input format is used as-is (no `setPreferredSampleRate`) to avoid OSStatus -50 errors on device.

## Audio Tap and File Writing

`AVAudioEngine.inputNode.installTap(onBus:bufferSize:format:block:)` receives raw PCM buffers on a real-time audio I/O thread. Writing directly to `AVAudioFile` from this thread is safe; the OS-level file I/O is lock-free for sequential writes.

### Thread Safety

The tap callback and the actor (which rotates files on segment boundaries) share a single pointer (`currentWriteFile`). This is protected by `NSLock` (`fileLock`):

```
Audio tap thread                Actor thread
─────────────────               ────────────────────────────
fileLock.lock()                 fileLock.lock()
  write buffer to file            swap currentWriteFile = nil
  check for nil (stop signal)     capture old file URL
fileLock.unlock()               fileLock.unlock()
                                  finalize old file
                                  create new AVAudioFile
                                fileLock.lock()
                                  currentWriteFile = newFile
                                fileLock.unlock()
```

Choosing `NSLock` over a `Task`-based hop avoids ~10 `Task` allocations per second (one per 100ms buffer).

## 30-Second Segment Rotation

A `Task` timer fires every `segmentDuration` seconds (default: 30). On each tick:
1. The actor acquires `fileLock` and swaps `currentWriteFile` to `nil` (signals the tap to stop writing).
2. The old file is finalized (file protection upgraded to `.complete`).
3. A `SegmentReadyPayload` is yielded on `segmentStream`.
4. A new `AVAudioFile` is created and assigned under `fileLock`.
5. The tap resumes writing to the new file.

## Interruption Handling

Subscribes to `AVAudioSession.interruptionNotification` via `AsyncStream`:

| Interruption Type | Action |
|---|---|
| `.began` (phone call, Siri) | Pause engine; emit `.interrupted(reason:)` state |
| `.ended` with `.shouldResume` | Re-activate session; restart engine; emit `.recording` |
| `.ended` without `.shouldResume` | Stay paused; emit `.paused` |

The `AudioState` enum carries the interruption reason as an associated value so the UI can show "Interrupted: Phone Call" rather than a generic state.

## Route Change Handling

Subscribes to `AVAudioSession.routeChangeNotification`:

| Route Change Reason | Action |
|---|---|
| `.newDeviceAvailable` (AirPods connected) | Restart tap with new hardware format |
| `.oldDeviceUnavailable` (headphones disconnected) | Brief pause → restart on built-in mic |
| `.categoryChange` | Re-configure session |

Route changes are handled with a short `Task.sleep` (200ms) to let the system settle before restarting `AVAudioEngine`.

## Media Services Reset

`AVAudioSession.mediaServicesWereResetNotification` triggers a full engine rebuild:
1. Tear down existing tap and engine.
2. Re-configure `AVAudioSession`.
3. Rebuild `AVAudioEngine` and reinstall the tap.
4. Resume recording from where it left off.

## Background Recording

The app declares the `audio` background mode in its entitlements. `AVAudioEngine` continues running when the app is backgrounded. The OS will terminate the app if memory pressure is extreme, but in normal operation background recording runs indefinitely.

## File Protection

Audio segment files use a two-phase protection model:

| Phase | Protection Level | Rationale |
|-------|-----------------|-----------|
| During write | `completeUnlessOpen` | File must be writable while app is backgrounded |
| After segment sealed | `complete` | Maximize at-rest encryption once writing is done |

## Edge Cases

| Scenario | Handling |
|----------|----------|
| Permission denied | `RecordingError.permissionDenied` → alert in `RecordingView` |
| Insufficient storage | `StorageError.diskFull` → alert; `DataManagerActor.purgeOldAudioFiles()` |
| Recording failure mid-session | Engine error → `RecordingError.engineFailure`; session marked `.interrupted` |
| App terminated during recording | On next launch, `DataManagerActor.recoverInterruptedSessions()` marks orphaned sessions as `.interrupted` |
| Silent / very short segment | `AppleSpeechFallback` returns empty string; stored as empty transcription (not an error) |
