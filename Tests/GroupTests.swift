import XCTest

final class GroupTests: XCTestCase {
    private let spec = GroupSpec(name: "System", icon: "square.grid.2x2", colorHex: nil,
                                 faces: ["battery", "cpu", "memory", "disk"])

    private func face(_ id: String, value: String = "10%", alert: Bool = false) -> FaceData {
        FaceData(id: id, name: id.capitalized, icon: "circle", colorHex: 0x123456, value: value, alert: alert)
    }

    func testQuietGroupShowsChildCount() {
        let g = GroupSummary.make(spec, children: (0..<4).map { face("f\($0)") })
        XCTAssertEqual(g.value, "4")
        XCTAssertEqual(g.caption, "System ›")
        XCTAssertFalse(g.alert)
        XCTAssertEqual(g.group?.segments, [.normal, .normal, .normal, .normal])
        XCTAssertEqual(g.colorHex, FaceColors.group)
        XCTAssertTrue(g.isGroup)
    }

    func testOneAlertTurnsTheGroupAlertAndNamesIt() {
        let g = GroupSummary.make(spec, children: [face("a"), face("b"), face("c"), face("d", alert: true)])
        XCTAssertEqual(g.value, "1 alert")
        XCTAssertTrue(g.alert)
        XCTAssertEqual(g.group?.segments, [.normal, .normal, .normal, .alert])
    }

    func testSeveralAlertsArePlural() {
        let g = GroupSummary.make(spec, children: [face("a", alert: true), face("b", alert: true), face("c")])
        XCTAssertEqual(g.value, "2 alerts")
    }

    func testMissingChildIsGreySegmentNotAnAlert() {
        let g = GroupSummary.make(spec, children: [face("a"), face("b", value: "—")])
        XCTAssertEqual(g.group?.segments, [.normal, .unavailable])
        XCTAssertFalse(g.alert)
        XCTAssertEqual(g.value, "2")
    }

    func testGroupColourAndDetail() {
        var s = spec; s.colorHex = 0xA78BFA
        let g = GroupSummary.make(s, children: [face("a", value: "9")])
        XCTAssertEqual(g.colorHex, 0xA78BFA)
        XCTAssertEqual(g.detail, [DetailRow(label: "A", value: "9")])
    }

    func testTreeResolvesLeavesGroupsAndPlaceholders() {
        let tree = DialTree(nodes: [.face("focus"), .face("plugin:ci"), .group(spec)])
        let data: [String: FaceData] = ["cpu": face("cpu", alert: true)]
        let root = tree.rootFaces(data: data)
        XCTAssertEqual(root.count, 3)
        XCTAssertEqual(root[0].name, "Focus")                       // built-in placeholder
        XCTAssertEqual(root[1].name, "Ci")                           // plugin placeholder
        XCTAssertEqual(root[2].value, "1 alert")                     // group sees the child's alert
        XCTAssertEqual(tree.groupFaces(at: 2, data: data).count, 4)
        XCTAssertTrue(tree.groupFaces(at: 0, data: data).isEmpty)
        XCTAssertEqual(tree.shapes, [.leaf, .leaf, .group(children: 4)])
    }

    func testUnknownIDExplainsItself() {
        let f = FaceCatalog.placeholder(id: "nonsense")
        XCTAssertEqual(f.value, "—")
        XCTAssertTrue(f.error?.contains("Unknown face") == true)
        XCTAssertTrue(f.error?.contains("plugin:<name>") == true)
    }
}
