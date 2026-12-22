import Foundation

/// The editor's operations on the list of faces. The editor shows groups and their children as one flat list;
/// these functions map rows of that list back to the config. All pure.
enum LayoutEdit {
    /// A row of the flat list: a root entry, or a child of one.
    struct Row: Equatable, Sendable { var node: Int; var child: Int? }

    static func rows(_ nodes: [FaceNode]) -> [Row] {
        nodes.enumerated().flatMap { i, node -> [Row] in
            guard case .group(let g) = node else { return [Row(node: i, child: nil)] }
            return [Row(node: i, child: nil)] + g.faces.indices.map { Row(node: i, child: $0) }
        }
    }

    static func faceID(_ row: Row, in nodes: [FaceNode]) -> String? {
        guard nodes.indices.contains(row.node) else { return nil }
        switch (nodes[row.node], row.child) {
        case (.face(let id), nil): return id
        case (.group(let g), let c?): return g.faces.indices.contains(c) ? g.faces[c] : nil
        default: return nil
        }
    }

    /// Drops row `from` before row `to` (the numbering `onMove` uses). A face dropped among a group's children joins
    /// the group; dropped right after its last child it goes to the root, unless it already belonged to that group.
    static func move(_ nodes: [FaceNode], from: Int, to: Int) -> [FaceNode] {
        let all = rows(nodes)
        guard all.indices.contains(from), (0...all.count).contains(to), to != from, to != from + 1 else { return nodes }
        let source = all[from]
        let above = to > 0 ? all[to - 1] : nil, below = to < all.count ? all[to] : nil

        if source.child == nil, case .group = nodes[source.node] {
            // A whole group: it lands before the root entry it was dropped on, or after the group it was dropped into.
            var target = nodes.count
            if let below { target = below.child == nil ? below.node : below.node + 1 }
            guard target != source.node, target != source.node + 1 else { return nodes }
            var out = nodes
            let g = out.remove(at: source.node)
            out.insert(g, at: target > source.node ? target - 1 : target)
            return out
        }

        guard let id = faceID(source, in: nodes) else { return nodes }
        // Where it lands, in the original numbering.
        var group: (node: Int, child: Int)?
        if let below, let c = below.child { group = (below.node, c) }
        else if let above, case .group(let g) = nodes[above.node], g.faces.isEmpty || source.node == above.node, above.node != source.node || source.child != nil {
            group = (above.node, g.faces.count)
        }
        if let group, case .group(let g) = nodes[group.node], source.node != group.node, g.faces.contains(id) { return nodes }

        let rootTarget = below?.node ?? nodes.count
        var out: [FaceNode?] = nodes
        if let c = source.child, case .group(var g) = nodes[source.node] {
            g.faces.remove(at: c)
            var insertAt = group?.child ?? 0
            if let group, group.node == source.node {
                if insertAt > c { insertAt -= 1 }
                g.faces.insert(id, at: insertAt)
                out[source.node] = .group(g)
                return out.compactMap { $0 }
            }
            out[source.node] = .group(g)
        } else {
            out[source.node] = nil
        }
        if let group, case .group(var g) = nodes[group.node] {
            g.faces.insert(id, at: group.child)
            out[group.node] = .group(g)
        } else {
            out.insert(.face(id), at: rootTarget)
        }
        return out.compactMap { $0 }
    }

    static func remove(_ row: Row, from nodes: [FaceNode]) -> [FaceNode] {
        guard nodes.indices.contains(row.node) else { return nodes }
        var out = nodes
        if let c = row.child, case .group(var g) = nodes[row.node], g.faces.indices.contains(c) {
            g.faces.remove(at: c); out[row.node] = .group(g)
        } else if row.child == nil { out.remove(at: row.node) }
        return out
    }

    /// Moves a face into the group at `group` (nil: out to the root, right after its old group).
    static func assign(_ row: Row, toGroup group: Int?, in nodes: [FaceNode]) -> [FaceNode] {
        guard let id = faceID(row, in: nodes) else { return nodes }
        if let group {
            guard nodes.indices.contains(group), group != row.node, case .group(var g) = nodes[group], !g.faces.contains(id) else { return nodes }
            g.faces.append(id)
            var out = nodes
            out[group] = .group(g)
            return remove(row, from: out)
        }
        guard row.child != nil else { return nodes }
        var out = remove(row, from: nodes)
        out.insert(.face(id), at: row.node + 1)
        return out
    }

    /// Puts a face at the root, before the first group; or takes it out of wherever it is.
    static func set(_ id: String, on: Bool, in nodes: [FaceNode]) -> [FaceNode] {
        let at = rows(nodes).filter { faceID($0, in: nodes) == id }
        if on {
            guard at.isEmpty else { return nodes }
            var out = nodes
            out.insert(.face(id), at: nodes.firstIndex { if case .group = $0 { true } else { false } } ?? nodes.count)
            return out
        }
        return at.reversed().reduce(nodes) { remove($1, from: $0) }
    }

    /// Replaces a group with its faces.
    static func ungroup(_ node: Int, in nodes: [FaceNode]) -> [FaceNode] {
        guard nodes.indices.contains(node), case .group(let g) = nodes[node] else { return nodes }
        var out = nodes
        out.replaceSubrange(node...node, with: g.faces.map { .face($0) })
        return out
    }

    /// "Group", "Group 2"… whatever is free.
    static func freeGroupName(_ nodes: [FaceNode], base: String = "Group") -> String {
        let taken = Set(nodes.compactMap { if case .group(let g) = $0 { g.name.lowercased() } else { nil } })
        var name = base, n = 2
        while taken.contains(name.lowercased()) { name = "\(base) \(n)"; n += 1 }
        return name
    }
}
