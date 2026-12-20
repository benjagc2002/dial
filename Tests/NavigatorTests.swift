import XCTest

final class NavigatorTests: XCTestCase {
    /// focus, meeting, music, System(4 children)
    private func makeNav() -> DialNavigator {
        DialNavigator(root: [.leaf, .leaf, .leaf, .group(children: 4)])
    }

    private func nav(onGroup: Bool) -> DialNavigator {
        var n = makeNav()
        if onGroup { _ = n.scroll(by: 3); n.snap() }
        return n
    }

    func testStartsAtRootFirstFace() {
        let n = makeNav()
        XCTAssertFalse(n.inGroup)
        XCTAssertEqual(n.count, 4)
        XCTAssertEqual(n.activeIndex, 0)
        XCTAssertFalse(n.canEnter)
    }

    func testCannotEnterALeaf() {
        var n = makeNav()
        XCTAssertFalse(n.enter())
        XCTAssertFalse(n.inGroup)
    }

    func testEnterShowsTheChildrenAndBackReturnsToTheGroupFace() {
        var n = nav(onGroup: true)
        XCTAssertEqual(n.activeIndex, 3)
        XCTAssertTrue(n.canEnter)
        XCTAssertTrue(n.enter())
        XCTAssertTrue(n.inGroup)
        XCTAssertEqual(n.count, 4)
        XCTAssertEqual(n.position, 0)
        XCTAssertFalse(n.canEnter)                 // no nesting
        XCTAssertFalse(n.enter())
        XCTAssertTrue(n.back())
        XCTAssertFalse(n.inGroup)
        XCTAssertEqual(n.activeIndex, 3)
        XCTAssertEqual(n.position, 3)
        XCTAssertFalse(n.back())                   // already at the root
    }

    func testRootWrapsInsideAGroupItDoesNot() {
        var n = makeNav()
        _ = n.scroll(by: 4); n.snap()
        XCTAssertEqual(n.activeIndex, 0)            // wrapped
        _ = n.scroll(by: -1); n.snap()
        XCTAssertEqual(n.activeIndex, 3)

        XCTAssertTrue(n.enter())
        _ = n.scroll(by: 2); n.snap()
        XCTAssertEqual(n.activeIndex, 2)
        _ = n.scroll(by: 1.4); n.snap()
        XCTAssertEqual(n.activeIndex, 3)            // clamped at the last child, no wrap to 0
        XCTAssertTrue(n.inGroup)
    }

    func testScrollingPastTheLastChildLeavesTheGroup() {
        var n = nav(onGroup: true)
        XCTAssertTrue(n.enter())
        _ = n.scroll(by: 3); n.snap()               // on the last child
        XCTAssertEqual(n.scroll(by: 0.5), .moved)    // pushing, not far enough yet
        XCTAssertTrue(n.inGroup)
        XCTAssertEqual(n.scroll(by: 0.5), .exitedGroup)
        XCTAssertFalse(n.inGroup)
        XCTAssertEqual(n.activeIndex, 3)            // back on the group's own face
    }

    func testScrollingPastTheFirstChildLeavesTheGroup() {
        var n = nav(onGroup: true)
        XCTAssertTrue(n.enter())
        XCTAssertEqual(n.scroll(by: -0.5), .moved)
        XCTAssertEqual(n.scroll(by: -0.4), .exitedGroup)
        XCTAssertFalse(n.inGroup)
    }

    func testReversingCancelsTheOverscroll() {
        var n = nav(onGroup: true)
        XCTAssertTrue(n.enter())
        XCTAssertEqual(n.scroll(by: -0.6), .moved)
        XCTAssertEqual(n.scroll(by: 0.3), .moved)    // back inside: the push is forgotten
        XCTAssertEqual(n.overscroll, 0)
        XCTAssertEqual(n.scroll(by: -0.3), .moved)   // starts again from zero
        XCTAssertTrue(n.inGroup)
    }

    func testDisplayPositionLeansOnlyWhileOverscrolling() {
        var n = nav(onGroup: true)
        XCTAssertTrue(n.enter())
        XCTAssertEqual(n.displayPosition, 0)
        _ = n.scroll(by: -0.4)
        XCTAssertLessThan(n.displayPosition, 0)
        XCTAssertGreaterThan(n.displayPosition, -0.2)
        n.snap()
        XCTAssertEqual(n.displayPosition, 0)
    }

    func testTargetForClickedFace() {
        var n = makeNav()
        XCTAssertEqual(n.target(forFace: 1), 1)
        XCTAssertEqual(n.target(forFace: 3), -1)     // shortest way round the ring
        _ = n.scroll(by: 3); n.snap(); n.enter()
        XCTAssertEqual(n.target(forFace: 2), 2)
        XCTAssertEqual(n.target(forFace: 9), 3)      // clamped
    }

    func testEmptyGroupCannotBeEntered() {
        var n = DialNavigator(root: [.group(children: 0)])
        XCTAssertFalse(n.enter())
    }

    func testReloadKeepsPositionWhenShapeAllows() {
        var n = nav(onGroup: true)
        n.enter(); _ = n.scroll(by: 3); n.snap()
        n.reload(root: [.leaf, .leaf, .leaf, .group(children: 2)])   // group shrank
        XCTAssertTrue(n.inGroup)
        XCTAssertEqual(n.position, 1)
        n.reload(root: [.leaf, .leaf, .leaf, .leaf])                 // group removed
        XCTAssertFalse(n.inGroup)
        n.reload(root: [.leaf, .leaf])                               // different size: start over
        XCTAssertEqual(n.position, 0)
        XCTAssertEqual(n.count, 2)
    }
}
