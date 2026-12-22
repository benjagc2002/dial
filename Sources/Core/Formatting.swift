import Foundation

enum Fmt {
    /// "now", "12 min", "2 h", "3 d" — one unit, floored.
    static func countdown(_ seconds: TimeInterval) -> String {
        if seconds <= 0 { return "now" }
        if seconds < 3600 { return "\(max(1, Int(seconds / 60))) min" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h" }
        return "\(Int(seconds / 86_400)) d"
    }

    /// Compact countdown for the readout: "12m", "2h", "3d", "now".
    static func countdownShort(_ seconds: TimeInterval) -> String {
        if seconds <= 0 { return "now" }
        if seconds < 3600 { return "\(max(1, Int(seconds / 60)))m" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86_400))d"
    }

    /// "18:12" for a running timer (mm:ss; hours only past 99 minutes).
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        if s >= 100 * 60 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// "3:07": a song's position.
    static func track(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds : 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "40 min", "1 h 5 min" from minutes.
    static func minutes(_ total: Int) -> String {
        let m = max(0, total)
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }

    static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

    /// Decimal (1000-based) bytes: "3.0 GB", "812 MB".
    static func bytes(_ value: Int64) -> String {
        let v = Double(max(0, value))
        if v >= 1e12 { return String(format: "%.1f TB", v / 1e12) }
        if v >= 1e9 { return String(format: "%.0f GB", v / 1e9) }
        if v >= 1e6 { return String(format: "%.0f MB", v / 1e6) }
        return String(format: "%.0f KB", v / 1e3)
    }

    /// Shortens `text` to `limit` characters with an ellipsis.
    static func truncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit, limit > 1 else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}
