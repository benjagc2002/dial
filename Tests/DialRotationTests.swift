import XCTest

final class DialRotationTests: XCTestCase {
    func testNearestFace() {
        XCTAssertEqual(DialRotation.nearestFace(position: 0, count: 4), 0)
        XCTAssertEqual(DialRotation.nearestFace(position: 0.49, count: 4), 0)
        XCTAssertEqual(DialRotation.nearestFace(position: 0.51, count: 4), 1)
        XCTAssertEqual(DialRotation.nearestFace(position: 2.9, count: 4), 3)
    }

    func testNearestFaceWrapsForward() {
        XCTAssertEqual(DialRotation.nearestFace(position: 4, count: 4), 0)
        XCTAssertEqual(DialRotation.nearestFace(position: 5.4, count: 4), 1)
        XCTAssertEqual(DialRotation.nearestFace(position: 11.6, count: 4), 0)
    }

    func testNearestFaceNegativePositions() {
        XCTAssertEqual(DialRotation.nearestFace(position: -1, count: 4), 3)
        XCTAssertEqual(DialRotation.nearestFace(position: -0.4, count: 4), 0)
        XCTAssertEqual(DialRotation.nearestFace(position: -0.6, count: 4), 3)
        XCTAssertEqual(DialRotation.nearestFace(position: -2.2, count: 4), 2)
        XCTAssertEqual(DialRotation.nearestFace(position: -4, count: 4), 0)
        XCTAssertEqual(DialRotation.nearestFace(position: -5.1, count: 4), 3)
    }

    func testSnapTarget() {
        XCTAssertEqual(DialRotation.snapTarget(position: 2.4), 2)
        XCTAssertEqual(DialRotation.snapTarget(position: 2.6), 3)
        XCTAssertEqual(DialRotation.snapTarget(position: -0.6), -1)
        XCTAssertEqual(DialRotation.snapTarget(position: -1.4), -1)
    }

    func testDetentsCrossedForward() {
        XCTAssertEqual(DialRotation.detentsCrossed(from: 0.2, to: 0.9), 0)
        XCTAssertEqual(DialRotation.detentsCrossed(from: 0.2, to: 1.1), 1)
        XCTAssertEqual(DialRotation.detentsCrossed(from: 0.2, to: 2.1), 2)
        XCTAssertEqual(DialRotation.detentsCrossed(from: 0.9, to: 1.0), 1)
    }

    func testDetentsCrossedBackwardAndNegative() {
        XCTAssertEqual(DialRotation.detentsCrossed(from: 1.1, to: 0.9), 1)
        XCTAssertEqual(DialRotation.detentsCrossed(from: 0.1, to: -0.1), 1)   // crosses 0
        XCTAssertEqual(DialRotation.detentsCrossed(from: -0.2, to: -1.3), 1)  // crosses -1
        XCTAssertEqual(DialRotation.detentsCrossed(from: -0.2, to: -2.3), 2)
        XCTAssertEqual(DialRotation.detentsCrossed(from: 3.5, to: 3.5), 0)
    }

    func testSlotOffsetsAtRest() {
        // Active face at 0, others at +1, +2 → wrapped to -2? No: range is [-1.5, 2.5): +2 stays, 3 → -1.
        XCTAssertEqual(DialRotation.slotOffset(face: 0, position: 0, count: 4), 0, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.slotOffset(face: 1, position: 0, count: 4), 1, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.slotOffset(face: 2, position: 0, count: 4), 2, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.slotOffset(face: 3, position: 0, count: 4), -1, accuracy: 1e-9)
    }

    func testSlotOffsetsFollowPositionAcrossWrap() {
        XCTAssertEqual(DialRotation.slotOffset(face: 0, position: 3, count: 4), 1, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.slotOffset(face: 3, position: 3, count: 4), 0, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.slotOffset(face: 2, position: -1, count: 4), -1, accuracy: 1e-9)  // 2 - (-1) = 3 → -1
        XCTAssertEqual(DialRotation.slotOffset(face: 1, position: 13, count: 4), 0, accuracy: 1e-9)
        for p in stride(from: -9.0, through: 9.0, by: 0.37) {
            for f in 0..<4 {
                let d = DialRotation.slotOffset(face: f, position: p, count: 4)
                XCTAssertGreaterThanOrEqual(d, -1.5 - 1e-9)
                XCTAssertLessThan(d, 2.5 + 1e-9)
            }
        }
    }

    func testVisibility() {
        for d in [-1.0, -0.5, 0, 0.7, 1, 1.5, 2] {
            XCTAssertEqual(DialRotation.visibility(offset: d, count: 4), 1, accuracy: 1e-9, "offset \(d)")
        }
        XCTAssertEqual(DialRotation.visibility(offset: -1.25, count: 4), 0.5, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.visibility(offset: -1.5, count: 4), 0, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.visibility(offset: 2.25, count: 4), 0.5, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.visibility(offset: 2.5, count: 4), 0, accuracy: 1e-9)
    }

    func testShortestDelta() {
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 1, fromPosition: 0, count: 4), 1)
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 3, fromPosition: 0, count: 4), -1)
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 2, fromPosition: 0, count: 4), -2)
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 0, fromPosition: 3, count: 4), 1)
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 0, fromPosition: 0.2, count: 4), 0)
        XCTAssertEqual(DialRotation.shortestDelta(toFace: 3, fromPosition: -5, count: 4), 0)   // -5 ≡ face 3
    }

    func testScrollDeltaDirectionAndScale() {
        // Fingers moving up (negative deltaY) advance the carousel.
        XCTAssertGreaterThan(DialRotation.positionDelta(scrollDeltaY: -10, precise: true), 0)
        XCTAssertLessThan(DialRotation.positionDelta(scrollDeltaY: 10, precise: true), 0)
        XCTAssertEqual(DialRotation.positionDelta(scrollDeltaY: -70, precise: true), 1, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.positionDelta(scrollDeltaY: -3, precise: false), 1, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.positionDelta(scrollDeltaY: 0, precise: true), 0)
    }

    func testStepAndVisibleSlotsScaleWithCount() {
        XCTAssertEqual(DialRotation.stepDegrees(count: 4), 40)
        XCTAssertEqual(DialRotation.stepDegrees(count: 6), 28)
        XCTAssertEqual(DialRotation.stepDegrees(count: 9), 26)
        XCTAssertEqual(DialRotation.visibleSlots(count: 4), 4)
        XCTAssertEqual(DialRotation.visibleSlots(count: 12), 7)
        XCTAssertEqual(DialRotation.lowestOffset(count: 4), -1.5)
        XCTAssertEqual(DialRotation.lowestOffset(count: 5), -2.5)
        XCTAssertEqual(DialRotation.lowestOffset(count: 7), -3.5)
    }

    func testSixFacesAllFitOnTheArc() {
        // Every face of a 6-ring is visible at rest and stays within the semicircle (±90°).
        let step = DialRotation.stepDegrees(count: 6)
        for f in 0..<6 {
            let d = DialRotation.slotOffset(face: f, position: 0, count: 6)
            XCTAssertEqual(DialRotation.visibility(offset: d, count: 6), 1, accuracy: 1e-9, "face \(f)")
            XCTAssertLessThanOrEqual(abs(d * step), 90)
        }
    }

    func testRingBiggerThanWindowHidesTheRest() {
        // 9 faces, 7 drawn: two faces sit in the hidden part of the wrap.
        let hidden = (0..<9).filter { DialRotation.visibility(offset: DialRotation.slotOffset(face: $0, position: 0, count: 9), count: 9) == 0 }
        XCTAssertEqual(hidden.count, 2)
    }

    func testGroupOffsetsDoNotWrap() {
        XCTAssertEqual(DialRotation.groupSlotOffset(face: 3, position: 0), 3)
        XCTAssertEqual(DialRotation.groupSlotOffset(face: 0, position: 2), -2)
        XCTAssertEqual(DialRotation.groupVisibility(offset: 0), 1)
        XCTAssertEqual(DialRotation.groupVisibility(offset: 2), 1)
        XCTAssertEqual(DialRotation.groupVisibility(offset: 2.25), 0.5, accuracy: 1e-9)
        XCTAssertEqual(DialRotation.groupVisibility(offset: -1.5), 0, accuracy: 1e-9)
    }

    func testLayoutFacePointAndHitTest() {
        let edge = DialMetrics.edgePoint
        let active = DialLayout.facePoint(offset: 0, edge: edge)
        XCTAssertEqual(active.x, edge.x - DialMetrics.faceRadius, accuracy: 1e-9)
        XCTAssertEqual(active.y, edge.y, accuracy: 1e-9)
        XCTAssertLessThan(DialLayout.facePoint(offset: -1, edge: edge).y, edge.y)   // above
        XCTAssertGreaterThan(DialLayout.facePoint(offset: 1, edge: edge).y, edge.y) // below

        let slots = (0..<4).map { f -> (offset: Double, visibility: Double) in
            let d = DialRotation.slotOffset(face: f, position: 0, count: 4)
            return (d, DialRotation.visibility(offset: d, count: 4))
        }
        XCTAssertEqual(DialLayout.faceIndex(at: active, slots: slots, step: 40), 0)
        let below = DialLayout.facePoint(offset: 1, edge: edge)
        XCTAssertEqual(DialLayout.faceIndex(at: below, slots: slots, step: 40), 1)
        XCTAssertNil(DialLayout.faceIndex(at: CGPoint(x: 2, y: 2), slots: slots, step: 40))
    }

    func testChevronSitsAboveTheFaces() {
        let edge = DialMetrics.edgePoint
        let chevron = DialLayout.chevronPoint(edge: edge)
        XCTAssertLessThan(chevron.y, edge.y)
        XCTAssertTrue(DialLayout.hitsChevron(chevron, edge: edge))
        XCTAssertFalse(DialLayout.hitsChevron(DialLayout.facePoint(offset: 0, edge: edge), edge: edge))
    }
}
