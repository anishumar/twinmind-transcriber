import Foundation

enum DateFormatters {
    static let sessionTitle: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d, h:mm a"
        return f
    }()

    static let sectionHeader: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    static let timeOnly: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    /// Real clock time for a segment in 24-hour format (e.g. "01:25", "13:30")
    static let segmentTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        return f
    }()

    static func elapsedString(from seconds: Double) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    /// Returns (prefix, lastDigit) for minimal-update display (e.g. "00:3" and "0" for 30 seconds).
    /// Use in widgets so only the changing digit re-renders instead of the whole time.
    static func elapsedStringSplit(from seconds: Double) -> (prefix: String, lastDigit: String) {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        let lastDigit = String(s % 10)
        let prefix: String
        if h > 0 {
            prefix = String(format: "%d:%02d:%01d", h, m, s / 10)
        } else {
            prefix = String(format: "%02d:%01d", m, s / 10)
        }
        return (prefix, lastDigit)
    }

    static func defaultSessionTitle() -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d 'at' h:mm a"
        return "Recording – \(f.string(from: Date()))"
    }
}
