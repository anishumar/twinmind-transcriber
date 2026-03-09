import Foundation

/// Shared state between main app and widget extension via App Group.
/// Requires "group.in.anishumar.twinmind" in both app and widget entitlements.
enum WidgetSharedStore {
    private static let suiteName = "group.in.anishumar.twinmind"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: suiteName) }

    private enum Keys {
        static let isRecording = "isRecording"
        static let elapsedSeconds = "elapsedSeconds"
        static let sessionStartDate = "sessionStartDate"
        static let sessionTitle = "sessionTitle"
        static let transcribedCount = "transcribedCount"
        static let totalSegmentCount = "totalSegmentCount"
    }

    static func write(
        isRecording: Bool,
        elapsedSeconds: Double = 0,
        sessionStartDate: Date? = nil,
        sessionTitle: String? = nil,
        transcribedCount: Int = 0,
        totalSegmentCount: Int = 0
    ) {
        defaults?.set(isRecording, forKey: Keys.isRecording)
        defaults?.set(elapsedSeconds, forKey: Keys.elapsedSeconds)
        defaults?.set(sessionStartDate?.timeIntervalSince1970, forKey: Keys.sessionStartDate)
        defaults?.set(sessionTitle, forKey: Keys.sessionTitle)
        defaults?.set(transcribedCount, forKey: Keys.transcribedCount)
        defaults?.set(totalSegmentCount, forKey: Keys.totalSegmentCount)
        defaults?.synchronize()
    }

    static func read() -> (isRecording: Bool, elapsedSeconds: Double, sessionStartDate: Date?, sessionTitle: String?, transcribedCount: Int, totalSegmentCount: Int) {
        let d = defaults
        let startTimestamp = d?.double(forKey: Keys.sessionStartDate)
        return (
            d?.bool(forKey: Keys.isRecording) ?? false,
            d?.double(forKey: Keys.elapsedSeconds) ?? 0,
            startTimestamp.map { Date(timeIntervalSince1970: $0) },
            d?.string(forKey: Keys.sessionTitle),
            d?.integer(forKey: Keys.transcribedCount) ?? 0,
            d?.integer(forKey: Keys.totalSegmentCount) ?? 0
        )
    }
}
