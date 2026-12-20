import Foundation

/// Pure logic behind the built-in faces (the sampling itself lives in the app layer).
enum BuiltinMath {
    // MARK: Focus timer

    static let focusRange: (min: Double, max: Double, step: Double) = (5, 90, 5)
    static let focusDefaultMinutes = 25.0

    /// Seconds left of a timer that ends at `end`, or 0.
    static func remaining(until end: Date, now: Date) -> TimeInterval { max(0, end.timeIntervalSince(now)) }

    static func focusAdjust(minutes: Double) -> AdjustSpec? {
        AdjustSpec(value: minutes, min: focusRange.min, max: focusRange.max, step: focusRange.step, unit: "min")
    }

    // MARK: Meeting

    /// First Meet / Zoom / Teams link found in an event's location, URL or notes.
    static func joinURL(in texts: [String?]) -> String? {
        let pattern = #"https?://[^\s<>"')]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com"]
        for text in texts.compactMap({ $0 }) {
            let ns = text as NSString
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let url = ns.substring(with: m.range)
                if let host = URL(string: url)?.host?.lowercased(), hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
            }
        }
        return nil
    }

    /// "Meet", "Zoom", "Teams" for a join link.
    static func serviceName(forJoinURL url: String) -> String? {
        let host = URL(string: url)?.host?.lowercased() ?? ""
        if host.contains("meet.google") { return "Meet" }
        if host.contains("zoom") { return "Zoom" }
        if host.contains("teams") { return "Teams" }
        if host.contains("webex") { return "Webex" }
        if host.contains("whereby") { return "Whereby" }
        return nil
    }

    /// Ring for "time until the event": full when it is imminent, empty an hour (or more) away.
    static func meetingRing(secondsUntil: TimeInterval, horizon: TimeInterval = 3600) -> Double {
        1 - min(1, max(0, secondsUntil / horizon))
    }

    // MARK: Music

    struct NowPlaying: Equatable, Sendable {
        var state: String      // playing | paused | stopped
        var title: String
        var artist: String
        var position: Double
        var duration: Double
        var app: String

        var isPlaying: Bool { state == "playing" }
        var progress: Double? { duration > 0 ? min(1, max(0, position / duration)) : nil }
    }

    /// Parses the tab-separated line the AppleScript prints: `app⇥state⇥title⇥artist⇥position⇥duration`.
    static func parseNowPlaying(_ output: String) -> NowPlaying? {
        let parts = output.trimmingCharacters(in: .newlines).components(separatedBy: "\t")
        guard parts.count >= 6, ["playing", "paused", "stopped"].contains(parts[1]) else { return nil }
        return NowPlaying(state: parts[1], title: parts[2], artist: parts[3],
                          position: Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0,
                          duration: Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0, app: parts[0])
    }

    /// Parses the script's whole answer: `volume` then, when a player is running, its now-playing fields,
    /// all tab-separated (`volume⇥app⇥state⇥title⇥artist⇥position⇥duration`).
    static func parseMusic(_ output: String) -> (volume: Int?, nowPlaying: NowPlaying?) {
        let text = output.trimmingCharacters(in: .newlines)
        guard let tab = text.firstIndex(of: "\t") else { return (Int(text.trimmingCharacters(in: .whitespaces)), nil) }
        let volume = Int(text[..<tab].trimmingCharacters(in: .whitespaces))
        return (volume, parseNowPlaying(String(text[text.index(after: tab)...])))
    }

    // MARK: Battery

    /// "40 min", "2 h 5 min" remaining; nil when macOS has no estimate (-1) yet.
    static func batteryTime(minutes: Int) -> String? { minutes >= 0 ? Fmt.minutes(minutes) : nil }

    static func batteryIsLow(percent: Int, charging: Bool) -> Bool { !charging && percent <= 20 }

    // MARK: CPU / memory

    /// Load % between two cumulative tick samples: busy / total.
    static func cpuLoad(busyDelta: UInt64, totalDelta: UInt64) -> Double {
        totalDelta == 0 ? 0 : min(1, Double(busyDelta) / Double(totalDelta))
    }

    /// Memory pressure as the share of RAM that is not free or easily reclaimable.
    static func memoryPressure(active: UInt64, wired: UInt64, compressed: UInt64, total: UInt64) -> Double {
        total == 0 ? 0 : min(1, Double(active + wired + compressed) / Double(total))
    }

    // MARK: Disk

    static func diskIsLow(free: Int64, total: Int64) -> Bool { total > 0 && Double(free) / Double(total) < 0.10 }
}
