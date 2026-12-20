import XCTest

final class BuiltinTests: XCTestCase {
    func testActionParsing() {
        XCTAssertEqual(FaceAction.parse("https://github.com/pulls"), .url("https://github.com/pulls"))
        XCTAssertEqual(FaceAction.parse("github.com/pulls"), .url("https://github.com/pulls"))
        XCTAssertEqual(FaceAction.parse("x-apple.systempreferences:com.apple.Battery-Settings.extension"),
                       .url("x-apple.systempreferences:com.apple.Battery-Settings.extension"))
        XCTAssertEqual(FaceAction.parse("shortcut://Start%20Focus"), .shortcut("Start Focus"))
        XCTAssertEqual(FaceAction.parse("cmd:open -a 'Activity Monitor'"), .command("open -a 'Activity Monitor'"))
        XCTAssertEqual(FaceAction.parse("dial://refresh"), .dial("refresh"))
        XCTAssertEqual(FaceAction.parse("dial://focus/stop"), .dial("focus/stop"))
        XCTAssertNil(FaceAction.parse(nil))
        XCTAssertNil(FaceAction.parse("   "))
        XCTAssertNil(FaceAction.parse("cmd:"))
        XCTAssertNil(FaceAction.parse("shortcut://"))
    }

    func testActionLabels() {
        let f = FaceData(id: "x", name: "X", icon: "circle", colorHex: 0, value: "1", action: .shortcut("Go"))
        XCTAssertEqual(f.buttonLabel, "Run Go")
        var g = f; g.actionLabel = "Start"
        XCTAssertEqual(g.buttonLabel, "Start")
        g.action = nil
        XCTAssertNil(g.buttonLabel)
    }

    func testJoinURLFinder() {
        XCTAssertEqual(BuiltinMath.joinURL(in: [nil, "Room 4", "Join https://meet.google.com/abc-defg-hij now"]),
                       "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(BuiltinMath.joinURL(in: ["https://acme.zoom.us/j/123?pwd=x"]), "https://acme.zoom.us/j/123?pwd=x")
        XCTAssertEqual(BuiltinMath.joinURL(in: ["https://teams.microsoft.com/l/meetup-join/abc"]),
                       "https://teams.microsoft.com/l/meetup-join/abc")
        XCTAssertNil(BuiltinMath.joinURL(in: ["https://example.com/agenda", nil]))
        XCTAssertNil(BuiltinMath.joinURL(in: ["https://notzoom.us/x"]))     // host must match exactly or by subdomain
        XCTAssertEqual(BuiltinMath.serviceName(forJoinURL: "https://meet.google.com/x"), "Meet")
        XCTAssertEqual(BuiltinMath.serviceName(forJoinURL: "https://acme.zoom.us/j/1"), "Zoom")
    }

    func testMeetingRing() {
        XCTAssertEqual(BuiltinMath.meetingRing(secondsUntil: 0), 1)
        XCTAssertEqual(BuiltinMath.meetingRing(secondsUntil: 1800), 0.5, accuracy: 1e-9)
        XCTAssertEqual(BuiltinMath.meetingRing(secondsUntil: 7200), 0)
    }

    func testCountdownFormats() {
        XCTAssertEqual(Fmt.countdown(0), "now")
        XCTAssertEqual(Fmt.countdown(12 * 60 + 5), "12 min")
        XCTAssertEqual(Fmt.countdown(3 * 3600 + 10), "3 h")
        XCTAssertEqual(Fmt.countdownShort(12 * 60), "12m")
        XCTAssertEqual(Fmt.countdownShort(90_000), "1d")
        XCTAssertEqual(Fmt.clock(18 * 60 + 12), "18:12")
        XCTAssertEqual(Fmt.clock(0), "00:00")
        XCTAssertEqual(Fmt.clock(59.2), "01:00")                           // rounds up: never shows 00:00 early
        XCTAssertEqual(Fmt.minutes(40), "40 min")
        XCTAssertEqual(Fmt.minutes(125), "2 h 5 min")
        XCTAssertEqual(Fmt.bytes(412_000_000_000), "412 GB")
        XCTAssertEqual(Fmt.truncated("A very long track title", to: 10), "A very lo…")
    }

    func testFocusRemaining() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(BuiltinMath.remaining(until: now.addingTimeInterval(90), now: now), 90)
        XCTAssertEqual(BuiltinMath.remaining(until: now.addingTimeInterval(-5), now: now), 0)
    }

    func testNowPlayingParsing() {
        let line = "Music\tplaying\tSong A\tArtist B\t30.5\t200\n"
        let np = BuiltinMath.parseNowPlaying(line)
        XCTAssertEqual(np?.title, "Song A")
        XCTAssertEqual(np?.artist, "Artist B")
        XCTAssertEqual(np?.progress ?? 0, 30.5 / 200, accuracy: 1e-9)
        XCTAssertEqual(np?.isPlaying, true)
        XCTAssertEqual(BuiltinMath.parseNowPlaying("Music\tpaused\tT\tA\t1,5\t0")?.progress, nil)
        XCTAssertNil(BuiltinMath.parseNowPlaying(""))
        XCTAssertNil(BuiltinMath.parseNowPlaying("Music\tdancing\tT\tA\t1\t2"))
    }

    func testMusicAnswerWithAndWithoutAPlayer() {
        let both = BuiltinMath.parseMusic("45\tMusic\tplaying\tSong A\tArtist B\t10\t100\n")
        XCTAssertEqual(both.volume, 45)
        XCTAssertEqual(both.nowPlaying?.title, "Song A")
        let none = BuiltinMath.parseMusic("45\n")
        XCTAssertEqual(none.volume, 45)
        XCTAssertNil(none.nowPlaying)
        let junk = BuiltinMath.parseMusic("")
        XCTAssertNil(junk.volume)
        XCTAssertNil(junk.nowPlaying)
    }

    func testSystemNumbers() {
        XCTAssertEqual(BuiltinMath.cpuLoad(busyDelta: 30, totalDelta: 120), 0.25)
        XCTAssertEqual(BuiltinMath.cpuLoad(busyDelta: 5, totalDelta: 0), 0)
        XCTAssertEqual(BuiltinMath.memoryPressure(active: 2, wired: 1, compressed: 1, total: 8), 0.5)
        XCTAssertTrue(BuiltinMath.batteryIsLow(percent: 18, charging: false))
        XCTAssertFalse(BuiltinMath.batteryIsLow(percent: 18, charging: true))
        XCTAssertEqual(BuiltinMath.batteryTime(minutes: 40), "40 min")
        XCTAssertNil(BuiltinMath.batteryTime(minutes: -1))
        XCTAssertTrue(BuiltinMath.diskIsLow(free: 5, total: 100))
        XCTAssertFalse(BuiltinMath.diskIsLow(free: 50, total: 100))
    }

    func testCatalogIDs() {
        XCTAssertEqual(FaceCatalog.builtins.map(\.id), ["focus", "meeting", "music", "battery", "cpu", "memory", "disk"])
        XCTAssertEqual(Set(FaceCatalog.builtins.map(\.colorHex)).count, 7)
        XCTAssertEqual(FaceCatalog.prettify("github-prs"), "Github Prs")
    }
}
