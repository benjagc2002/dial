import XCTest

final class PluginTests: XCTestCase {
    private func parse(_ s: String) -> Result<PluginOutput, PluginParseError> { PluginOutput.parse(Data(s.utf8)) }

    // MARK: Output

    func testFullOutput() throws {
        let out = try parse("""
        {"value":"3","caption":"PRs","ring":0.4,"icon":"arrow.triangle.pull","color":"#a78bfa","alert":true,
         "detail":[{"label":"Waiting","value":"2 days"}],"open":"https://github.com/pulls",
         "adjust":{"value":25,"min":5,"max":90,"step":5,"unit":"min"}}
        """).get()
        XCTAssertEqual(out.value, "3")
        XCTAssertEqual(out.ring, 0.4)
        XCTAssertEqual(out.colorHex, 0xA78BFA)
        XCTAssertTrue(out.alert)
        XCTAssertEqual(out.detail, [DetailRow(label: "Waiting", value: "2 days")])
        XCTAssertEqual(out.adjust?.step, 5)
        XCTAssertEqual(out.adjust?.unit, "min")
        let face = out.face(id: "plugin:github-prs", fallbackName: "Github Prs")
        XCTAssertEqual(face.icon, "arrow.triangle.pull")
        XCTAssertEqual(face.caption, "PRs")
        XCTAssertEqual(face.action, .url("https://github.com/pulls"))
        XCTAssertTrue(face.alert)
    }

    func testOnlyValueIsRequiredAndNumbersBecomeText() throws {
        let out = try parse(#"{"value":3}"#).get()
        XCTAssertEqual(out.value, "3")
        XCTAssertFalse(out.alert)
        XCTAssertNil(out.ring)
        let face = out.face(id: "plugin:x", fallbackName: "X")
        XCTAssertEqual(face.icon, "puzzlepiece.extension")
        XCTAssertEqual(face.caption, "X")
        XCTAssertEqual(try parse(#"{"value":7.5}"#).get().value, "7.5")
        XCTAssertEqual(parse(#"{"caption":"x"}"#), .failure(.missingValue))
    }

    func testRingIsClampedAndBadColourIgnored() throws {
        XCTAssertEqual(try parse(#"{"value":"1","ring":4}"#).get().ring, 1)
        XCTAssertEqual(try parse(#"{"value":"1","ring":-2}"#).get().ring, 0)
        XCTAssertNil(try parse(#"{"value":"1","color":"red"}"#).get().colorHex)
    }

    func testBadOutputIsReportedNotCrashed() {
        XCTAssertEqual(parse(""), .failure(.empty))
        XCTAssertEqual(parse("  \n"), .failure(.empty))
        XCTAssertEqual(parse("hello"), .failure(.notJSON))
        XCTAssertEqual(parse("[1,2]"), .failure(.notObject))
        XCTAssertEqual(parse("{"), .failure(.notJSON))
    }

    func testChattyScriptFallsBackToLastObjectLine() throws {
        let out = try parse("fetching…\nok\n{\"value\":\"9\"}\n").get()
        XCTAssertEqual(out.value, "9")
    }

    func testBadAdjustIsDropped() throws {
        XCTAssertNil(try parse(#"{"value":"1","adjust":{"value":5,"min":10,"max":1,"step":1}}"#).get().adjust)
        XCTAssertNil(try parse(#"{"value":"1","adjust":{"value":5,"min":0,"max":10,"step":0}}"#).get().adjust)
        XCTAssertNil(try parse(#"{"value":"1","adjust":{"value":5}}"#).get().adjust)
    }

    func testDetailRowsWithoutLabelAreSkipped() throws {
        let out = try parse(#"{"value":"1","detail":[{"value":"x"},{"label":"A","value":"1"},{"label":"B"}]}"#).get()
        XCTAssertEqual(out.detail, [DetailRow(label: "A", value: "1"), DetailRow(label: "B", value: "")])
    }

    // MARK: File names

    func testIconImageIsParsedAndResolved() throws {
        let dir = URL(fileURLWithPath: "/tmp/dial-faces", isDirectory: true)
        let out = try parse(#"{"value":"1","icon":"star","iconImage":"mark.pdf"}"#).get()
        XCTAssertEqual(out.iconImage, "mark.pdf")
        let face = out.face(id: "plugin:x", fallbackName: "X", facesDirectory: dir)
        XCTAssertEqual(face.iconImage, "/tmp/dial-faces/mark.pdf")
        XCTAssertEqual(face.icon, "star")   // the symbol stays as the fallback
        XCTAssertNil(try parse(#"{"value":"1"}"#).get().face(id: "plugin:x", fallbackName: "X").iconImage)
        XCTAssertNil(try parse(#"{"value":"1","iconImage":"  "}"#).get().iconImage)
    }

    func testIconImagePathResolution() {
        let dir = URL(fileURLWithPath: "/home/u/.config/dial/faces", isDirectory: true)
        XCTAssertEqual(IconImagePath.resolve("a.png", relativeTo: dir), "/home/u/.config/dial/faces/a.png")
        XCTAssertEqual(IconImagePath.resolve("sub/a.PDF", relativeTo: dir), "/home/u/.config/dial/faces/sub/a.PDF")
        XCTAssertEqual(IconImagePath.resolve("../a.png", relativeTo: dir), "/home/u/.config/dial/a.png")
        XCTAssertEqual(IconImagePath.resolve("/opt/icons/a.png", relativeTo: dir), "/opt/icons/a.png")
        XCTAssertEqual(IconImagePath.resolve("~/a.png", relativeTo: dir), NSHomeDirectory() + "/a.png")
        XCTAssertNil(IconImagePath.resolve("a.jpg", relativeTo: dir))
        XCTAssertNil(IconImagePath.resolve("a", relativeTo: dir))
        XCTAssertNil(IconImagePath.resolve("", relativeTo: dir))
        XCTAssertNil(IconImagePath.resolve(nil, relativeTo: dir))
        XCTAssertNil(IconImagePath.resolve("a.png", relativeTo: nil))
        XCTAssertEqual(IconImagePath.resolve("/x/a.png", relativeTo: nil), "/x/a.png")
    }

    func testIntervals() {
        XCTAssertEqual(PluginFile.parseInterval("10s"), 10)
        XCTAssertEqual(PluginFile.parseInterval("5m"), 300)
        XCTAssertEqual(PluginFile.parseInterval("1h"), 3600)
        XCTAssertEqual(PluginFile.parseInterval("2d"), 172_800)
        XCTAssertEqual(PluginFile.parseInterval("0.5s"), 1)   // floor of 1 s
        XCTAssertNil(PluginFile.parseInterval("m"))
        XCTAssertNil(PluginFile.parseInterval("5x"))
        XCTAssertNil(PluginFile.parseInterval("sh"))
        XCTAssertNil(PluginFile.parseInterval("0s"))
    }

    func testFileNames() {
        XCTAssertEqual(PluginFile.parse(fileName: "github-prs.5m.sh"),
                       PluginFile(id: "github-prs", interval: 300, fileName: "github-prs.5m.sh"))
        XCTAssertEqual(PluginFile.parse(fileName: "weather.1h.py")?.interval, 3600)
        XCTAssertEqual(PluginFile.parse(fileName: "ci.sh")?.interval, 60)          // no interval → default
        XCTAssertEqual(PluginFile.parse(fileName: "ci.sh")?.id, "ci")
        XCTAssertNil(PluginFile.parse(fileName: ".DS_Store"))
        XCTAssertNil(PluginFile.parse(fileName: "README"))                           // no extension
        XCTAssertNil(PluginFile.parse(fileName: ".hidden.5m.sh"))
        XCTAssertNil(PluginFile.parse(fileName: "_disabled.5m.sh"))
    }
}
