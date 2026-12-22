import XCTest

final class MusicTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private func song(_ player: MusicPlayer = .spotify, playing: Bool = true) -> NowPlaying {
        NowPlaying(player: player, isPlaying: playing, title: "Song", artist: "Band", album: "LP", position: 100, duration: 200,
                   volume: 40, shuffle: false, repeating: false, sampledAt: t0)
    }

    func testParsesSpotifyMillisecondsAndCommaDecimals() {
        let raw = ["paused", "A · B, C", "Band", "LP", "150,18", "191076", "43", "false", "true"].joined(separator: MusicScript.separator)
        let n = MusicScript.parse(raw + "\n", player: .spotify, now: t0)
        XCTAssertEqual(n?.title, "A · B, C")
        XCTAssertEqual(n?.isPlaying, false)
        XCTAssertEqual(n?.position ?? 0, 150.18, accuracy: 0.001)
        XCTAssertEqual(n?.duration ?? 0, 191.076, accuracy: 0.001)
        XCTAssertEqual(n?.volume, 43)
        XCTAssertEqual(n?.repeating, true)
        XCTAssertNil(MusicScript.parse("stopped", player: .spotify, now: t0))
    }

    func testAppleMusicDurationIsSeconds() {
        let raw = ["playing", "S", "", "", "1", "191.5", "43", "true", "false"].joined(separator: MusicScript.separator)
        XCTAssertEqual(MusicScript.parse(raw, player: .appleMusic, now: t0)?.duration, 191.5)
    }

    func testPositionMovesOnlyWhilePlayingAndStopsAtTheEnd() {
        XCTAssertEqual(song().position(at: t0 + 10), 110)
        XCTAssertEqual(song(playing: false).position(at: t0 + 10), 100)
        XCTAssertEqual(song().position(at: t0 + 1_000), 200)
    }

    func testControlsShowTheirResultAtOnce() {
        let paused = song().applying(.playPause, now: t0 + 10)
        XCTAssertFalse(paused.isPlaying)
        XCTAssertEqual(paused.position(at: t0 + 60), 110)      // frozen where it was paused
        XCTAssertEqual(song().applying(.seek(500), now: t0).position, 200)
        XCTAssertEqual(song().applying(.volume(140), now: t0).volume, 100)
        XCTAssertEqual(song().applying(.next, now: t0), song())
    }

    func testPicksTheChosenPlayerThenWhoeverPlays() {
        let a = song(.spotify, playing: false), b = song(.appleMusic)
        XCTAssertEqual(MusicScript.pick([a, b], preferred: nil), b)
        XCTAssertEqual(MusicScript.pick([a, b], preferred: .spotify), a)
        XCTAssertEqual(MusicScript.pick([b], preferred: .spotify), b)
        XCTAssertNil(MusicScript.pick([], preferred: .spotify))
    }

    func testCommandsSpeakEachPlayersDialect() {
        XCTAssertEqual(MusicScript.command(.shuffle(true), player: .spotify), "tell application \"Spotify\" to set shuffling to true")
        XCTAssertEqual(MusicScript.command(.shuffle(true), player: .appleMusic), "tell application \"Music\" to set shuffle enabled to true")
        XCTAssertEqual(MusicScript.command(.repeating(false), player: .appleMusic), "tell application \"Music\" to set song repeat to off")
        XCTAssertNil(MusicScript.command(.use(.spotify), player: .spotify))
    }

    func testCoversOnlyFromSpotifyHosts() {
        func ok(_ s: String) -> Bool { MusicScript.isTrustedArtwork(URL(string: s)!) }
        XCTAssertTrue(ok("https://i.scdn.co/image/abc"))
        XCTAssertFalse(ok("http://i.scdn.co/image/abc"))
        XCTAssertFalse(ok("https://evilscdn.co/x"))
        XCTAssertFalse(ok("https://scdn.co.evil.com/x"))
        XCTAssertFalse(ok("file:///etc/passwd"))
    }

    func testAccentPicksTheVividColourAndSkipsGreyCovers() {
        let grey = [(r: Double, g: Double, b: Double)](repeating: (0.4, 0.4, 0.42), count: 90)
        XCTAssertNil(ArtworkColor.accent(rgb: grey))
        let c = ArtworkColor.accent(rgb: grey + Array(repeating: (r: 0.8, g: 0.1, b: 0.1), count: 30))!
        XCTAssertGreaterThan(c >> 16 & 0xFF, c & 0xFF)
        XCTAssertGreaterThan(c >> 16 & 0xFF, 200)
    }

    func testTrackTime() {
        XCTAssertEqual(Fmt.track(150.9), "2:30")
        XCTAssertEqual(Fmt.track(3_725), "1:02:05")
    }
}

final class PanelTests: XCTestCase {
    func testCardStaysLevelWithTheDialUnlessItWouldLeaveTheScreen() {
        func c(_ a: CGFloat, _ h: CGFloat) -> CGFloat { PanelLayout.cardCentre(anchor: a, cardHeight: h, windowHeight: 500, margin: 10) }
        XCTAssertEqual(c(250, 200), 250)
        XCTAssertEqual(c(60, 200), 110)
        XCTAssertEqual(c(480, 200), 390)
        XCTAssertEqual(c(60, 600), 250)
    }

    func testDetailPercentagesBecomeBars() {
        let a = DetailParser.split("82% left · resets in 1h")
        XCTAssertEqual(a.fraction, 0.82); XCTAssertEqual(a.main, "82% left"); XCTAssertEqual(a.note, "resets in 1h")
        XCTAssertNil(DetailParser.split("10 GB").fraction)
        XCTAssertNil(DetailParser.split("40 min").fraction)
        XCTAssertEqual(DetailParser.split("140%").fraction, 1)
    }
}
