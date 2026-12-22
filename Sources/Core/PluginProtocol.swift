import Foundation

enum PluginParseError: Error, Equatable {
    case empty
    case notJSON
    case notObject
    case missingValue
}

/// What a plugin script prints to stdout.
struct PluginOutput: Equatable, Sendable {
    var value: String
    var caption: String?
    var ring: Double?
    var icon: String?
    /// Raw `iconImage` as printed by the script (not yet resolved against the faces directory).
    var iconImage: String?
    var colorHex: UInt32?
    var alert: Bool
    var detail: [DetailRow]
    var open: String?
    var openLabel: String?
    var adjust: AdjustSpec?
    var title: String?
    var subtitle: String?
    /// What clicking the middle of the dial does: `open`, or an action the script answers.
    var click: String?
    var card: [CardBlock] = []
    /// What was wrong with the card, for `-diagnose` and the log.
    var warnings: [String] = []

    /// Parses one JSON object. Only `value` is required. If the whole output is not JSON, falls back to the
    /// last line that looks like an object, so a script that also prints progress lines still works.
    static func parse(_ data: Data, facesDirectory: URL? = nil) -> Result<PluginOutput, PluginParseError> {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        var object = try? JSONSerialization.jsonObject(with: Data(text.utf8))
        if object == nil, let line = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("{") }) {
            object = try? JSONSerialization.jsonObject(with: Data(line.utf8))
        }
        guard let object else { return .failure(.notJSON) }
        guard let dict = object as? [String: Any] else { return .failure(.notObject) }
        guard let value = string(dict["value"]) else { return .failure(.missingValue) }

        var ring: Double?
        if let r = number(dict["ring"]) { ring = min(1, max(0, r)) }
        let rows: [DetailRow] = ((dict["detail"] as? [Any]) ?? []).compactMap { item in
            guard let row = item as? [String: Any], let label = string(row["label"]) else { return nil }
            return DetailRow(label: label, value: string(row["value"]) ?? "")
        }
        var adjust: AdjustSpec?
        if let a = dict["adjust"] as? [String: Any], let v = number(a["value"]), let lo = number(a["min"]),
           let hi = number(a["max"]) {
            adjust = AdjustSpec(value: v, min: lo, max: hi, step: number(a["step"]) ?? 1,
                                unit: string(a["unit"]) ?? "")
        }
        let card = CardParser.parse(dict["card"], facesDirectory: facesDirectory)
        return .success(PluginOutput(
            value: value, caption: string(dict["caption"]), ring: ring, icon: string(dict["icon"]),
            iconImage: string(dict["iconImage"]).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
            colorHex: string(dict["color"]).flatMap(HexColor.parse), alert: (dict["alert"] as? Bool) ?? false,
            detail: rows, open: string(dict["open"]), openLabel: string(dict["openLabel"]), adjust: adjust,
            title: string(dict["title"]), subtitle: string(dict["subtitle"]),
            click: string(dict["click"]).flatMap { $0.isEmpty ? nil : $0 },
            card: card.blocks, warnings: card.warnings))
    }

    /// Where the JSON breaks, for whoever has to fix the script.
    static func explainInvalidJSON(_ data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        var why = "The output is not valid JSON."
        do { _ = try JSONSerialization.jsonObject(with: Data(text.utf8)) } catch {
            if let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String { why += " \(detail)" }
        }
        return why + "\nIt printed: \(text.prefix(240))\(text.count > 240 ? "…" : "")"
    }

    /// The face a plugin with this id shows.
    func face(id: String, fallbackName: String, facesDirectory: URL? = nil) -> FaceData {
        let name = title ?? fallbackName
        var face = FaceData(id: id, name: name, icon: icon ?? "puzzlepiece.extension",
                        colorHex: colorHex ?? FaceColors.plugin, value: value,
                        caption: caption ?? fallbackName, ring: ring, alert: alert, detail: detail,
                        action: FaceAction.parse(open), actionLabel: openLabel, adjust: adjust,
                        headline: title, subheadline: subtitle,
                        iconImage: IconImagePath.resolve(iconImage, relativeTo: facesDirectory))
        face.click = click == "open" ? face.action.map(BlockAction.open) : click.map(BlockAction.script)
        face.card = card; face.warnings = warnings
        return face
    }

    private static func string(_ any: Any?) -> String? { JSONValue.string(any) }
    private static func number(_ any: Any?) -> Double? { JSONValue.number(any) }
}

/// `<id>.<interval>.<ext>` in `~/.config/dial/faces/`.
struct PluginFile: Equatable, Sendable {
    var id: String
    var interval: TimeInterval
    var fileName: String

    static let defaultInterval: TimeInterval = 60
    static let minimumInterval: TimeInterval = 1

    /// "10s", "5m", "1h" (and "2d"); nil when it is not an interval.
    static func parseInterval(_ text: String) -> TimeInterval? {
        guard let unit = text.last, text.count >= 2, let n = Double(text.dropLast()), n > 0 else { return nil }
        let factor: Double
        switch unit {
        case "s": factor = 1
        case "m": factor = 60
        case "h": factor = 3600
        case "d": factor = 86_400
        default: return nil
        }
        return max(minimumInterval, n * factor)
    }

    /// "github-prs.5m.sh" → id "github-prs", 300 s. A name without an interval part ("ci.sh") runs every
    /// minute; hidden files and files without an id are not plugins.
    static func parse(fileName: String) -> PluginFile? {
        guard !fileName.hasPrefix("."), !fileName.hasPrefix("_") else { return nil }
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty else { return nil }
        if parts.count >= 3, let interval = parseInterval(parts[1]) {
            return PluginFile(id: parts[0], interval: interval, fileName: fileName)
        }
        return PluginFile(id: parts[0], interval: defaultInterval, fileName: fileName)
    }
}

/// Resolves a plugin's `iconImage` to an absolute file path.
enum IconImagePath {
    /// `~` expands to the home folder; an absolute path stays as is; anything else is relative to the faces
    /// directory (nil directory → the path cannot be resolved). Blank → nil. Only `.png` and `.pdf` are accepted.
    static func resolve(_ raw: String?, relativeTo directory: URL?) -> String? {
        raw.flatMap { expand($0, relativeTo: directory, extensions: ["png", "pdf"]) }
    }

    /// Same rules for the pictures inside a card, which may also be photos. URLs are refused: Dial never downloads
    /// what a script points at.
    static func expand(_ raw: String, relativeTo directory: URL?,
                       extensions: Set<String> = ["png", "pdf", "jpg", "jpeg", "heic", "gif"]) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("://") else { return nil }
        let expanded = (text as NSString).expandingTildeInPath
        guard extensions.contains((expanded as NSString).pathExtension.lowercased()) else { return nil }
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL.path }
        guard let directory else { return nil }
        return directory.appendingPathComponent(expanded).standardizedFileURL.path
    }
}
