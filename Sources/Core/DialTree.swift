import Foundation

/// The configured faces resolved against live data: what the dial shows at each level.
struct DialTree: Equatable, Sendable {
    var nodes: [FaceNode]

    var shapes: [DialNavigator.Shape] {
        nodes.map { node in
            switch node {
            case .face: .leaf
            case .group(let g): .group(children: g.faces.count)
            }
        }
    }

    /// Faces at the root: leaves as they are, groups summarised.
    func rootFaces(data: [String: FaceData]) -> [FaceData] {
        nodes.map { node in
            switch node {
            case .face(let id): data[id] ?? FaceCatalog.placeholder(id: id)
            case .group(let g): GroupSummary.make(g, children: children(of: g, data: data))
            }
        }
    }

    func children(of group: GroupSpec, data: [String: FaceData]) -> [FaceData] {
        group.faces.map { data[$0] ?? FaceCatalog.placeholder(id: $0) }
    }

    /// Faces shown when the navigator is inside root face `index`.
    func groupFaces(at index: Int, data: [String: FaceData]) -> [FaceData] {
        guard nodes.indices.contains(index), case .group(let g) = nodes[index] else { return [] }
        return children(of: g, data: data)
    }

    func groupSpec(at index: Int) -> GroupSpec? {
        guard nodes.indices.contains(index), case .group(let g) = nodes[index] else { return nil }
        return g
    }
}

/// Built-in face ids and their look; also the placeholder for ids nothing provides.
enum FaceCatalog {
    struct Entry: Sendable {
        var id: String
        var name: String
        var icon: String
        var colorHex: UInt32
    }

    static let builtins: [Entry] = [
        Entry(id: "focus", name: "Focus", icon: "timer", colorHex: 0xFF9F43),
        Entry(id: "meeting", name: "Meeting", icon: "calendar", colorHex: 0x3D7BFD),
        Entry(id: "music", name: "Music", icon: "music.note", colorHex: 0xFF6B8B),
        Entry(id: "battery", name: "Battery", icon: "battery.75percent", colorHex: 0x4ADE80),
        Entry(id: "cpu", name: "CPU", icon: "cpu", colorHex: 0x5AC8FA),
        Entry(id: "memory", name: "Memory", icon: "memorychip", colorHex: 0xBF5AF2),
        Entry(id: "disk", name: "Disk", icon: "internaldrive", colorHex: 0x8E9BFF),
    ]

    static func entry(_ id: String) -> Entry? { builtins.first { $0.id == id } }
    static func isBuiltin(_ id: String) -> Bool { entry(id) != nil }
    static let pluginPrefix = "plugin:"

    static func pluginID(_ faceID: String) -> String? {
        faceID.hasPrefix(pluginPrefix) ? String(faceID.dropFirst(pluginPrefix.count)) : nil
    }

    /// "github-prs" → "Github Prs".
    static func prettify(_ id: String) -> String {
        id.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// What an id shows before its first sample (or forever, if nothing provides it).
    static func placeholder(id: String) -> FaceData {
        if let e = entry(id) { return .unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex) }
        if let p = pluginID(id) {
            return .unavailable(id: id, name: prettify(p), icon: "puzzlepiece.extension", colorHex: FaceColors.plugin)
        }
        return .unavailable(id: id, name: id, error: "Unknown face “\(id)”. Built-ins: "
                            + builtins.map(\.id).joined(separator: ", ") + ", or plugin:<name>.")
    }
}
