import XCTest

final class DialFeedbackTests: XCTestCase {
    func testProximity() {
        XCTAssertEqual(DialFeedback.proximity(offset: 0), 1)
        XCTAssertEqual(DialFeedback.proximity(offset: 0.25), 0.75, accuracy: 1e-9)
        XCTAssertEqual(DialFeedback.proximity(offset: -3), 0)
    }

    func testPulseCurve() {
        XCTAssertEqual(DialFeedback.pulseScale(progress: 0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(DialFeedback.pulseScale(progress: 1), 1.25, accuracy: 1e-9)
        XCTAssertEqual(DialFeedback.pulseOpacity(progress: 0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(DialFeedback.pulseOpacity(progress: 0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(DialFeedback.pulseOpacity(progress: 3), 0, accuracy: 1e-9)
    }

    func testBreathingRangeAndPeriod() {
        var lo = 2.0, hi = -1.0
        for i in 0..<320 {
            let v = DialFeedback.breathingOpacity(at: Double(i) * 0.005, reduceMotion: false)
            lo = min(lo, v); hi = max(hi, v)
        }
        XCTAssertEqual(lo, 0.55, accuracy: 0.002)
        XCTAssertEqual(hi, 1.0, accuracy: 0.002)
        XCTAssertEqual(DialFeedback.breathingOpacity(at: 0.3, reduceMotion: false),
                       DialFeedback.breathingOpacity(at: 0.3 + 1.6, reduceMotion: false), accuracy: 1e-9)
    }

    func testZeroedKeepsNonDigits() {
        XCTAssertEqual(DialFeedback.zeroed("76%"), "00%")
        XCTAssertEqual(DialFeedback.zeroed("18:12"), "00:00")
        XCTAssertEqual(DialFeedback.zeroed("3/6"), "0/0")
        XCTAssertEqual(DialFeedback.zeroed("—"), "—")
    }

    func testFocusWindow() {
        XCTAssertTrue(DialFeedback.isFocused(offset: 0))
        XCTAssertTrue(DialFeedback.isFocused(offset: -0.29))
        XCTAssertFalse(DialFeedback.isFocused(offset: 0.31))
    }

    func testCrossedDetent() {
        XCTAssertEqual(DialRotation.crossedDetent(from: 0.7, to: 1.2), 1)
        XCTAssertEqual(DialRotation.crossedDetent(from: 1.1, to: 0.9), 1)
        XCTAssertEqual(DialRotation.crossedDetent(from: 0.1, to: -0.1), 0)
        XCTAssertEqual(DialRotation.crossedDetent(from: 0.2, to: 0.9), nil)
        XCTAssertEqual(DialRotation.crossedDetent(from: 0.5, to: 2.2), 2)
    }

    func testReduceMotionSwitch() {
        let on = MotionPolicy(reduceMotion: true)
        XCTAssertFalse(on.pulseEnabled)
        XCTAssertFalse(on.breathingEnabled)
        XCTAssertFalse(on.numberRollEnabled)
        XCTAssertFalse(on.ringFillAnimated)
        XCTAssertTrue(on.snapIsInstant)
        XCTAssertNil(on.snapAnimation)
        XCTAssertNil(on.hoverAnimation)
        XCTAssertNil(on.pressAnimation)
        XCTAssertEqual(DialFeedback.breathingOpacity(at: 0, reduceMotion: true), 1)

        let off = MotionPolicy(reduceMotion: false)
        XCTAssertTrue(off.pulseEnabled && off.breathingEnabled && off.numberRollEnabled && off.ringFillAnimated)
        XCTAssertFalse(off.snapIsInstant)
        XCTAssertNotNil(off.snapAnimation)
    }

    func testPulseSuppressedUnderReduceMotion() {
        XCTAssertNil(PulseEvent.next(after: nil, faceID: "focus", policy: MotionPolicy(reduceMotion: true)))
        let off = MotionPolicy(reduceMotion: false)
        let first = PulseEvent.next(after: nil, faceID: "focus", policy: off)
        XCTAssertEqual(first, PulseEvent(token: 1, faceID: "focus"))
        XCTAssertEqual(PulseEvent.next(after: first, faceID: "music", policy: off), PulseEvent(token: 2, faceID: "music"))
    }
}
