import AppIntents
import Foundation

// MARK: - StartRecordingIntent
//
// Added to: main app target + TwinMindWidget extension target.
// perform() calls IntentBridge — no SessionManager reference, compiles in all targets.
// At runtime the system dispatches perform() to the main app process (not the widget).

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Recording"
    static var description = IntentDescription("Start a new TwinMind recording session.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Session Name", description: "Optional name for the recording session.")
    var sessionName: String?

    @Parameter(title: "Quality", description: "Recording audio quality.")
    var quality: RecordingQualityEntity?

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let handler = IntentBridge.startRecording else {
            throw IntentError.failedToStart("App not ready. Please open TwinMind first.")
        }
        let name = sessionName
        let q = quality?.quality ?? .standard
        do {
            let id = try await handler(name, q)
            return .result(
                value: id.uuidString,
                dialog: IntentDialog(
                    stringLiteral: "Recording started\(name.map { " – \($0)" } ?? "")."
                )
            )
        } catch RecordingError.alreadyRecording {
            throw IntentError.failedToStart("A recording is already in progress.")
        } catch RecordingError.permissionDenied {
            throw IntentError.failedToStart("Microphone permission is required.")
        } catch {
            throw IntentError.failedToStart(error.localizedDescription)
        }
    }
}

// MARK: - RecordingQualityEntity

struct RecordingQualityEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Recording Quality"
    static var defaultQuery = RecordingQualityQuery()

    var id: String
    var quality: RecordingQuality
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: quality.displayName))
    }

    static let all: [RecordingQualityEntity] = RecordingQuality.allCases.map {
        RecordingQualityEntity(id: $0.rawValue, quality: $0)
    }
}

struct RecordingQualityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RecordingQualityEntity] {
        RecordingQualityEntity.all.filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [RecordingQualityEntity] {
        RecordingQualityEntity.all
    }
}
