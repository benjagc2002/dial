import Foundation

/// A group declared in `dial.json`: one face at the root that holds child faces.
struct GroupSpec: Equatable, Sendable {
    var name: String
    var icon: String
    var colorHex: UInt32?
    var faces: [String]
}

/// How the user wants a face to look, over whatever it says about itself.
struct FaceStyle: Equatable, Sendable {
    var name: String?
    var icon: String?
    /// PNG/PDF, absolute or relative to `~/.config/dial/`.
    var iconImage: String?
    var colorHex: UInt32?

    var isEmpty: Bool { self == FaceStyle() }

    func applied(to face: FaceData) -> FaceData {
        var f = face
        if let name { f.name = name }
        if let icon { f.icon = icon; f.iconImage = nil }
        if let iconImage { f.iconImage = iconImage }
        // A built-in that turns yellow to warn keeps its warning.
        if let colorHex, !(face.alert && face.colorHex == FaceColors.alert) { f.colorHex = colorHex }
        return f
    }
}

/// The screen edge the dial lives on.
enum DialSide: String, Sendable { case left, right }

enum FaceNode: Equatable, Sendable {
    case face(String)
    case group(GroupSpec)
}

enum ConfigError: Error, Equatable {
    case notJSON
    case missingFaces
    case noFaces
}

/// `~/.config/dial/dial.json`.
struct DialConfig: Equatable, Sendable {
    var nodes: [FaceNode]
    /// Per-face looks, by face id.
    var styles: [String: FaceStyle] = [:]
    var side: DialSide = .right
    /// Things worth telling the user about that did not stop the config from loading.
    var warnings: [String]

    static let rootSoftLimit = 6
    static let defaultIcon = "folder"

    /// Written on first launch when no file exists. Only faces that need no permission: Music and Meeting are turned on
    /// in the welcome window, which is when macOS asks.
    static let defaultJSON = """
    {
      "faces": [
        "focus",
        { "group": "System", "icon": "square.grid.2x2", "faces": ["battery", "cpu", "memory", "disk"] }
      ]
    }
    """

    /// `keepingEmptyGroups` is for the editor: a group just created has nothing in it yet.
    static func parse(_ data: Data, keepingEmptyGroups: Bool = false) -> Result<DialConfig, ConfigError> {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.notJSON) }
        guard let entries = json["faces"] as? [Any] else { return .failure(.missingFaces) }
        var nodes: [FaceNode] = []
        var warnings: [String] = []
        var styles: [String: FaceStyle] = [:]
        /// A face entry: `"id"`, or `{ "face": "id", "name": …, "icon": …, "color": … }`.
        func faceID(_ entry: Any) -> String? {
            if let id = entry as? String { return id.trimmingCharacters(in: .whitespaces) }
            guard let o = entry as? [String: Any], let id = (o["face"] as? String)?.trimmingCharacters(in: .whitespaces) else { return nil }
            func s(_ k: String) -> String? { (o[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            let style = FaceStyle(name: s("name"), icon: s("icon"), iconImage: s("iconImage"), colorHex: s("color").flatMap(HexColor.parse))
            if !style.isEmpty { styles[id] = style }
            return id
        }
        for entry in entries {
            if let id = faceID(entry) {
                if id.isEmpty { warnings.append("Empty face id ignored."); continue }
                nodes.append(.face(id))
            } else if let object = entry as? [String: Any], let name = object["group"] as? String {
                var ids: [String] = []
                for child in (object["faces"] as? [Any]) ?? [] {
                    if let id = faceID(child), !id.isEmpty {
                        ids.append(id)
                    } else {
                        warnings.append("Group “\(name)”: only face ids are allowed inside a group (no nesting).")
                    }
                }
                guard !ids.isEmpty || keepingEmptyGroups else { warnings.append("Group “\(name)” has no faces and was skipped."); continue }
                let icon = (object["icon"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultIcon
                let color = (object["color"] as? String).flatMap(HexColor.parse)
                nodes.append(.group(GroupSpec(name: name, icon: icon, colorHex: color, faces: ids)))
            } else {
                warnings.append("Unrecognised entry in “faces” ignored.")
            }
        }
        guard !nodes.isEmpty else { return .failure(.noFaces) }
        if nodes.count > rootSoftLimit {
            warnings.append("\(nodes.count) faces at the root; more than \(rootSoftLimit) gets crowded — consider a group.")
        }
        let side = (json["side"] as? String).flatMap { DialSide(rawValue: $0.lowercased()) } ?? .right
        return .success(DialConfig(nodes: nodes, styles: styles, side: side, warnings: warnings))
    }

    /// The file's contents after an edit. Keys Dial does not know (in `original`) are kept.
    func json(updating original: Data? = nil) -> Data {
        var root = original.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        func entry(_ id: String) -> Any {
            guard let s = styles[id], !s.isEmpty else { return id }
            var o: [String: Any] = ["face": id]
            o["name"] = s.name; o["icon"] = s.icon; o["iconImage"] = s.iconImage
            o["color"] = s.colorHex.map(HexColor.format)
            return o
        }
        root["faces"] = nodes.map { node -> Any in
            switch node {
            case .face(let id): return entry(id)
            case .group(let g):
                var o: [String: Any] = ["group": g.name, "icon": g.icon, "faces": g.faces.map(entry)]
                o["color"] = g.colorHex.map(HexColor.format)
                return o
            }
        }
        if side == .left { root["side"] = "left" } else { root["side"] = nil }
        return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// Every face id the config mentions (children included), in order, without duplicates.
    var allFaceIDs: [String] {
        var seen = Set<String>(), out: [String] = []
        for node in nodes {
            let ids: [String]
            switch node {
            case .face(let id): ids = [id]
            case .group(let g): ids = g.faces
            }
            for id in ids where seen.insert(id).inserted { out.append(id) }
        }
        return out
    }
}

enum HexColor {
    static func format(_ v: UInt32) -> String { String(format: "#%06x", v & 0xFFFFFF) }

    /// "#a78bfa" / "a78bfa" → 0xA78BFA. Anything else → nil.
    static func parse(_ text: String) -> UInt32? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return v
    }
}
