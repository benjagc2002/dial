import AppKit
import XCTest

final class LayoutEditTests: XCTestCase {
    /// rows: 0 a · 1 [G] · 2 b · 3 c · 4 d
    private let nodes: [FaceNode] = [.face("a"), .group(GroupSpec(name: "G", icon: "folder", faces: ["b", "c"])), .face("d")]

    private func text(_ n: [FaceNode]) -> String {
        n.map { node in
            switch node {
            case .face(let id): id
            case .group(let g): "\(g.name)(\(g.faces.joined(separator: ",")))"
            }
        }.joined(separator: " ")
    }
    private func move(_ f: Int, _ t: Int) -> String { text(LayoutEdit.move(nodes, from: f, to: t)) }

    func testRowsAndIDs() {
        XCTAssertEqual(LayoutEdit.rows(nodes).count, 5)
        XCTAssertEqual(LayoutEdit.faceID(.init(node: 1, child: 1), in: nodes), "c")
        XCTAssertNil(LayoutEdit.faceID(.init(node: 1, child: nil), in: nodes))
    }

    func testMovingFaces() {
        XCTAssertEqual(move(4, 0), "d a G(b,c)")
        XCTAssertEqual(move(0, 5), "G(b,c) d a")
        XCTAssertEqual(move(0, 3), "G(b,a,c) d")        // dropped among the children: joins
        XCTAssertEqual(move(4, 2), "a G(d,b,c)")
        XCTAssertEqual(move(0, 4), "G(b,c) a d")        // right after the last child: stays at the root
        XCTAssertEqual(move(2, 4), "a G(c,b) d")        // …unless it was already in the group
        XCTAssertEqual(move(3, 2), "a G(c,b) d")
        XCTAssertEqual(move(3, 0), "c a G(b) d")
        XCTAssertEqual(move(2, 5), "a G(c) d b")
        XCTAssertEqual(move(2, 2), "a G(b,c) d")
        XCTAssertEqual(move(2, 3), "a G(b,c) d")
    }

    func testTurningAFaceOnAndOff() {
        XCTAssertEqual(text(LayoutEdit.set("m", on: true, in: nodes)), "a m G(b,c) d")
        XCTAssertEqual(text(LayoutEdit.set("c", on: true, in: nodes)), "a G(b,c) d")
        XCTAssertEqual(text(LayoutEdit.set("c", on: false, in: nodes)), "a G(b) d")
        XCTAssertEqual(text(LayoutEdit.set("zz", on: false, in: nodes)), "a G(b,c) d")
        XCTAssertEqual(text(LayoutEdit.set("m", on: true, in: [.face("a")])), "a m")
    }

    func testMovingAWholeGroupNeverNests() {
        XCTAssertEqual(move(1, 0), "G(b,c) a d")
        XCTAssertEqual(move(1, 5), "a d G(b,c)")
        XCTAssertEqual(move(1, 3), "a G(b,c) d")        // into itself
        let two = nodes + [.group(GroupSpec(name: "H", icon: "folder", faces: ["e", "f"]))]
        XCTAssertEqual(text(LayoutEdit.move(two, from: 1, to: 7)), "a d H(e,f) G(b,c)")
    }

    func testEmptyGroupTakesWhatIsDroppedUnderIt() {
        let n: [FaceNode] = [.face("a"), .group(GroupSpec(name: "G", icon: "folder", faces: [])), .face("d")]
        XCTAssertEqual(text(LayoutEdit.move(n, from: 0, to: 2)), "G(a) d")
    }

    /// No drop may lose or duplicate a face.
    func testEveryMoveKeepsEveryFace() {
        let n = nodes + [.group(GroupSpec(name: "H", icon: "folder", faces: ["e"])), .group(GroupSpec(name: "E", icon: "folder", faces: [])), .face("z")]
        let count = LayoutEdit.rows(n).count
        func ids(_ x: [FaceNode]) -> [String] { LayoutEdit.rows(x).compactMap { LayoutEdit.faceID($0, in: x) }.sorted() }
        for f in 0..<count { for t in 0...count {
            let out = LayoutEdit.move(n, from: f, to: t)
            XCTAssertEqual(ids(out), ids(n), "\(f)→\(t)")
            XCTAssertEqual(LayoutEdit.rows(out).count, count, "\(f)→\(t)")
        } }
    }

    func testRemoveAssignUngroup() {
        XCTAssertEqual(text(LayoutEdit.remove(.init(node: 1, child: 0), from: nodes)), "a G(c) d")
        XCTAssertEqual(text(LayoutEdit.remove(.init(node: 1, child: nil), from: nodes)), "a d")
        XCTAssertEqual(text(LayoutEdit.assign(.init(node: 0, child: nil), toGroup: 1, in: nodes)), "G(b,c,a) d")
        XCTAssertEqual(text(LayoutEdit.assign(.init(node: 1, child: 0), toGroup: nil, in: nodes)), "a G(c) b d")
        XCTAssertEqual(text(LayoutEdit.ungroup(1, in: nodes)), "a b c d")
        XCTAssertEqual(LayoutEdit.freeGroupName(nodes, base: "g"), "g 2")
    }
}

final class ConfigWriteTests: XCTestCase {
    func testRoundTripKeepsLooksSideAndUnknownKeys() throws {
        let json = ##"{"future":{"x":1},"side":"left","faces":[{"face":"cpu","name":"Chip","color":"#ff0000"},"focus",{"group":"W","icon":"folder","color":"#a78bfa","faces":[{"face":"plugin:a","iconImage":"icons/a.png"}]}]}"##
        let c = try DialConfig.parse(Data(json.utf8)).get()
        XCTAssertEqual(c.side, .left)
        XCTAssertEqual(c.styles["cpu"], FaceStyle(name: "Chip", colorHex: 0xFF0000))
        XCTAssertEqual(c.nodes[0], .face("cpu"))
        let out = c.json(updating: Data(json.utf8))
        XCTAssertEqual(try DialConfig.parse(out).get(), c)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: out) as? [String: Any])
        XCTAssertNotNil(root["future"])
    }

    func testAPlainFaceStaysAPlainString() throws {
        let c = try DialConfig.parse(Data(#"{"faces":["cpu"]}"#.utf8)).get()
        XCTAssertEqual((try JSONSerialization.jsonObject(with: c.json()) as? [String: Any])?["faces"] as? [String], ["cpu"])
    }

    func testEmptyGroupsSurviveOnlyForTheEditor() throws {
        let data = Data(#"{"faces":["cpu",{"group":"N","faces":[]}]}"#.utf8)
        XCTAssertEqual(try DialConfig.parse(data).get().nodes.count, 1)
        XCTAssertEqual(try DialConfig.parse(data, keepingEmptyGroups: true).get().nodes.count, 2)
    }

    func testStyleKeepsTheWarningYellow() {
        var f = FaceData(id: "battery", name: "Battery", icon: "x", colorHex: FaceColors.alert, value: "9%", alert: true)
        XCTAssertEqual(FaceStyle(colorHex: 0x112233).applied(to: f).colorHex, FaceColors.alert)
        f.alert = false; f.colorHex = 0x4ADE80
        XCTAssertEqual(FaceStyle(colorHex: 0x112233).applied(to: f).colorHex, 0x112233)
    }

    func testOfferedSymbolsExist() {
        for n in SymbolSet.names { XCTAssertNotNil(NSImage(systemSymbolName: n, accessibilityDescription: nil), n) }
        XCTAssertEqual(Set(SymbolSet.names).count, SymbolSet.names.count)
        for k in SymbolSet.words.keys { XCTAssertTrue(SymbolSet.names.contains(k), k) }
    }
}

final class CardTests: XCTestCase {
    private func card(_ json: String) -> (blocks: [CardBlock], warnings: [String]) {
        CardParser.parse(try! JSONSerialization.jsonObject(with: Data(json.utf8)), facesDirectory: URL(fileURLWithPath: "/faces"))
    }

    func testEveryBlockParses() {
        let c = card(##"""
        [{"type":"text","text":"Hi","style":"title"},{"type":"row","label":"A","value":3},{"type":"bar","label":"B","value":"0.4","note":"n"},
         {"type":"stats","items":[{"label":"x","value":1}]},{"type":"chart","values":[1,2,3],"style":"bars","range":["Mon","Sun"]},
         {"type":"list","items":["plain",{"title":"T","open":"github.com"}]},{"type":"image","path":"a.jpg","height":900},
         {"type":"buttons","items":[{"label":"Go","action":"go","primary":true}]},{"type":"toggle","label":"On","on":true,"action":"t"},
         {"type":"slider","label":"S","action":"s","value":5,"min":0,"max":10}]
        """##)
        XCTAssertEqual(c.warnings, [])
        XCTAssertEqual(c.blocks.count, 10)
        XCTAssertEqual(c.blocks[2], .bar(label: "B", fraction: 0.4, text: nil, note: "n"))
        XCTAssertEqual(c.blocks[6], .image(path: "/faces/a.jpg", height: 240))
        XCTAssertEqual(c.blocks[7], .buttons([.init(label: "Go", icon: nil, primary: true, action: .script("go"))]))
    }

    func testBadBlocksAreSkippedAndExplained() {
        let c = card(#"[{"type":"nope"},{"text":"x"},{"type":"chart","values":[1]},{"type":"image","path":"https://x.com/a.png"},{"type":"text","text":"ok"}]"#)
        XCTAssertEqual(c.blocks, [.text("ok", .body)])
        XCTAssertEqual(c.warnings.count, 4)
        XCTAssertTrue(c.warnings[0].contains("nope"))
        XCTAssertEqual(card(#"{"a":1}"#).warnings.count, 1)
    }

    func testLimits() {
        let many = "[" + Array(repeating: #"{"type":"text","text":"x"}"#, count: 40).joined(separator: ",") + "]"
        XCTAssertEqual(card(many).blocks.count, CardParser.maxBlocks)
    }

    func testPluginCarriesItsCard() throws {
        let out = try PluginOutput.parse(Data(#"{"value":1,"card":[{"type":"text","text":"x"},{"type":"?"}]}"#.utf8)).get()
        XCTAssertEqual(out.face(id: "plugin:a", fallbackName: "A").card, [.text("x", .body)])
        XCTAssertEqual(out.warnings.count, 1)
    }

    func testChartHeights() {
        XCTAssertEqual(ChartMath.heights([2, 4], style: .bars), [0.5, 1])
        XCTAssertEqual(ChartMath.heights([2, 4], style: .line), [0, 1])
        XCTAssertEqual(ChartMath.heights([0, 0], style: .bars), [0, 0])
        XCTAssertEqual(ChartMath.heights([3, 3], style: .line), [0.5, 0.5])
    }
}
