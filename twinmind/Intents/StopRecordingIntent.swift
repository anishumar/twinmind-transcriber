import AppIntents
import Foundation

// MARK: - StopRecordingIntent
//
// Added to: main app target + TwinMindWidget extension target.
// perform() calls IntentBridge — no SessionManager reference, compiles in all targets.

struct StopRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Recording"
    static var description = IntentDescription("Stop the active TwinMind recording session.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let handler = IntentBridge.stopRecording else {
            throw IntentError.noActiveRecording
        }
        guard let result = await handler() else {
            throw IntentError.noActiveRecording
        }
        let dialog = IntentDialog(
            stringLiteral:
            "Stopped \"\(result.title)\". \(result.duration), \(result.segments) segment\(result.segments == 1 ? "" : "s")."
        )
        return .result(value: result.id.uuidString, dialog: dialog)
    }
}

// MARK: - SessionSummaryEntity

struct SessionSummaryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Session Summary"
    static var defaultQuery = SessionSummaryQuery()

    var id: String
    var title: String
    var durationFormatted: String
    var segmentCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: title),
            subtitle: LocalizedStringResource(
                stringLiteral: "\(durationFormatted) • \(segmentCount) segments"
            )
        )
    }
}

struct SessionSummaryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [SessionSummaryEntity] { [] }
}
