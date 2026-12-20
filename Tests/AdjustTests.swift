import XCTest

final class AdjustTests: XCTestCase {
    private let focus = AdjustSpec(value: 25, min: 5, max: 90, step: 5, unit: "min")!

    func testSpecValidation() {
        XCTAssertNil(AdjustSpec(value: 1, min: 0, max: 0, step: 1))
        XCTAssertNil(AdjustSpec(value: 1, min: 0, max: 10, step: 0))
        XCTAssertNil(AdjustSpec(value: 1, min: 0, max: 10, step: -1))
        XCTAssertNil(AdjustSpec(value: .nan, min: 0, max: 10, step: 1))
        XCTAssertEqual(AdjustSpec(value: 99, min: 5, max: 90, step: 5)?.value, 90)   // clamped
        XCTAssertEqual(AdjustSpec(value: 27, min: 5, max: 90, step: 5)?.value, 25)   // snapped to the grid
    }

    func testStepping() {
        XCTAssertEqual(AdjustStepper.apply(focus, steps: 1), 30)
        XCTAssertEqual(AdjustStepper.apply(focus, steps: -2), 15)
        XCTAssertEqual(AdjustStepper.apply(focus, steps: 0), 25)
        XCTAssertEqual(AdjustStepper.apply(focus, steps: 100), 90)    // clamps at max
        XCTAssertEqual(AdjustStepper.apply(focus, steps: -100), 5)    // clamps at min
    }

    func testSteppingKeepsTheGridWhenMinIsNotAMultiple() {
        let s = AdjustSpec(value: 3, min: 3, max: 20, step: 4)!
        XCTAssertEqual(AdjustStepper.apply(s, steps: 1), 7)
        XCTAssertEqual(AdjustStepper.apply(s, steps: 4), 19)
        XCTAssertEqual(AdjustStepper.apply(s, steps: 5), 20)          // the last partial step lands on max
    }

    func testScrollToStepsAccumulatesTheRemainder() {
        // Fingers up (negative deltaY) raises the value; 24 units = one step on a trackpad.
        var r = AdjustStepper.steps(scrollDeltaY: -24, precise: true, remainder: 0)
        XCTAssertEqual(r.steps, 1)
        r = AdjustStepper.steps(scrollDeltaY: 24, precise: true, remainder: 0)
        XCTAssertEqual(r.steps, -1)
        // Slow scrolling: three small events add up to one step instead of being lost.
        var carry = 0.0, total = 0
        for _ in 0..<3 {
            let s = AdjustStepper.steps(scrollDeltaY: -10, precise: true, remainder: carry)
            total += s.steps; carry = s.remainder
        }
        XCTAssertEqual(total, 1)
        XCTAssertEqual(carry, 30.0 / 24.0 - 1, accuracy: 1e-9)
        XCTAssertEqual(AdjustStepper.steps(scrollDeltaY: -2, precise: false, remainder: 0).steps, 2)  // wheel: 1 unit/step
    }

    func testFractionTicksAndLabels() {
        XCTAssertEqual(AdjustStepper.fraction(value: 5, spec: focus), 0)
        XCTAssertEqual(AdjustStepper.fraction(value: 90, spec: focus), 1)
        XCTAssertEqual(AdjustStepper.fraction(value: 47.5, spec: focus), 0.5, accuracy: 1e-9)
        XCTAssertEqual(AdjustStepper.tickCount(focus), 18)            // 5, 10, …, 90
        XCTAssertEqual(AdjustStepper.tickCount(AdjustSpec(value: 0, min: 0, max: 1000, step: 1)!), 37)   // capped
        XCTAssertEqual(AdjustStepper.format(40), "40")
        XCTAssertEqual(AdjustStepper.format(7.5), "7.5")
        XCTAssertEqual(AdjustStepper.stepLabel(focus), "5 min per step")
    }

    func testFocusAdjustRangeMatchesTheDesign() {
        let spec = BuiltinMath.focusAdjust(minutes: 25)
        XCTAssertEqual(spec?.min, 5)
        XCTAssertEqual(spec?.max, 90)
        XCTAssertEqual(spec?.step, 5)
    }
}
