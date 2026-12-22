import XCTest

final class NavigatorTests: XCTestCase {
    func testStartsAtTheFirstFaceAndWraps() {
        var nav = DialNavigator(count: 4)
        XCTAssertEqual(nav.activeIndex, 0)
        nav.scroll(by: -1)
        XCTAssertEqual(nav.activeIndex, 3)
        nav.scroll(by: 2)
        XCTAssertEqual(nav.activeIndex, 1)
    }

    func testSnapSettlesOnTheNearestFace() {
        var nav = DialNavigator(count: 5)
        nav.scroll(by: 1.6); nav.snap()
        XCTAssertEqual(nav.position, 2)
    }

    func testTargetTakesTheShortestWay() {
        var nav = DialNavigator(count: 6)
        XCTAssertEqual(nav.target(forFace: 5), -1)
        nav.set(position: 7)
        XCTAssertEqual(nav.target(forFace: 2), 8)
    }

    func testReloadKeepsThePositionOnlyWithTheSameCount() {
        var nav = DialNavigator(count: 4)
        nav.set(position: 2)
        nav.reload(count: 4)
        XCTAssertEqual(nav.position, 2)
        nav.reload(count: 5)
        XCTAssertEqual(nav.position, 0)
    }

    func testEmptyDialDoesNotCrash() {
        XCTAssertEqual(DialNavigator(count: 0).activeIndex, 0)
    }
}
