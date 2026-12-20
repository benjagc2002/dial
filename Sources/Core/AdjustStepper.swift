import Foundation

/// Pure maths of the ⌥ + scroll knob: scroll distance → whole steps, stepping with clamping, tick positions.
enum AdjustStepper {
    /// Scroll units that move the knob by one step.
    static let preciseUnitsPerStep = 24.0
    static let wheelUnitsPerStep = 1.0

    /// Converts a scroll event into whole steps. `remainder` carries the fraction between events so slow
    /// trackpad scrolling still advances. Fingers moving up (negative deltaY with natural scrolling) increase.
    static func steps(scrollDeltaY: Double, precise: Bool, remainder: Double) -> (steps: Int, remainder: Double) {
        let total = remainder - scrollDeltaY / (precise ? preciseUnitsPerStep : wheelUnitsPerStep)
        let whole = total.rounded(.towardZero)
        return (Int(whole), total - whole)
    }

    /// Snaps `value` onto the grid `min + k * step`, clamped to `min...max`.
    static func snapped(_ value: Double, min lo: Double, max hi: Double, step: Double) -> Double {
        let clamped = Swift.min(hi, Swift.max(lo, value))
        if clamped >= hi { return hi }   // max stays reachable even when it is not on the grid
        let k = ((clamped - lo) / step).rounded()
        return Swift.min(hi, Swift.max(lo, lo + k * step))
    }

    /// The value after moving `steps` detents from `spec.value`.
    static func apply(_ spec: AdjustSpec, steps: Int) -> Double {
        snapped(spec.value + Double(steps) * spec.step, min: spec.min, max: spec.max, step: spec.step)
    }

    /// 0...1 position of `value` along the scale.
    static func fraction(value: Double, spec: AdjustSpec) -> Double {
        Swift.min(1, Swift.max(0, (value - spec.min) / (spec.max - spec.min)))
    }

    /// Number of ticks drawn around the arc (one per step, capped so a fine scale stays legible).
    static func tickCount(_ spec: AdjustSpec, cap: Int = 37) -> Int {
        Swift.min(cap, Int(((spec.max - spec.min) / spec.step).rounded()) + 1)
    }

    /// "40" or "7.5": integers without a trailing ".0".
    static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
    }

    /// "5 min per step".
    static func stepLabel(_ spec: AdjustSpec) -> String {
        let unit = spec.unit.isEmpty ? "" : " \(spec.unit)"
        return "\(format(spec.step))\(unit) per step"
    }
}
