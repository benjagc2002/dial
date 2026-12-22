import Foundation

/// A label/value line in a face's card.
struct DetailRow: Equatable, Sendable {
    var label: String
    var value: String
}

/// How a face can be adjusted with ⌥ + scroll.
struct AdjustSpec: Equatable, Sendable {
    var value: Double
    var min: Double
    var max: Double
    var step: Double
    var unit: String

    /// nil when the numbers cannot describe a knob (step ≤ 0, max ≤ min).
    init?(value: Double, min: Double, max: Double, step: Double, unit: String = "") {
        guard step > 0, max > min, value.isFinite, min.isFinite, max.isFinite, step.isFinite else { return nil }
        self.min = min; self.max = max; self.step = step; self.unit = unit
        self.value = AdjustStepper.snapped(value, min: min, max: max, step: step)
    }
}

/// What a click on the card's action button does.
enum FaceAction: Equatable, Sendable {
    case url(String)
    case shortcut(String)      // Apple Shortcuts, run with `shortcuts run <name>`
    case command(String)       // run through /bin/sh -c
    case dial(String)          // internal: dial://refresh, dial://focus/stop …

    /// Parses an `open` string: `shortcut://<name>`, `cmd:<command>`, `dial://<what>` or a URL
    /// (a bare "github.com/pulls" gets https://). Blank → nil.
    static func parse(_ raw: String?) -> FaceAction? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.hasPrefix("cmd:") {
            let command = String(text.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            return command.isEmpty ? nil : .command(command)
        }
        if text.lowercased().hasPrefix("shortcut://") {
            let name = String(text.dropFirst("shortcut://".count))
            let decoded = name.removingPercentEncoding ?? name
            return decoded.isEmpty ? nil : .shortcut(decoded)
        }
        if text.lowercased().hasPrefix("dial://") {
            let what = String(text.dropFirst("dial://".count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return what.isEmpty ? nil : .dial(what)
        }
        if text.contains("://") || text.hasPrefix("x-apple.") || text.hasPrefix("mailto:") || text.hasPrefix("tel:") {
            return .url(text)
        }
        return .url("https://" + text)
    }

    /// Default button label when the face does not provide one.
    var defaultLabel: String {
        switch self {
        case .url: "Open"
        case .shortcut(let name): "Run \(name)"
        case .command: "Run"
        case .dial: "Do it"
        }
    }
}

enum SegmentState: Equatable, Sendable { case normal, alert, unavailable }

/// Summary of a group's children (segments of the ring).
struct GroupInfo: Equatable, Sendable {
    var segments: [SegmentState]
}

/// Everything the dial and card need to show one face (a leaf, or a group summarising its children).
struct FaceData: Equatable, Sendable, Identifiable {
    var id: String
    /// card header, e.g. "Battery".
    var name: String
    /// SF Symbol name.
    var icon: String
    /// Absolute path of a custom PNG/PDF icon drawn as a template instead of `icon` (falls back to it on failure).
    var iconImage: String?
    /// Accent colour (sRGB hex): icon, ring, card accent.
    var colorHex: UInt32
    /// Big text in the readout, e.g. "76%".
    var value: String
    /// Small label under it, e.g. "BATTERY · 40 MIN".
    var caption: String
    /// Ring fill 0...1; nil draws an empty track.
    var ring: Double?
    var alert: Bool
    var detail: [DetailRow]
    var action: FaceAction?
    var actionLabel: String?
    /// What clicking the middle of the dial does; nil opens the card.
    var click: BlockAction?
    var adjust: AdjustSpec?
    var group: GroupInfo?
    /// card headline (defaults to the face name) and the muted line under it.
    var headline: String?
    var subheadline: String?
    /// Parse/launch error shown in the card.
    var error: String?
    /// Hint under the knob while adjusting ("release ⌥ to start"); nil → "release ⌥ to apply".
    var adjustHint: String?
    /// The music face only: what is playing and on which player.
    var music: MusicState?
    /// A plugin's own card, when it describes one.
    var card: [CardBlock] = []
    /// What Dial did not understand in that card (for `-diagnose`).
    var warnings: [String] = []

    init(id: String, name: String, icon: String, colorHex: UInt32, value: String, caption: String = "",
         ring: Double? = nil, alert: Bool = false, detail: [DetailRow] = [], action: FaceAction? = nil,
         actionLabel: String? = nil, adjust: AdjustSpec? = nil, group: GroupInfo? = nil,
         headline: String? = nil, subheadline: String? = nil, error: String? = nil,
         adjustHint: String? = nil, iconImage: String? = nil, music: MusicState? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.colorHex = colorHex; self.value = value
        self.caption = caption; self.ring = ring; self.alert = alert; self.detail = detail; self.action = action
        self.actionLabel = actionLabel; self.adjust = adjust; self.group = group
        self.headline = headline; self.subheadline = subheadline; self.error = error
        self.adjustHint = adjustHint; self.iconImage = iconImage; self.music = music
    }

    var isGroup: Bool { group != nil }
    var buttonLabel: String? { action.map { actionLabel ?? $0.defaultLabel } }

    /// Placeholder while a face has no data yet or its source failed.
    static func unavailable(id: String, name: String, icon: String = "questionmark.circle",
                            colorHex: UInt32 = FaceColors.gray, error: String? = nil) -> FaceData {
        FaceData(id: id, name: name, icon: icon, colorHex: colorHex, value: "—", caption: name,
                 error: error)
    }
}

enum FaceColors {
    static let gray: UInt32 = 0x8E8E93
    static let alert: UInt32 = 0xFACC15
    static let group: UInt32 = 0x4ADE80
    static let plugin: UInt32 = 0xA78BFA
}
