import Foundation

/// The two players Dial can drive.
enum MusicPlayer: String, CaseIterable, Equatable, Sendable {
    case spotify = "Spotify"
    case appleMusic = "Music"

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var displayName: String { self == .spotify ? "Spotify" : "Apple Music" }
    /// Posted by the player itself on every track or state change.
    var changeNotification: String {
        self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo"
    }
}

enum MusicCommand: Equatable, Sendable {
    case playPause, next, previous
    case seek(Double)
    case volume(Int)
    case shuffle(Bool)
    case repeating(Bool)
    /// Show and drive this player from now on (starting it if it is not running).
    case use(MusicPlayer)
}

/// One player's state at `sampledAt`.
struct NowPlaying: Equatable, Sendable {
    var player: MusicPlayer
    var isPlaying: Bool
    var title: String
    var artist: String
    var album: String
    /// Seconds at `sampledAt`; use `position(at:)` to draw.
    var position: Double
    var duration: Double
    /// The player's own volume, 0...100.
    var volume: Int
    var shuffle: Bool
    var repeating: Bool
    var sampledAt: Date
    /// Cover on disk, once it is available.
    var artworkPath: String?

    /// Position extrapolated from the last sample, so the bar moves every frame without asking the player.
    func position(at now: Date) -> Double {
        let p = isPlaying ? position + max(0, now.timeIntervalSince(sampledAt)) : position
        return duration > 0 ? min(duration, max(0, p)) : max(0, p)
    }

    func progress(at now: Date) -> Double? { duration > 0 ? position(at: now) / duration : nil }

    /// Same song (used to keep the cover while the rest refreshes).
    func isSameTrack(as other: NowPlaying) -> Bool {
        player == other.player && title == other.title && artist == other.artist && album == other.album
    }

    /// What the user should see right after pressing a control, before the player confirms it.
    func applying(_ command: MusicCommand, now: Date) -> NowPlaying {
        var out = self
        out.position = position(at: now); out.sampledAt = now
        switch command {
        case .playPause: out.isPlaying.toggle()
        case .seek(let s): out.position = duration > 0 ? min(duration, max(0, s)) : max(0, s)
        case .volume(let v): out.volume = min(100, max(0, v))
        case .shuffle(let on): out.shuffle = on
        case .repeating(let on): out.repeating = on
        case .next, .previous, .use: return self
        }
        return out
    }
}

/// What the music panel draws.
struct MusicState: Equatable, Sendable {
    var now: NowPlaying?
    /// Player the controls act on.
    var player: MusicPlayer?
    var installed: [MusicPlayer]
}

enum MusicScript {
    /// Fields are separated by the ASCII unit separator, which cannot appear in a song title.
    static let separator = "\u{1F}"

    /// Asks one *running* player for everything at once. Each player gets its own script: AppleScript refuses to
    /// compile a `tell` to an app that is not installed.
    static func query(_ player: MusicPlayer) -> String {
        let shuffle = player == .spotify ? "shuffling" : "shuffle enabled"
        let repeating = player == .spotify ? "repeating" : "(song repeat is not off)"
        return """
        set d to character id 31
        tell application "\(player.rawValue)"
        set s to player state as string
        if s is "stopped" then return "stopped"
        set t to current track
        return s & d & (name of t) & d & (artist of t) & d & (album of t) & d & (player position as string) & d & ((duration of t) as string) & d & (sound volume as string) & d & (\(shuffle) as string) & d & (\(repeating) as string)
        end tell
        """
    }

    /// nil when nothing is loaded (stopped) or the answer is not understood.
    static func parse(_ output: String, player: MusicPlayer, now: Date) -> NowPlaying? {
        let p = output.trimmingCharacters(in: .newlines).components(separatedBy: separator)
        guard p.count == 9, !p[1].isEmpty else { return nil }
        let duration = number(p[5])
        return NowPlaying(player: player, isPlaying: p[0] == "playing", title: p[1], artist: p[2], album: p[3],
                          position: number(p[4]),
                          duration: player == .spotify ? duration / 1000 : duration,   // Spotify answers in ms
                          volume: Int(number(p[6]).rounded()), shuffle: p[7] == "true", repeating: p[8] == "true",
                          sampledAt: now)
    }

    /// AppleScript prints numbers with the system's decimal separator.
    private static func number(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    static func command(_ command: MusicCommand, player: MusicPlayer) -> String? {
        func tell(_ body: String) -> String { "tell application \"\(player.rawValue)\" to \(body)" }
        switch command {
        case .playPause: return tell("playpause")
        case .next: return tell("next track")
        case .previous: return tell("previous track")
        case .seek(let s): return tell("set player position to \(Int(max(0, s).rounded()))")
        case .volume(let v): return tell("set sound volume to \(min(100, max(0, v)))")
        case .shuffle(let on): return tell("set \(player == .spotify ? "shuffling" : "shuffle enabled") to \(on)")
        case .repeating(let on):
            return tell(player == .spotify ? "set repeating to \(on)" : "set song repeat to \(on ? "all" : "off")")
        case .use: return nil
        }
    }

    /// Which running player to show: the chosen one while it has something loaded, otherwise whoever is
    /// playing, otherwise whoever has a song on pause.
    static func pick(_ candidates: [NowPlaying], preferred: MusicPlayer?) -> NowPlaying? {
        if let preferred, let hit = candidates.first(where: { $0.player == preferred }) { return hit }
        return candidates.first(where: \.isPlaying) ?? candidates.first
    }

    /// Covers are only ever fetched from Spotify's own image hosts, over https.
    static func isTrustedArtwork(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return ["scdn.co", "spotifycdn.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

enum ArtworkColor {
    /// The cover's most characteristic colour, bright enough to read on black; nil for a grey cover.
    /// Pixels vote for their hue weighted by how vivid they are, so a small red logo beats a big dull background.
    static func accent(rgb pixels: [(r: Double, g: Double, b: Double)]) -> UInt32? {
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for p in pixels {
            let hi = max(p.r, p.g, p.b), lo = min(p.r, p.g, p.b), c = hi - lo
            guard c > 0.12, hi > 0.2 else { continue }
            var h: Double
            if hi == p.r { h = (p.g - p.b) / c } else if hi == p.g { h = 2 + (p.b - p.r) / c } else { h = 4 + (p.r - p.g) / c }
            if h < 0 { h += 6 }
            let i = min(11, Int(h * 2)), w = c * c * hi
            bins[i].w += w; bins[i].r += p.r * w; bins[i].g += p.g * w; bins[i].b += p.b * w
        }
        guard let best = bins.max(by: { $0.w < $1.w }), best.w > 0.02 * Double(max(1, pixels.count)) / 10 else { return nil }
        var (r, g, b) = (best.r / best.w, best.g / best.w, best.b / best.w)
        // Lift toward full brightness, then toward white, until it stands out on black.
        let peak = max(r, g, b), k = 1 / max(peak, 0.01) * 0.98
        r *= k; g *= k; b *= k
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if luma < 0.45 { let t = (0.45 - luma) / (1 - luma); r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t }
        func byte(_ v: Double) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}
