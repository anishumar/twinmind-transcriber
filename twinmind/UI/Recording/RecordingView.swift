import SwiftUI
import SwiftData
import AVFoundation
import UIKit

// MARK: - RecordingView
//
// The primary recording screen. Drives start/stop/pause via SessionManager
// and reacts to audioState changes for UI feedback.

struct RecordingView: View {
    @Environment(SessionManager.self) private var sessionManager
    @State private var showSettings = false
    @State private var sessionName: String = ""
    @State private var selectedQuality: RecordingQuality = .standard
    @State private var showPermissionAlert = false
    @State private var showStorageAlert = false
    @State private var showGenericErrorAlert = false
    @State private var genericErrorMessage = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()
                stateIndicator
                waveformSection
                elapsedAndProgress
                Spacer()
                recordButton
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 24)
            .navigationTitle("TwinMind")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("Recording Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                RecordingSettingsSheet(
                    sessionName: $sessionName,
                    quality: $selectedQuality
                )
            }
            .alert("Microphone Access Required", isPresented: $showPermissionAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("TwinMind needs microphone access to record audio. Enable it in Settings.")
            }
            .alert("Insufficient Storage", isPresented: $showStorageAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("You don't have enough storage space to record. Free up space and try again.")
            }
            .alert("Recording Error", isPresented: $showGenericErrorAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(genericErrorMessage)
            }
            .onChange(of: sessionManager.appError) { _, box in
                guard let box else { return }
                if let re = box.error as? RecordingError {
                    switch re {
                    case .permissionDenied:    showPermissionAlert = true
                    case .insufficientStorage: showStorageAlert = true
                    default:
                        genericErrorMessage = re.localizedDescription
                        showGenericErrorAlert = true
                    }
                } else {
                    genericErrorMessage = box.error.localizedDescription
                    showGenericErrorAlert = true
                }
            }
        }
    }

    // MARK: - State indicator

    private var stateIndicator: some View {
        HStack(spacing: 8) {
            stateCircle
            Text(stateLabel)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(stateColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recording state: \(stateLabel)")
    }

    private var stateCircle: some View {
        Circle()
            .fill(stateColor)
            .frame(width: 10, height: 10)
            .overlay {
                if isRecording {
                    Circle()
                        .stroke(stateColor.opacity(0.35), lineWidth: 6)
                        .frame(width: 22, height: 22)
                        .symbolEffect(.pulse)
                }
            }
    }

    private var stateLabel: String {
        switch sessionManager.audioState {
        case .idle:             return "Ready"
        case .recording:        return "Recording"
        case .paused:           return "Paused"
        case .interrupted(let r): return "Interrupted: \(r.rawValue)"
        case .stopped:          return "Stopped"
        }
    }

    private var stateColor: Color {
        switch sessionManager.audioState {
        case .recording:    return .red
        case .paused:       return .orange
        case .interrupted:  return .yellow
        default:            return .secondary
        }
    }

    private var isRecording: Bool {
        if case .recording = sessionManager.audioState { return true }
        return false
    }

    private var isPaused: Bool {
        if case .paused = sessionManager.audioState { return true }
        return false
    }

    // MARK: - Waveform

    private var waveformSection: some View {
        WaveformView(
            level: sessionManager.audioLevel,
            isRecording: isRecording
        )
        .frame(height: 64)
        .accessibilityHidden(true)
    }

    // MARK: - Elapsed time + transcription progress

    private var elapsedAndProgress: some View {
        VStack(spacing: 8) {
            Text(DateFormatters.elapsedString(from: sessionManager.elapsedSeconds))
                .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(isRecording ? .primary : .secondary)
                .accessibilityLabel("Elapsed time: \(DateFormatters.elapsedString(from: sessionManager.elapsedSeconds))")

            if sessionManager.totalSegmentCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "text.bubble")
                        .font(.caption)
                    Text("\(sessionManager.transcribedCount)/\(sessionManager.totalSegmentCount) transcribed")
                        .font(.subheadline)
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Transcription progress: \(sessionManager.transcribedCount) of \(sessionManager.totalSegmentCount) segments")
            }

            if !sessionManager.inputDeviceName.isEmpty && isRecording {
                HStack(spacing: 4) {
                    Image(systemName: "mic.fill")
                        .font(.caption2)
                    Text(sessionManager.inputDeviceName)
                        .font(.caption)
                }
                .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Record button

    private var recordButton: some View {
        ZStack {
            // Outer ring
            Circle()
                .stroke(buttonRingColor, lineWidth: 3)
                .frame(width: 88, height: 88)

            // Main tap target
            Button(action: handleMainButton) {
                ZStack {
                    Circle()
                        .fill(buttonFillColor)
                        .frame(width: 72, height: 72)
                    Image(systemName: buttonIcon)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .accessibilityLabel(buttonAccessibilityLabel)
        }
        .overlay(alignment: .trailing) {
            if isRecording || isPaused {
                pauseResumeButton
                    .offset(x: 56)
            }
        }
    }

    private var buttonFillColor: Color {
        isRecording ? .red : (isPaused ? .orange : .blue)
    }

    private var buttonRingColor: Color {
        isRecording ? .red.opacity(0.3) : (isPaused ? .orange.opacity(0.3) : .blue.opacity(0.3))
    }

    private var buttonIcon: String {
        isRecording ? "stop.fill" : (isPaused ? "mic.fill" : "mic.fill")
    }

    private var buttonAccessibilityLabel: String {
        isRecording ? "Stop recording" : (isPaused ? "Resume recording" : "Start recording")
    }

    private var pauseResumeButton: some View {
        Button {
            Task {
                if isRecording {
                    await sessionManager.pauseRecording()
                } else if isPaused {
                    try? await sessionManager.resumeRecording()
                }
            }
        } label: {
            Image(systemName: isRecording ? "pause.fill" : "play.fill")
                .font(.callout)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color(.secondarySystemBackground), in: Circle())
        }
        .accessibilityLabel(isRecording ? "Pause recording" : "Resume recording")
    }

    private func handleMainButton() {
        Task {
            if isRecording || isPaused {
                _ = await sessionManager.stopRecording()
            } else {
                do {
                    try await sessionManager.startRecording(
                        name: sessionName.isEmpty ? nil : sessionName,
                        quality: selectedQuality
                    )
                } catch {
                    // Error surfaced via sessionManager.appError → alerts above
                }
            }
        }
    }
}

// MARK: - Recording settings sheet

struct RecordingSettingsSheet: View {
    @Binding var sessionName: String
    @Binding var quality: RecordingQuality
    @Environment(\.dismiss) private var dismiss

    @State private var deepgramAPIKey: String = ""
    @State private var showDeepgramKey: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Session") {
                    TextField("Session name (optional)", text: $sessionName)
                        .autocorrectionDisabled()
                }
                Section("Audio Quality") {
                    Picker("Quality", selection: $quality) {
                        ForEach(RecordingQuality.allCases) { q in
                            Text(q.displayName).tag(q)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section("Transcription API") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Deepgram")
                            .font(.subheadline.weight(.medium))
                        HStack {
                            if showDeepgramKey {
                                TextField("API key", text: $deepgramAPIKey)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                            } else {
                                SecureField("API key", text: $deepgramAPIKey)
                            }
                            Button {
                                showDeepgramKey.toggle()
                            } label: {
                                Image(systemName: showDeepgramKey ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("If no key is set, on-device Apple Speech is used.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        KeychainService.shared.deepgramAPIKey = deepgramAPIKey.isEmpty ? nil : deepgramAPIKey
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                deepgramAPIKey = KeychainService.shared.deepgramAPIKey ?? ""
            }
        }
    }
}

#Preview {
    RecordingView()
        .environment(AppDependencies.shared.sessionManager)
        .modelContainer(AppDependencies.shared.modelContainer)
}
