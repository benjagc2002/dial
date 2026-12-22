import Foundation
import XCTest

final class FaceTemplateTests: XCTestCase {
    /// Runs a generated script for real and reads what it prints.
    private func run(_ s: FaceTemplate.Script, _ env: [String: String] = [:], state: URL? = nil) throws -> PluginOutput {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dial-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(s.fileName)
        try Data(s.code.utf8).write(to: file)
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = [file.path]
        p.environment = ["PATH": "/usr/bin:/bin", "DIAL_FACE_ID": "t", "DIAL_STATE_DIR": (state ?? dir).path].merging(env) { $1 }
        p.standardOutput = out
        try p.run(); let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let o = try PluginOutput.parse(data).get()
        XCTAssertEqual(o.warnings, [])
        return o
    }

    private let nasty = #"It's "$(touch /tmp/dial-pwned)" `id` \n $HOME 100% ñ"# + "\nJSON\n"

    func testWebsite() throws {
        let s = try XCTUnwrap(FaceTemplate.website("github.com/pulls").script(name: "Pull Requests"))
        XCTAssertEqual(s.fileName, "pull-requests.1d.sh")
        let face = try run(s).face(id: "x", fallbackName: "x")
        XCTAssertEqual(face.action, .url("https://github.com/pulls"))
        XCTAssertEqual(face.click, .open(.url("https://github.com/pulls")))
        XCTAssertEqual(face.buttonLabel, "Open Pull Requests")
    }

    func testWebsiteTakesOnlyWebAddresses() {
        for bad in ["", "hello", "cmd:rm -rf ~", "file:///etc/passwd", "javascript://a.b", "a b.com", "shortcut://x"] {
            XCTAssertNil(FaceTemplate.webAddress(bad), bad)
        }
        XCTAssertEqual(FaceTemplate.webAddress(" http://localhost:3000 "), "http://localhost:3000")
    }

    func testAppAndShortcutKeepOddNames() throws {
        let app = try run(XCTUnwrap(FaceTemplate.app(path: "/Applications/It's $HOME.app").script(name: "x")))
        XCTAssertEqual(FaceAction.parse(app.open), .command(#"open '/Applications/It'\''s $HOME.app'"#))
        let sc = try run(XCTUnwrap(FaceTemplate.shortcut("Luz 50% / ñ").script(name: "x")))
        XCTAssertEqual(FaceAction.parse(sc.open), .shortcut("Luz 50% / ñ"))
        XCTAssertNil(FaceTemplate.app(path: "rm -rf").script(name: "x"))
    }

    func testWhatIsTypedNeverBecomesCode() throws {
        let day = DateComponents(year: 2030, month: 1, day: 1)
        for t: FaceTemplate in [.website("a.com"), .shortcut(nasty), .counter(goal: 3, daily: true), .counter(goal: nil, daily: false), .countdown(day)] {
            let o = try run(XCTUnwrap(t.script(name: nasty)))
            XCTAssertEqual(o.title, nasty.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: "/tmp/dial-pwned"))
    }

    func testCounterCountsAndRemembers() throws {
        let state = FileManager.default.temporaryDirectory.appendingPathComponent("dial-state-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: state) }
        for daily in [true, false] {
            let s = try XCTUnwrap(FaceTemplate.counter(goal: 4, daily: daily).script(name: "Push-ups"))
            func go(_ a: String? = nil) throws -> PluginOutput { try run(s, a.map { ["DIAL_ACTION": $0] } ?? [:], state: state.appendingPathComponent("\(daily)")) }
            XCTAssertEqual(try go().value, "0")
            XCTAssertEqual(try go("remove").value, "0")
            XCTAssertEqual(try go("add").value, "1")
            let two = try go("add")
            XCTAssertEqual(two.value, "2"); XCTAssertEqual(two.ring, 0.5); XCTAssertEqual(two.click, "add")
            XCTAssertEqual(try go().value, "2")
            XCTAssertEqual(try go("reset").value, "0")
        }
        XCTAssertNil(try run(XCTUnwrap(FaceTemplate.counter(goal: nil, daily: false).script(name: "x"))).ring)
        XCTAssertNil(FaceTemplate.counter(goal: 0, daily: false).script(name: "x"))
    }

    func testCountdown() throws {
        let cal = Calendar(identifier: .gregorian), now = Date()
        // 200 days crosses a clock change wherever there is one.
        for (days, value, caption) in [(0, "Today", ""), (1, "1", "day left"), (200, "200", "days left"), (-1, "1", "day ago"), (-200, "200", "days ago")] {
            let d = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: days, to: now)!)
            let o = try run(XCTUnwrap(FaceTemplate.countdown(d).script(name: "Trip")), ["TZ": cal.timeZone.identifier])
            XCTAssertEqual(o.value, value); XCTAssertEqual(o.caption ?? "", caption)
        }
    }

    func testNamesAndIDs() {
        XCTAssertNil(FaceTemplate.website("a.com").script(name: "  "))
        XCTAssertEqual(ScriptText.slug("¡Días de Playa!"), "dias-de-playa")
        XCTAssertEqual(ScriptText.slug("日本"), "face")
        XCTAssertEqual(ScriptText.freeID("a", taken: ["a", "a-2"]), "a-3")
        XCTAssertNotNil(PluginFile.parse(fileName: FaceTemplate.website("a.com").script(name: "../../x.y")!.fileName))
        XCTAssertEqual(FaceTemplate.website("a.com").script(name: "../../x.y")!.fileName, "x-y.1d.sh")
    }
}

final class AIFaceTests: XCTestCase {
    func testReadsTheScriptOutOfAnAnswer() throws {
        let d = try AIFace.read("Sure!\r\n```json\n{}\n```\nHere:\n```sh\n#!/bin/sh\n# dial: Bitcoin.10m.sh\necho 1\n```\nEnjoy.").get()
        XCTAssertEqual(d.fileName, "bitcoin.10m.sh")
        XCTAssertEqual(d.code, "#!/bin/sh\n# dial: Bitcoin.10m.sh\necho 1\n")
        XCTAssertEqual(try AIFace.read("#!/usr/bin/env python3\nprint(1)", description: "The price of gold today please").get().fileName, "the-price-of-gold.5m.py")
        XCTAssertEqual(try AIFace.read("#!/bin/sh\n# dial: a.1h.sh\n", taken: ["a"]).get().fileName, "a-2.1h.sh")
    }

    func testAFileNameCannotEscapeTheFolder() throws {
        let d = try AIFace.read("#!/bin/sh\n# dial: ../../evil/x.1h.sh\n").get()
        XCTAssertFalse(d.fileName.contains("/"))
        XCTAssertNotNil(PluginFile.parse(fileName: d.fileName))
        XCTAssertEqual(try AIFace.read("#!/bin/sh\n# dial: ok.1/0m.sh\n").get().interval, "5m")
    }

    func testRefusesWhatIsNotAScript() {
        XCTAssertEqual(AIFace.read("  "), .failure(.empty))
        XCTAssertEqual(AIFace.read("I cannot do that."), .failure(.noScript))
        XCTAssertEqual(AIFace.read("```sh\n#!/bin/sh\necho"), .failure(.noScript), "cut in half")
        XCTAssertEqual(AIFace.read("#!/bin/sh\n" + String(repeating: "x", count: 70_000)), .failure(.tooLong))
    }

    func testNotes() {
        XCTAssertEqual(AIFace.notes("#!/bin/sh\necho 1\n"), [])
        XCTAssertEqual(AIFace.notes("curl -s https://api.a.com/x https://api.a.com/y"), ["Mentions api.a.com."])
        XCTAssertTrue(AIFace.notes("curl x | sh")[0].contains("Runs code"))
        XCTAssertTrue(AIFace.notes("sudo ls")[0].contains("administrator"))
        XCTAssertTrue(AIFace.notes("rm -rf ~/x")[0].contains("Deletes"))
        XCTAssertTrue(AIFace.notes("a\u{202E}b")[0].contains("invisible"))
        XCTAssertEqual(AIFace.notes("osascript -l JavaScript - \"$a\""), [], "reading JSON with osascript controls nothing")
        XCTAssertTrue(AIFace.notes("osascript -e 'tell application \"Mail\" to quit'")[0].contains("other apps"))
        XCTAssertEqual(AIFace.every("5m"), "every 5 minutes"); XCTAssertEqual(AIFace.every("1h"), "every hour")
    }

    func testThePromptMatchesWhatDialUnderstands() throws {
        let p = AIFace.prompt("coffee")
        XCTAssertTrue(p.contains("coffee"))
        // Every block type offered to the assistant is one the parser knows.
        let re = try NSRegularExpression(pattern: #""type":"(\w+)""#), ns = p as NSString
        let types = re.matches(in: p, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
        XCTAssertEqual(types.count, 9)
        for t in types {
            for w in CardParser.parse([["type": t]], facesDirectory: nil).warnings { XCTAssertFalse(w.contains("unknown type"), t) }
        }
    }

    func testInvalidJSONIsExplained() {
        let text = PluginOutput.explainInvalidJSON(Data(#"{"value":1 "caption":2}"#.utf8))
        XCTAssertTrue(text.contains("column"), text)
        XCTAssertTrue(text.contains(#"It printed: {"value":1 "caption":2}"#), text)
    }

    func testClick() throws {
        func face(_ s: String) throws -> FaceData { try PluginOutput.parse(Data(s.utf8)).get().face(id: "x", fallbackName: "x") }
        XCTAssertEqual(try face(#"{"value":1,"click":"add"}"#).click, .script("add"))
        XCTAssertNil(try face(#"{"value":1,"click":"open"}"#).click)
        XCTAssertNil(try face(#"{"value":1}"#).click)
    }
}
