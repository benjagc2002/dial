import Foundation

/// The navigation state machine: which level the dial shows (root, or inside one group), where the carousel
/// stands, and how scrolling past the end of a group leaves it. Pure value type, driven by the controller.
struct DialNavigator: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        case leaf
        case group(children: Int)
    }

    enum ScrollOutcome: Equatable, Sendable {
        case moved
        case exitedGroup
    }

    /// Scrolling this many faces past the first/last child leaves the group.
    static let exitThreshold = 0.8

    private(set) var root: [Shape]
    /// Index (in `root`) of the group being shown, or nil at the root.
    private(set) var group: Int?
    /// Continuous face index at the current level (unbounded at the root, clamped inside a group).
    private(set) var position: Double
    private var rootPosition: Double
    /// Signed scroll accumulated beyond the first (negative) or last (positive) child.
    private(set) var overscroll: Double

    init(root: [Shape]) {
        self.root = root; group = nil; position = 0; rootPosition = 0; overscroll = 0
    }

    // MARK: Queries

    var inGroup: Bool { group != nil }

    /// Number of faces at the current level.
    var count: Int {
        guard let group, case .group(let n) = root[group] else { return root.count }
        return n
    }

    /// Index of the face under the pointer at the current level.
    var activeIndex: Int { DialRotation.nearestFace(position: position, count: max(1, count)) }

    /// Can ⏎ / a click on the active face enter a group?
    var canEnter: Bool {
        guard group == nil, !root.isEmpty, case .group(let n) = root[activeIndex] else { return false }
        return n > 0
    }

    /// Position to draw: inside a group it leans slightly toward the end being over-scrolled (a rubber band).
    var displayPosition: Double {
        guard inGroup else { return position }
        return position + max(-1, min(1, overscroll / Self.exitThreshold)) * 0.18
    }

    // MARK: Transitions

    /// Enters the active group. Returns false when the active face is not a (non-empty) group.
    @discardableResult
    mutating func enter() -> Bool {
        guard canEnter else { return false }
        rootPosition = DialRotation.snapTarget(position: position)
        group = activeIndex
        position = 0
        overscroll = 0
        return true
    }

    /// Leaves the group, landing on the group's own face. Returns false at the root.
    @discardableResult
    mutating func back() -> Bool {
        guard group != nil else { return false }
        group = nil
        position = rootPosition
        overscroll = 0
        return true
    }

    /// Applies a scroll delta (in faces). At the root the carousel wraps; inside a group it stops at the
    /// ends and, once pushed far enough past one, leaves the group.
    mutating func scroll(by delta: Double) -> ScrollOutcome {
        guard group != nil else { position += delta; return .moved }
        let last = Double(max(0, count - 1))
        let raw = position + delta
        let excess = raw < 0 ? raw : (raw > last ? raw - last : 0)
        position = min(last, max(0, raw))
        guard excess != 0 else { overscroll = 0; return .moved }
        overscroll = (overscroll != 0 && (overscroll < 0) == (excess < 0)) ? overscroll + excess : excess
        if abs(overscroll) >= Self.exitThreshold {
            back()
            return .exitedGroup
        }
        return .moved
    }

    /// Settles on the nearest face and drops any over-scroll.
    mutating func snap() {
        overscroll = 0
        if group == nil {
            position = DialRotation.snapTarget(position: position)
        } else {
            position = min(Double(max(0, count - 1)), max(0, position.rounded(.toNearestOrAwayFromZero)))
        }
    }

    /// Where the carousel should animate to in order to put `face` under the pointer (by the shortest way at the root).
    func target(forFace face: Int) -> Double {
        guard group != nil else {
            return DialRotation.snapTarget(position: position)
                + Double(DialRotation.shortestDelta(toFace: face, fromPosition: position, count: max(1, count)))
        }
        return Double(min(max(0, face), max(0, count - 1)))
    }

    mutating func set(position newPosition: Double) { position = newPosition }

    /// The tree changed (hot reload). Keeps the position when the root still has the same number of faces and
    /// the open group still exists; otherwise starts over from the first face.
    mutating func reload(root newRoot: [Shape]) {
        let sameRoot = newRoot.count == root.count
        var stillValid = true
        if let g = group {
            if g < newRoot.count, case .group(let n) = newRoot[g], n > 0 { position = min(position, Double(n - 1)) }
            else { stillValid = false }
        }
        root = newRoot
        overscroll = 0
        if !sameRoot { group = nil; position = 0; rootPosition = 0; return }
        if !stillValid { group = nil; position = rootPosition }
    }
}
