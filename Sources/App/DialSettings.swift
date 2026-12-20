import Foundation

/// The few preferences that live in UserDefaults (everything else is in `dial.json`).
struct DialSettings {
    var defaults: UserDefaults = .standard

    /// 0 (top) ... 1 (bottom) of the main screen.
    var verticalPosition: Double {
        get {
            guard defaults.object(forKey: "verticalPosition") != nil else { return 0.5 }
            return min(1, max(0, defaults.double(forKey: "verticalPosition")))
        }
        nonmutating set { defaults.set(min(1, max(0, newValue)), forKey: "verticalPosition") }
    }

    var focusMinutes: Double {
        get {
            let v = defaults.double(forKey: "focusMinutes")
            return v >= BuiltinMath.focusRange.min ? min(v, BuiltinMath.focusRange.max) : BuiltinMath.focusDefaultMinutes
        }
        nonmutating set { defaults.set(newValue, forKey: "focusMinutes") }
    }
}
