import CoreGraphics
import Foundation
import SwiftUI

/// Pure maths behind the dial's visual feedback: rotation-driven emphasis, the detent pulse, the attention
/// "breathing" and the Reduce Motion switch. No AppKit, fully unit-tested.
enum DialFeedback {
    /// 1 when exactly at the pointer, 0 one detent (or more) away. Drives white-vs-tint and ring focus.
    static func proximity(offset: Double) -> Double { max(0, 1 - abs(offset)) }

    // MARK: Press

    static let pressedScale = 0.92

    // MARK: Detent pulse

    static let pulseDuration = 0.35
    static let pulseMaxGrowth = 0.25

    /// Ring scale at pulse progress 0...1 (1.0 → 1.25).
    static func pulseScale(progress: Double) -> Double { 1 + pulseMaxGrowth * min(1, max(0, progress)) }
    /// Ring opacity at pulse progress (1 → 0).
    static func pulseOpacity(progress: Double) -> Double { 1 - min(1, max(0, progress)) }

    // MARK: Attention breathing

    static let breathingPeriod = 1.6
    static let breathingRange: ClosedRange<Double> = 0.55...1.0

    /// Opacity of an attention dot at time `t`; a sine between 0.55 and 1.0 over 1.6 s, 1.0 with Reduce Motion.
    static func breathingOpacity(at t: TimeInterval, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 1 }
        let lo = breathingRange.lowerBound, hi = breathingRange.upperBound
        let s = 0.5 + 0.5 * sin(2 * .pi * t / breathingPeriod - .pi / 2)   // starts at the trough
        return lo + (hi - lo) * s
    }

    // MARK: Number roll

    /// The string a number rolls up from: every digit becomes 0 ("76%" → "00%", "12:30" → "00:00").
    static func zeroed(_ text: String) -> String {
        String(text.map { $0.isNumber && $0.isASCII ? "0" : $0 })
    }

    /// Is a face "focused" (its value rolls and its ring fills)? True a bit before the exact snap.
    static func isFocused(offset: Double) -> Bool { abs(offset) < 0.3 }
}

/// Reduce Motion switch: one place decides which animations exist.
struct MotionPolicy: Equatable, Sendable {
    var reduceMotion: Bool

    var pulseEnabled: Bool { !reduceMotion }
    var breathingEnabled: Bool { !reduceMotion }
    var numberRollEnabled: Bool { !reduceMotion }
    var ringFillAnimated: Bool { !reduceMotion }
    var snapIsInstant: Bool { reduceMotion }

    var snapAnimation: Animation? { reduceMotion ? nil : .interpolatingSpring(stiffness: 190, damping: 17) }
    var hoverAnimation: Animation? { reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.68) }
    var pressAnimation: Animation? { reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.55) }
    var levelAnimation: Animation? { reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.42, dampingFraction: 0.86) }
}

/// A request to replay the detent ring pulse; a new `token` retriggers it.
struct PulseEvent: Equatable {
    var token: Int
    var faceID: String

    /// The next event after `previous`, or nil when Reduce Motion suppresses pulses.
    static func next(after previous: PulseEvent?, faceID: String, policy: MotionPolicy) -> PulseEvent? {
        guard policy.pulseEnabled else { return nil }
        return PulseEvent(token: (previous?.token ?? 0) + 1, faceID: faceID)
    }
}
