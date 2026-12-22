import AppKit
import SwiftUI

/// Cover, song, a bar you can scrub, transport, volume, and which player you are driving.
struct MusicPanel: View {
    var state: MusicState
    var tint: Color
    var send: (MusicCommand) -> Void
    @State private var scrub: Double?
    @State private var volume: Double?

    var body: some View {
        if let now = state.now {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    Cover(path: now.artworkPath, side: 72, corner: 12, tint: tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(now.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                        Text(now.artist.isEmpty ? now.album : now.artist)
                            .font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                timeline(now)
                transport(now)
                volumeRow(now)
                if state.installed.count > 1 { PlayerPicker(state: state, send: send) }
            }
        } else {
            idle
        }
    }

    private func timeline(_ now: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: now.isPlaying ? 0.5 : 60)) { ctx in
            let seconds = scrub.map { $0 * now.duration } ?? now.position(at: ctx.date)
            VStack(spacing: 2) {
                TrackSlider(fraction: now.duration > 0 ? seconds / now.duration : 0, tint: tint, label: "Position") { f, done in
                    scrub = done ? nil : f
                    if done { send(.seek(f * now.duration)) }
                }
                HStack {
                    Text(Fmt.track(seconds))
                    Spacer()
                    Text("−" + Fmt.track(max(0, now.duration - seconds)))
                }
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Palette.muted)
            }
        }
    }

    private func transport(_ now: NowPlaying) -> some View {
        HStack(spacing: 0) {
            toggle("shuffle", on: now.shuffle, label: "Shuffle") { send(.shuffle(!now.shuffle)) }
            Spacer()
            skip("backward.fill", label: "Previous") { send(.previous) }
            Spacer()
            Button { send(.playPause) } label: {
                Image(systemName: now.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 19, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.black)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(.white))
                    .contentShape(Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(now.isPlaying ? "Pause" : "Play")
            Spacer()
            skip("forward.fill", label: "Next") { send(.next) }
            Spacer()
            toggle("repeat", on: now.repeating, label: "Repeat") { send(.repeating(!now.repeating)) }
        }
    }

    private func skip(_ symbol: String, label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private func toggle(_ symbol: String, on: Bool, label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .overlay(alignment: .bottom) { Circle().frame(width: 3.5, height: 3.5).offset(y: 7).opacity(on ? 1 : 0) }
            .foregroundStyle(on ? tint : Palette.muted)
                .frame(width: 32, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func volumeRow(_ now: NowPlaying) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "speaker.fill").font(.system(size: 11)).foregroundStyle(Palette.muted)
            TrackSlider(fraction: volume ?? Double(now.volume) / 100, tint: .white.opacity(0.85), label: "Volume") { f, done in
                volume = done ? nil : f
                send(.volume(Int((f * 100).rounded())))
            }
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Cover(path: nil, side: 52, corner: 11, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nothing playing").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    Text(state.installed.isEmpty ? "Install Spotify or use Apple Music" : "Pick up where you left off")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                }
            }
            ForEach(state.installed, id: \.self) { player in
                Button { send(.use(player)) } label: {
                    HStack(spacing: 8) {
                        AppIcon(player: player, side: 20)
                        Text("Play on \(player.displayName)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.09)))
                }
                .buttonStyle(PressStyle())
            }
        }
    }
}

/// Spotify | Apple Music, as a segmented control.
struct PlayerPicker: View {
    var state: MusicState
    var send: (MusicCommand) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(state.installed, id: \.self) { player in
                let on = state.player == player
                Button { if !on { send(.use(player)) } } label: {
                    HStack(spacing: 6) {
                        AppIcon(player: player, side: 15)
                        Text(player.displayName).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(on ? .white : Palette.muted)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(on ? 0.16 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

/// The album cover, or a quiet note when there is none.
struct Cover: View {
    var path: String?
    var side: CGFloat
    var corner: CGFloat
    var tint: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if let image = path.flatMap(CoverCache.image) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                shape.fill(Color(hex: 0x1F1F23))
                Image(systemName: "music.note").font(.system(size: side * 0.36, weight: .semibold)).foregroundStyle(tint)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
        .accessibilityHidden(true)
    }
}

@MainActor
enum CoverCache {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 12; return c }()

    static func image(at path: String) -> NSImage? {
        // The modification date is part of the key: a script may rewrite the same file (a graph, a camera still).
        let date = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(path)|\(date)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOfFile: path), image.isValid else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// The player's real icon, taken from the installed app.
struct AppIcon: View {
    var player: MusicPlayer
    var side: CGFloat

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: side, height: side)
        } else {
            Image(systemName: "music.note").font(.system(size: side * 0.7)).frame(width: side, height: side)
        }
    }
}
