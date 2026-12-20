import Foundation

/// A group declared in `dial.json`: one face at the root that holds child faces.
struct GroupSpec: Equatable, Sendable {
    var name: String
    var icon: String
    var colorHex: UInt32?
    var faces: [String]
}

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
    /// Things worth telling the user about that did not stop the config from loading.
    var warnings: [String]

    static let rootSoftLimit = 6
    static let defaultIcon = "folder"

    /// Written on first launch when no file exists.
    static let defaultJSON = """
    {
      "faces": [
        "focus", "meeting", "music",
        { "group": "System", "icon": "square.grid.2x2", "faces": ["battery", "cpu", "memory", "disk"] }
      ]
    }
    """

    static func parse(_ data: Data) -> Result<DialConfig, ConfigError> {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.notJSON) }
        guard let entries = json["faces"] as? [Any] else { return .failure(.missingFaces) }
        var nodes: [FaceNode] = []
        var warnings: [String] = []
        for entry in entries {
            if let id = entry as? String {
                let trimmed = id.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { warnings.append("Empty face id ignored."); continue }
                nodes.append(.face(trimmed))
            } else if let object = entry as? [String: Any], let name = object["group"] as? String {
                var ids: [String] = []
                for child in (object["faces"] as? [Any]) ?? [] {
                    if let id = child as? String, !id.trimmingCharacters(in: .whitespaces).isEmpty {
                        ids.append(id.trimmingCharacters(in: .whitespaces))
                    } else {
                        warnings.append("Group “\(name)”: only face ids are allowed inside a group (no nesting in v0.1).")
                    }
                }
                guard !ids.isEmpty else { warnings.append("Group “\(name)” has no faces and was skipped."); continue }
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
        return .success(DialConfig(nodes: nodes, warnings: warnings))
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
    /// "#a78bfa" / "a78bfa" → 0xA78BFA. Anything else → nil.
    static func parse(_ text: String) -> UInt32? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return v
    }
}
