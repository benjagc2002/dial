import Foundation

/// Pure math for the rotating face carousel. `position` is a continuous, unbounded face index:
/// integer values mean a face is exactly active (pointing straight left).
///
/// At most `maxVisible` faces are drawn at once; with more faces than that the extra ones wait behind the
/// wrap gap and rotate in as the dial turns.
enum DialRotation {
    /// Scroll units (points) that rotate the dial by one face.
    static let preciseUnitsPerFace = 70.0
    static let wheelUnitsPerFace = 3.0
    static let maxVisible = 7

    /// Face-index delta for a scroll event. Fingers moving up (negative deltaY with natural scrolling)
    /// move the faces up, i.e. advance the index.
    static func positionDelta(scrollDeltaY: Double, precise: Bool) -> Double {
        -scrollDeltaY / (precise ? preciseUnitsPerFace : wheelUnitsPerFace)
    }

    /// How many faces are drawn at once for a ring of `count` faces.
    static func visibleSlots(count: Int) -> Int { max(1, min(count, maxVisible)) }

    /// Angular step between neighbouring faces: wide for a few faces, tighter as the ring fills up
    /// (so six or seven faces still fit on the semicircle).
    static func stepDegrees(count: Int) -> Double {
        switch count {
        case ..<6: return 40
        case 6: return 24
        default: return 22
        }
    }

    /// Lower bound of the slot range faces occupy: -1.5 for 4 slots, -2.5 for 5…6, -3.5 for 7.
    static func lowestOffset(count: Int) -> Double { -Double((visibleSlots(count: count) - 1) / 2) - 0.5 }

    /// Face index (0..<count) the carousel would snap to. Wraps in both directions; halves round away from zero.
    static func nearestFace(position: Double, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let n = Int(position.rounded(.toNearestOrAwayFromZero))
        return ((n % count) + count) % count
    }

    /// The integer position the carousel snaps to.
    static func snapTarget(position: Double) -> Double {
        position.rounded(.toNearestOrAwayFromZero)
    }

    /// Number of detents (integer positions) passed when moving from `from` to `to`.
    static func detentsCrossed(from: Double, to: Double) -> Int {
        abs(Int(to.rounded(.down)) - Int(from.rounded(.down)))
    }

    /// The integer position passed last when moving `from` → `to` (the detent that fires the haptic and pulse), or nil.
    static func crossedDetent(from: Double, to: Double) -> Double? {
        let a = from.rounded(.down), b = to.rounded(.down)
        guard a != b else { return nil }
        return to > from ? b : a
    }

    /// Signed slot offset of `face` relative to the active slot, wrapped into `[lowest, lowest + count)`.
    /// 0 = active, -1 = one slot above, +1 = one below.
    static func slotOffset(face: Int, position: Double, count: Int) -> Double {
        guard count > 0 else { return 0 }
        let lo = lowestOffset(count: count)
        let raw = Double(face) - position
        let period = Double(count)
        return raw - period * ((raw - lo) / period).rounded(.down)
    }

    /// Opacity of a face at a slot offset: full inside the visible window, fading over half a slot at each end
    /// (and staying hidden through the part of the wrap that is not drawn).
    static func visibility(offset: Double, count: Int) -> Double {
        let lo = lowestOffset(count: count)
        let hi = lo + Double(visibleSlots(count: count))   // exclusive upper bound of the drawn window
        if offset < lo + 0.5 { return max(0, min(1, (offset - lo) / 0.5)) }
        if offset > hi - 0.5 { return max(0, min(1, (hi - offset) / 0.5)) }
        return 1
    }

    /// Shortest signed index distance (in faces) from the nearest-snapped face to `face`.
    static func shortestDelta(toFace face: Int, fromPosition position: Double, count: Int) -> Int {
        let current = nearestFace(position: position, count: count)
        var d = (face - current) % count
        if d < 0 { d += count }
        if d >= (count + 1) / 2 { d -= count }   // for count 4: 0,1 stay; 2 → -2; 3 → -1
        return d
    }

    // MARK: Inside a group (no wrapping)

    /// Slot offset of a child inside a group: plain distance from the position, no wrap.
    static func groupSlotOffset(face: Int, position: Double) -> Double { Double(face) - position }

    /// Children are drawn between one slot above and two below the pointer (the back chevron owns the top).
    static func groupVisibility(offset: Double) -> Double {
        if offset < -1 { return max(0, min(1, (offset + 1.5) / 0.5)) }
        if offset > 2 { return max(0, min(1, (2.5 - offset) / 0.5)) }
        return 1
    }
}
