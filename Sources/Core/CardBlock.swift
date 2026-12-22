import Foundation

/// What touching something in a plugin's card does: open a thing, or run the script again with
/// `DIAL_ACTION=<id>` (and `DIAL_VALUE` for toggles and sliders).
enum BlockAction: Equatable, Sendable {
    case open(FaceAction)
    case script(String)
}

/// One piece of a plugin's card. Dial draws them; scripts only say what goes in.
enum CardBlock: Equatable, Sendable {
    enum TextStyle: String, Sendable { case title, body, note }
    enum ChartStyle: String, Sendable { case line, bars }

    struct Item: Equatable, Sendable {
        var title: String
        var subtitle: String?
        var value: String?
        var icon: String?
        var action: BlockAction?
    }
    struct Button: Equatable, Sendable {
        var label: String?
        var icon: String?
        var primary: Bool
        var action: BlockAction
    }

    case text(String, TextStyle)
    case row(DetailRow)
    case bar(label: String, fraction: Double, text: String?, note: String?)
    case stats([DetailRow])
    case chart(values: [Double], style: ChartStyle, label: String?, text: String?, range: [String])
    case list([Item])
    case image(path: String, height: Double)
    case buttons([Button])
    case toggle(label: String, isOn: Bool, action: String)
    case slider(label: String, spec: AdjustSpec, action: String)
}

enum CardParser {
    static let maxBlocks = 16
    static let maxItems = 12
    static let maxButtons = 4
    static let maxPoints = 120

    /// Reads the `card` array. A block that cannot be understood is skipped and explained, never fatal.
    static func parse(_ any: Any?, facesDirectory: URL?) -> (blocks: [CardBlock], warnings: [String]) {
        guard let any else { return ([], []) }
        guard let raw = any as? [Any] else { return ([], ["“card” must be an array of blocks."]) }
        var out: [CardBlock] = [], warnings: [String] = []
        for (i, entry) in raw.enumerated() {
            guard out.count < maxBlocks else { warnings.append("Only the first \(maxBlocks) blocks are drawn."); break }
            guard let d = entry as? [String: Any], let type = JSONValue.string(d["type"]) else {
                warnings.append("Block \(i + 1): needs a “type”."); continue
            }
            switch block(type, d, facesDirectory) {
            case .success(let b): out.append(b)
            case .failure(let problem): warnings.append("Block \(i + 1) (\(type)): \(problem.text)")
            }
        }
        return (out, warnings)
    }

    struct Problem: Error { var text: String }

    private static func block(_ type: String, _ d: [String: Any], _ dir: URL?) -> Result<CardBlock, Problem> {
        func s(_ k: String) -> String? { JSONValue.string(d[k]).flatMap { $0.isEmpty ? nil : $0 } }
        func missing(_ what: String) -> Result<CardBlock, Problem> { .failure(Problem(text: "needs \(what).")) }
        switch type {
        case "text":
            guard let t = s("text") else { return missing("“text”") }
            return .success(.text(t, s("style").flatMap(CardBlock.TextStyle.init) ?? .body))
        case "row":
            guard let l = s("label") else { return missing("“label”") }
            return .success(.row(DetailRow(label: l, value: s("value") ?? "")))
        case "bar":
            guard let l = s("label") else { return missing("“label”") }
            guard let v = JSONValue.number(d["value"]) else { return missing("a “value” between 0 and 1") }
            return .success(.bar(label: l, fraction: min(1, max(0, v)), text: s("text"), note: s("note")))
        case "stats":
            let rows = rows(d["items"])
            return rows.isEmpty ? missing("“items” with label and value") : .success(.stats(Array(rows.prefix(maxItems))))
        case "chart":
            let v = ((d["values"] as? [Any]) ?? []).compactMap(JSONValue.number).filter(\.isFinite)
            guard v.count >= 2 else { return missing("at least two numbers in “values”") }
            let range = ((d["range"] as? [Any]) ?? []).compactMap(JSONValue.string)
            return .success(.chart(values: Array(v.suffix(maxPoints)), style: s("style").flatMap(CardBlock.ChartStyle.init) ?? .line,
                                   label: s("label"), text: s("text"), range: range.count == 2 ? range : []))
        case "list":
            let items: [CardBlock.Item] = ((d["items"] as? [Any]) ?? []).compactMap { any in
                if let t = any as? String { return .init(title: t) }
                guard let i = any as? [String: Any], let t = JSONValue.string(i["title"]) else { return nil }
                return .init(title: t, subtitle: JSONValue.string(i["subtitle"]), value: JSONValue.string(i["value"]),
                             icon: JSONValue.string(i["icon"]), action: action(i))
            }
            return items.isEmpty ? missing("“items” with a title") : .success(.list(Array(items.prefix(maxItems))))
        case "image":
            guard let raw = s("path") else { return missing("“path”") }
            guard let path = IconImagePath.expand(raw, relativeTo: dir) else {
                return .failure(Problem(text: "“path” must be a file on this Mac."))
            }
            return .success(.image(path: path, height: min(240, max(40, JSONValue.number(d["height"]) ?? 130))))
        case "buttons":
            let buttons: [CardBlock.Button] = ((d["items"] as? [Any]) ?? []).compactMap { any in
                guard let b = any as? [String: Any], let a = action(b) else { return nil }
                let label = JSONValue.string(b["label"]), icon = JSONValue.string(b["icon"])
                guard label != nil || icon != nil else { return nil }
                return .init(label: label, icon: icon, primary: (b["primary"] as? Bool) ?? false, action: a)
            }
            return buttons.isEmpty ? missing("“items”, each with a label or icon and an “action” or “open”")
                                   : .success(.buttons(Array(buttons.prefix(maxButtons))))
        case "toggle":
            guard let l = s("label"), let a = s("action") else { return missing("“label” and “action”") }
            return .success(.toggle(label: l, isOn: (d["on"] as? Bool) ?? false, action: a))
        case "slider":
            guard let a = s("action"), let v = JSONValue.number(d["value"]) else { return missing("“action” and “value”") }
            guard let spec = AdjustSpec(value: v, min: JSONValue.number(d["min"]) ?? 0, max: JSONValue.number(d["max"]) ?? 100,
                                        step: JSONValue.number(d["step"]) ?? 1, unit: s("unit") ?? "") else {
                return .failure(Problem(text: "min, max and step do not describe a slider."))
            }
            return .success(.slider(label: s("label") ?? "", spec: spec, action: a))
        default:
            return .failure(Problem(text: "unknown type. Known: text, row, bar, stats, chart, list, image, buttons, toggle, slider."))
        }
    }

    private static func rows(_ any: Any?) -> [DetailRow] {
        ((any as? [Any]) ?? []).compactMap { item in
            guard let r = item as? [String: Any], let l = JSONValue.string(r["label"]) else { return nil }
            return DetailRow(label: l, value: JSONValue.string(r["value"]) ?? "")
        }
    }

    /// `action` (run the script) wins over `open`.
    private static func action(_ d: [String: Any]) -> BlockAction? {
        if let id = JSONValue.string(d["action"]), !id.isEmpty { return .script(id) }
        return FaceAction.parse(JSONValue.string(d["open"])).map(BlockAction.open)
    }
}

/// Lenient reads: scripts often print numbers as strings and the other way round.
enum JSONValue {
    static func string(_ any: Any?) -> String? {
        switch any {
        case let s as String: return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return AdjustStepper.format(n.doubleValue)
        default: return nil
        }
    }

    static func number(_ any: Any?) -> Double? {
        switch any {
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }
}

enum ChartMath {
    /// 0…1 heights. Bars start at zero; a line uses the full height between its lowest and highest point.
    static func heights(_ values: [Double], style: CardBlock.ChartStyle) -> [Double] {
        guard let hi = values.max(), let lo = values.min() else { return [] }
        let base = style == .bars ? min(0, lo) : lo
        guard hi > base else { return values.map { _ in style == .bars ? 0 : 0.5 } }
        return values.map { ($0 - base) / (hi - base) }
    }
}
