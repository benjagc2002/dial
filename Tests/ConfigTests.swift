import XCTest

final class ConfigTests: XCTestCase {
    private func parse(_ json: String) -> Result<DialConfig, ConfigError> { DialConfig.parse(Data(json.utf8)) }

    func testDefaultConfigParsesIntoFacesAndOneGroup() throws {
        let c = try parse(DialConfig.defaultJSON).get()
        XCTAssertEqual(c.nodes.count, 2)
        XCTAssertEqual(c.nodes[0], .face("focus"))
        guard case .group(let g) = c.nodes[1] else { return XCTFail("expected a group") }
        XCTAssertEqual(g.name, "System")
        XCTAssertEqual(g.icon, "square.grid.2x2")
        XCTAssertEqual(g.faces, ["battery", "cpu", "memory", "disk"])
        XCTAssertTrue(c.warnings.isEmpty)
    }

    func testDefaultConfigOnlyNamesKnownBuiltins() throws {
        let c = try parse(DialConfig.defaultJSON).get()
        for id in c.allFaceIDs { XCTAssertTrue(FaceCatalog.isBuiltin(id), id) }
        // These two make macOS ask for permission: only the welcome window turns them on.
        XCTAssertFalse(c.allFaceIDs.contains("music") || c.allFaceIDs.contains("meeting"))
    }

    func testPluginsAndGroupColour() throws {
        let c = try parse(##"{"faces":[{"group":"Work","icon":"folder","color":"#a78bfa","faces":["plugin:github-prs","plugin:ci"]}]}"##).get()
        guard case .group(let g) = c.nodes[0] else { return XCTFail() }
        XCTAssertEqual(g.colorHex, 0xA78BFA)
        XCTAssertEqual(c.allFaceIDs, ["plugin:github-prs", "plugin:ci"])
        XCTAssertEqual(FaceCatalog.pluginID("plugin:ci"), "ci")
    }

    func testMissingIconGetsAFolder() throws {
        let c = try parse(#"{"faces":[{"group":"X","faces":["cpu"]}]}"#).get()
        guard case .group(let g) = c.nodes[0] else { return XCTFail() }
        XCTAssertEqual(g.icon, "folder")
    }

    func testNestedGroupsAreDroppedWithAWarning() throws {
        let c = try parse(#"{"faces":[{"group":"A","faces":["cpu",{"group":"B","faces":["disk"]}]}]}"#).get()
        guard case .group(let g) = c.nodes[0] else { return XCTFail() }
        XCTAssertEqual(g.faces, ["cpu"])
        XCTAssertEqual(c.warnings.count, 1)
        XCTAssertTrue(c.warnings[0].contains("nesting"))
    }

    func testEmptyGroupIsSkippedAndEmptyConfigFails() throws {
        let c = try parse(#"{"faces":["focus",{"group":"E","faces":[]}]}"#).get()
        XCTAssertEqual(c.nodes, [.face("focus")])
        XCTAssertEqual(c.warnings.count, 1)
        XCTAssertEqual(parse(#"{"faces":[]}"#), .failure(.noFaces))
        XCTAssertEqual(parse(#"{"faces":[{"group":"E","faces":[]}]}"#), .failure(.noFaces))
    }

    func testBrokenInputFailsWithoutCrashing() {
        XCTAssertEqual(parse("not json"), .failure(.notJSON))
        XCTAssertEqual(parse("[1,2]"), .failure(.notJSON))
        XCTAssertEqual(parse("{}"), .failure(.missingFaces))
        XCTAssertEqual(DialConfig.parse(Data()), .failure(.notJSON))
    }

    func testCrowdedRootWarns() throws {
        let ids = (1...8).map { "\"plugin:p\($0)\"" }.joined(separator: ",")
        let c = try parse("{\"faces\":[\(ids)]}").get()
        XCTAssertEqual(c.nodes.count, 8)
        XCTAssertEqual(c.warnings.count, 1)
        XCTAssertTrue(c.warnings[0].contains("group"))
    }

    func testAllFaceIDsDeduplicates() throws {
        let c = try parse(#"{"faces":["cpu",{"group":"G","faces":["cpu","disk"]}]}"#).get()
        XCTAssertEqual(c.allFaceIDs, ["cpu", "disk"])
    }

    func testHexColours() {
        XCTAssertEqual(HexColor.parse("#FF9F43"), 0xFF9F43)
        XCTAssertEqual(HexColor.parse("ff9f43"), 0xFF9F43)
        XCTAssertNil(HexColor.parse("#fff"))
        XCTAssertNil(HexColor.parse("orange"))
    }
}
