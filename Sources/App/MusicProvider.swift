import AppKit
import CoreGraphics
import Foundation

/// Spotify and Apple Music through AppleScript. The players announce their own changes (see
/// `MusicPlayer.changeNotification`), so the timer only corrects drift.
final class MusicProvider: FaceProvider, @unchecked Sendable {
    let id = "music"

    private struct Artwork { var path: String; var accent: UInt32? }

    private let lock = NSLock()
    private var preferred: MusicPlayer?
    private var current: MusicPlayer?
    private var artwork: [String: Artwork] = [:]
    private var fetching: Set<String> = []
    private var playing = false
    /// The last face with a song, and how many samples in a row have come back without one.
    private var lastSong: FaceData?
    private var misses = 0
    private var waiting: Set<MusicPlayer> = []
    /// Called (on any thread) when something arrives late: a cover, or a player that took long to answer.
    var onChange: (@Sendable () -> Void)?

    private static let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("io.github.benjagc2002.dial/covers", isDirectory: true)

    func interval() -> TimeInterval { lock.withLock { misses > 0 ? 1 : playing ? 5 : 15 } }

    /// The other player just started: follow it.
    func follow(_ player: MusicPlayer) { lock.withLock { preferred = player } }

    static var installed: [MusicPlayer] {
        MusicPlayer.allCases.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    /// On the main thread on purpose: from a background thread this list can come back empty for an app that is open.
    @MainActor private static func isRunning(_ player: MusicPlayer) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).isEmpty
    }

    @MainActor private static func running() -> [MusicPlayer] { MusicPlayer.allCases.filter(isRunning) }

    private func osascript(_ script: String) async -> ProcessRunner.Output {
        await ProcessRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", script], timeout: 60)
    }

    // MARK: Sample

    func sample() async -> FaceData {
        let e = FaceCatalog.entry(id)!
        var face = FaceData(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex, value: "Idle", caption: "Nothing playing")
        var candidates: [NowPlaying] = []
        var denied: MusicPlayer?
        for player in await Self.running() {
            guard let out = await ask(player) else { continue }
            if out.succeeded {
                if let now = MusicScript.parse(String(decoding: out.stdout, as: UTF8.self), player: player, now: Date()) { candidates.append(now) }
            } else if out.errorText.contains("-1743") { denied = player }
        }
        var now = MusicScript.pick(candidates, preferred: lock.withLock { preferred })
        // One empty answer (a player busy changing tracks, a process list caught mid-update) must not blank the card:
        // it takes three in a row, a second apart.
        if now == nil, denied == nil, let kept = lock.withLock({ () -> FaceData? in
            misses += 1
            return misses < 3 ? lastSong : nil
        }) { return kept }
        let player = now?.player ?? lock.withLock { preferred }
        lock.withLock { current = player; playing = now?.isPlaying ?? false }

        if let n = now {
            let key = Self.trackKey(n)
            if let art = lock.withLock({ artwork[key] }) {
                now?.artworkPath = art.path
                if let accent = art.accent { face.colorHex = accent }
            } else { fetchArtwork(for: n, key: key) }
            face.value = n.title
            face.caption = n.artist
            face.ring = n.progress(at: n.sampledAt)
            face.adjust = AdjustSpec(value: Double(n.volume), min: 0, max: 100, step: 5, unit: "%")
            face.adjustHint = "\(n.player.displayName) volume"
        } else if let denied {
            face.error = "Allow Dial to control \(denied.displayName) in System Settings › Privacy & Security › Automation."
            face.action = .url("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
            face.actionLabel = "Open System Settings"
        }
        face.music = MusicState(now: now, player: player, installed: Self.installed)
        lock.withLock { lastSong = now == nil ? nil : face; misses = 0 }
        return face
    }

    /// One player's answer, or nil if it takes more than 3 s (typically macOS showing its permission dialog): a player
    /// that is waiting must not hold back the other. Its late answer triggers a new sample.
    private func ask(_ player: MusicPlayer) async -> ProcessRunner.Output? {
        guard lock.withLock({ waiting.insert(player).inserted }) else { return nil }
        let box = Answer()
        Task.detached { [weak self] in
            guard let self else { return }
            let out = await self.osascript(MusicScript.query(player))
            self.lock.withLock { _ = self.waiting.remove(player) }
            if box.deliver(out) { self.onChange?() }
        }
        for _ in 0..<150 {
            if let out = box.value { return out }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return box.giveUp()
    }

    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var out: ProcessRunner.Output?
        private var abandoned = false
        var value: ProcessRunner.Output? { lock.withLock { out } }
        /// True when nobody was waiting any more.
        func deliver(_ o: ProcessRunner.Output) -> Bool { lock.withLock { out = o; return abandoned } }
        func giveUp() -> ProcessRunner.Output? { lock.withLock { abandoned = true; return out } }
    }

    // MARK: Control

    func commit(adjust value: Double) async { await perform(.volume(Int(value))) }

    func perform(_ command: MusicCommand) async {
        if case .use(let player) = command { await use(player); return }
        guard let player = lock.withLock({ current }), let script = MusicScript.command(command, player: player) else { return }
        _ = await osascript(script)
    }

    /// Drives `player` from now on; if it has nothing loaded (or is closed), starts it without bringing it forward.
    private func use(_ player: MusicPlayer) async {
        lock.withLock { preferred = player; current = player }
        if await !Self.isRunning(player) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
            try? await Task.sleep(for: .seconds(2))
        }
        let out = await osascript(MusicScript.query(player))
        let loaded = MusicScript.parse(String(decoding: out.stdout, as: UTF8.self), player: player, now: Date())
        if loaded == nil { _ = await osascript("tell application \"\(player.rawValue)\" to play") }
    }

    // MARK: Covers

    private static func trackKey(_ n: NowPlaying) -> String {
        // FNV-1a: a stable, file-name-safe id for the song.
        var h: UInt64 = 0xcbf29ce484222325
        for b in "\(n.player.rawValue)|\(n.artist)|\(n.album)|\(n.title)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    private func fetchArtwork(for n: NowPlaying, key: String) {
        guard lock.withLock({ fetching.insert(key).inserted }) else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let file = Self.cacheDirectory.appendingPathComponent(key)
            try? FileManager.default.createDirectory(at: Self.cacheDirectory, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: file.path) {
                switch n.player {
                case .spotify: await self.downloadSpotifyCover(to: file)
                case .appleMusic: await self.exportMusicCover(to: file)
                }
            }
            // A failed cover stays in `fetching`: one attempt per song, never a retry loop.
            guard let image = NSImage(contentsOf: file), image.isValid else { return }
            let art = Artwork(path: file.path, accent: Self.accent(of: image))
            self.lock.withLock { self.artwork[key] = art; _ = self.fetching.remove(key) }
            Self.prune()
            self.onChange?()
        }
    }

    private func downloadSpotifyCover(to file: URL) async {
        let out = await osascript("tell application \"Spotify\" to artwork url of current track")
        let text = String(decoding: out.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard out.succeeded, let url = URL(string: text), MusicScript.isTrustedArtwork(url),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { return }
        try? data.write(to: file, options: .atomic)
    }

    private func exportMusicCover(to file: URL) async {
        _ = await osascript("""
        tell application "Music"
        if (count of artworks of current track) is 0 then return
        set pic to raw data of artwork 1 of current track
        end tell
        set f to open for access (POSIX file "\(file.path)") with write permission
        set eof f to 0
        write pic to f
        close access f
        """)
    }

    /// Keeps the 40 most recent covers.
    private static func prune() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > 40 else { return }
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        for old in files.sorted(by: { date($0) > date($1) }).dropFirst(40) { try? fm.removeItem(at: old) }
    }

    private static func accent(of image: NSImage) -> UInt32? {
        let side = 24
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return nil }
        let p = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        return ArtworkColor.accent(rgb: (0..<side * side).map {
            (Double(p[$0 * 4]) / 255, Double(p[$0 * 4 + 1]) / 255, Double(p[$0 * 4 + 2]) / 255)
        })
    }
}
