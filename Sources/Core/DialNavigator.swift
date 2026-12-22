import Foundation

/// Where the carousel stands. The dial has one level: groups open in the panel, not on the arc.
/// Pure value type, driven by the controller.
struct DialNavigator: Equatable, Sendable {
    private(set) var count: Int
    /// Continuous, unbounded face index (it wraps).
    private(set) var position: Double

    init(count: Int) { self.count = count; position = 0 }

    /// Index of the face under the pointer.
    var activeIndex: Int { DialRotation.nearestFace(position: position, count: max(1, count)) }

    mutating func scroll(by delta: Double) { position += delta }
    mutating func snap() { position = DialRotation.snapTarget(position: position) }
    mutating func set(position newPosition: Double) { position = newPosition }

    /// Where the carousel should animate to in order to put `face` under the pointer, by the shortest way.
    func target(forFace face: Int) -> Double {
        DialRotation.snapTarget(position: position)
            + Double(DialRotation.shortestDelta(toFace: face, fromPosition: position, count: max(1, count)))
    }

    /// The config changed (hot reload): keeps the position when the number of faces is the same.
    mutating func reload(count newCount: Int) {
        if newCount != count { position = 0 }
        count = newCount
    }
}
