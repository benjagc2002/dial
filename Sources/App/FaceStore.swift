import AppKit
import Foundation
import OSLog

private let log = Logger(subsystem: "io.github.benjagc2002.dial", category: "faces")

/// A face backed by a script in `~/.config/dial/faces/`.
final class PluginProvider: FaceProvider, @unchecked Sendable {
    let id: String
    let file: PluginFile
    let directory: URL
    static let timeout: TimeInterval = 20

    init(file: PluginFile, directory: URL) {
        id = FaceCatalog.pluginPrefix + file.id
        self.file = file
        self.directory = directory
    }

    func interval() -> TimeInterval { file.interval }
    func sample() async -> FaceData { await run() }

    func commit(adjust value: Double) async { _ = await run(["DIAL_ADJUST": AdjustStepper.format(value)]) }

    func act(_ action: String, value: String?) async -> FaceData? {
        var env = ["DIAL_ACTION": action]
        env["DIAL_VALUE"] = value
        return await run(env)
    }

    /// Runs the script once and reads the face it prints.
    func run(_ extra: [String: String] = [:]) async -> FaceData {
        let name = FaceCatalog.prettify(file.id)
        let path = directory.appendingPathComponent(file.fileName).path
        func failure(_ message: String) -> FaceData {
            .unavailable(id: id, name: name, icon: "puzzlepiece.extension", colorHex: FaceColors.plugin, error: message)
        }
        guard FileManager.default.isExecutableFile(atPath: path) else {
            return failure("“\(file.fileName)” is not executable. Run: chmod +x ~/.config/dial/faces/\(file.fileName)")
        }
        let env = ["DIAL_FACE_ID": file.id, "DIAL_APPEARANCE": "dark"].merging(extra) { $1 }
        let out = await ProcessRunner.run(executable: path, environment: env, directory: directory, timeout: Self.timeout)
        if !out.stderr.isEmpty {
            log.notice("\(self.file.fileName, privacy: .public) stderr: \(String(decoding: out.stderr.suffix(400), as: UTF8.self), privacy: .public)")
        }
        guard out.launchError == nil, !out.timedOut else { return failure(out.errorText) }
        switch PluginOutput.parse(out.stdout, facesDirectory: directory) {
        case .success(let output):
            for w in output.warnings { log.notice("\(self.file.fileName, privacy: .public) card: \(w, privacy: .public)") }
            return output.face(id: id, fallbackName: name, facesDirectory: directory)
        case .failure(let error):
            switch error {
            case .empty: return failure(out.succeeded ? "The script printed nothing." : out.errorText)
            case .notJSON: return failure(PluginOutput.explainInvalidJSON(out.stdout))
            case .notObject: return failure("The output must be one JSON object.")
            case .missingValue: return failure("The JSON has no “value”.")
            }
        }
    }
}

/// Owns the config, the providers and the schedule that keeps `model.data` fresh. Hot-reloads `dial.json`
/// and the plugin folder.
@MainActor
final class FaceStore {
    let model: DialModel
    let paths: DialPaths
    let settings: DialSettings

    let focus: FocusProvider
    let music = MusicProvider()
    private var builtins: [String: any FaceProvider] = [:]
    private var providers: [String: any FaceProvider] = [:]
    private var nextDue: [String: Date] = [:]
    private var inFlight: Set<String> = []
    /// Bumped by every user command: a sample that started before it is stale and gets dropped.
    private var epoch: [String: Int] = [:]
    /// Refreshes asked for while a sample was running: taken again as soon as it ends.
    private var refreshAgain: Set<String> = []
    private var pendingVolume: Int?
    private var sendingVolume = false
    private var timer: Timer?
    private var watcher = ConfigWatcher()
    private var reloadWork: DispatchWorkItem?

    /// Every time `dial.json` has been read (the editor follows edits made elsewhere).
    var onReload: (() -> Void)?
    private(set) var warnings: [String] = []
    private(set) var configError: String?

    init(model: DialModel, paths: DialPaths = DialPaths(), settings: DialSettings = DialSettings()) {
        self.model = model; self.paths = paths; self.settings = settings
        focus = FocusProvider(settings: settings)
    }

    func start() {
        reloadConfig()
        music.onChange = { [weak self] in Task { @MainActor in self?.refresh("music") } }
        for player in MusicPlayer.allCases {
            // The players announce every track change themselves, so the card is never a poll behind.
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.changeNotification), object: nil, queue: .main) { [weak self] note in
                    let playing = note.userInfo?["Player State"] as? String == "Playing"
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if playing { self.music.follow(player) }
                        self.refresh("music")
                    }
                }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: Config

    func reloadConfig() {
        paths.bootstrap()
        let parsed: Result<DialConfig, ConfigError>
        if let data = try? Data(contentsOf: paths.configFile) { parsed = DialConfig.parse(data) } else { parsed = .failure(.notJSON) }
        var config: DialConfig
        switch parsed {
        case .success(let c):
            config = c; configError = nil; warnings = c.warnings
        case .failure(let error):
            configError = switch error {
            case .notJSON: "dial.json is not valid JSON"
            case .missingFaces: "dial.json needs a \"faces\" array"
            case .noFaces: "dial.json lists no faces"
            }
            log.error("\(self.configError ?? "", privacy: .public)")
            // Keep what is on screen; on the very first load fall back to the default layout.
            if !model.tree.nodes.isEmpty { watcher.rearm(paths: paths) { [weak self] in Task { @MainActor in self?.scheduleReload() } }; return }
            guard case .success(let fallback) = DialConfig.parse(Data(DialConfig.defaultJSON.utf8)) else { return }
            config = fallback; warnings = []
        }
        for w in warnings { log.notice("config: \(w, privacy: .public)") }

        for (id, style) in config.styles where style.iconImage != nil {
            config.styles[id]?.iconImage = IconImagePath.resolve(style.iconImage, relativeTo: paths.directory)
        }
        model.setTree(DialTree(nodes: config.nodes, styles: config.styles))
        if model.side != config.side { model.side = config.side }
        defer { onReload?() }
        let plugins = scanPlugins()
        var active: [String: any FaceProvider] = [:]
        for id in config.allFaceIDs {
            if let b = builtinProvider(id) { active[id] = b; continue }
            if let name = FaceCatalog.pluginID(id), let file = plugins[name] {
                if let existing = providers[id] as? PluginProvider, existing.file == file { active[id] = existing }
                else { active[id] = PluginProvider(file: file, directory: paths.facesDirectory) }
                continue
            }
            var placeholder = FaceCatalog.placeholder(id: id)
            if let name = FaceCatalog.pluginID(id) {
                placeholder.error = "No script named “\(name).<interval>.<ext>” in ~/.config/dial/faces/."
            }
            model.setFace(placeholder)
        }
        for id in model.data.keys where !config.allFaceIDs.contains(id) { model.data[id] = nil }
        providers = active
        nextDue = nextDue.filter { active[$0.key] != nil }
        for id in active.keys where nextDue[id] == nil { nextDue[id] = Date() }
        watcher.rearm(paths: paths) { [weak self] in Task { @MainActor in self?.scheduleReload() } }
        tick()
    }

    private func scheduleReload() {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in Task { @MainActor in self?.reloadConfig() } }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func scanPlugins() -> [String: PluginFile] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: paths.facesDirectory.path)) ?? []
        var out: [String: PluginFile] = [:]
        for name in names.sorted() {
            guard let f = PluginFile.parse(fileName: name) else { continue }
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: paths.facesDirectory.appendingPathComponent(name).path, isDirectory: &isDir)
            if !isDir.boolValue, out[f.id] == nil { out[f.id] = f }
        }
        return out
    }

    private func builtinProvider(_ id: String) -> (any FaceProvider)? {
        guard FaceCatalog.isBuiltin(id) else { return nil }
        if let p = builtins[id] { return p }
        let p: any FaceProvider
        switch id {
        case "focus": p = focus
        case "meeting": p = MeetingProvider()
        case "music": p = music
        case "battery": p = BatteryProvider()
        case "cpu": p = CPUProvider()
        case "memory": p = MemoryProvider()
        default: p = DiskProvider()
        }
        builtins[id] = p
        return p
    }

    // MARK: Schedule

    private func tick() {
        let now = Date()
        for (id, provider) in providers where !inFlight.contains(id) && (nextDue[id] ?? now) <= now {
            sample(id, provider)
        }
    }

    private func sample(_ id: String, _ provider: any FaceProvider) {
        inFlight.insert(id)
        let started = epoch[id, default: 0]
        Task { [weak self] in
            let face = await provider.sample()
            await MainActor.run {
                guard let self else { return }
                self.inFlight.remove(id)
                guard self.providers[id] != nil else { return }
                guard started == self.epoch[id, default: 0] else { self.nextDue[id] = Date(); return }
                self.model.setFace(face)
                let again = self.refreshAgain.remove(id) != nil
                self.nextDue[id] = again ? Date() : Date().addingTimeInterval(provider.interval())
            }
        }
    }

    func refreshAll() {
        let now = Date()
        for id in providers.keys { nextDue[id] = now }
        tick()
    }

    func refresh(_ id: String) {
        guard let p = providers[id] else { return }
        nextDue[id] = Date()
        if inFlight.contains(id) { refreshAgain.insert(id) } else { sample(id, p) }
    }

    // MARK: Actions

    func commitAdjust(faceID: String, value: Double) {
        guard let provider = providers[faceID] else { return }
        if faceID == "music" { send(.volume(Int(value))); return }
        epoch[faceID, default: 0] += 1
        model.data[faceID]?.adjust?.value = value
        Task { [weak self] in
            await provider.commit(adjust: value)
            await MainActor.run { self?.refresh(faceID) }
        }
    }

    /// A button, toggle or slider in a plugin's card. The script runs again and its answer is shown as is.
    func act(faceID: String, action: String, value: String?) {
        guard let provider = providers[faceID] else { return }
        let key = "\(faceID)/\(action)"
        guard model.busy.insert(key).inserted else { return }
        epoch[faceID, default: 0] += 1
        Task { [weak self] in
            let face = await provider.act(action, value: value)
            guard let self else { return }
            self.model.busy.remove(key)
            if let face { self.epoch[faceID, default: 0] += 1; self.model.setFace(face) } else { self.refresh(faceID) }
        }
    }

    func startFocus(minutes: Int) { focus.start(minutes: Double(minutes)); refresh("focus") }

    /// A music control: the card shows the result at once, then the player is asked to confirm it.
    func send(_ command: MusicCommand) {
        epoch["music", default: 0] += 1
        if let now = model.data["music"]?.music?.now {
            let next = now.applying(command, now: Date())
            model.data["music"]?.music?.now = next
            model.data["music"]?.adjust?.value = Double(next.volume)
        }
        if case .use(let player) = command { model.data["music"]?.music?.player = player }
        if case .volume(let v) = command {
            // Dragging sends many: one script at a time, always with the latest value.
            pendingVolume = v
            guard !sendingVolume else { return }
            sendingVolume = true
            Task { [weak self] in
                while let self, let v = self.pendingVolume {
                    self.pendingVolume = nil
                    await self.music.perform(.volume(v))
                }
                self?.sendingVolume = false
                self?.refresh("music")
            }
            return
        }
        Task { [weak self] in
            await self?.music.perform(command)
            try? await Task.sleep(for: .milliseconds(250))   // the player needs a beat to report its new state
            self?.refresh("music")
        }
    }

    func run(_ action: FaceAction) {
        switch action {
        case .url(let text):
            if let url = URL(string: text) ?? URL(string: text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") {
                NSWorkspace.shared.open(url)
            }
        case .shortcut(let name):
            Task.detached { _ = await ProcessRunner.run(executable: "/usr/bin/shortcuts", arguments: ["run", name], timeout: 120) }
        case .command(let command):
            Task.detached { _ = await ProcessRunner.run(executable: "/bin/sh", arguments: ["-c", command], timeout: 120) }
        case .dial(let what):
            runInternal(what)
        }
    }

    /// `dial://<what>`: refresh, focus/start, focus/stop, music/playpause, music/next, music/previous.
    func runInternal(_ what: String) {
        switch what.lowercased() {
        case "refresh": refreshAll()
        case "reload": reloadConfig()
        case "focus/stop": focus.stop(); refresh("focus")
        case "focus/start": focus.start(minutes: focus.lastMinutes); refresh("focus")
        case "music/playpause":
            send(.playPause)
        case "music/next": send(.next)
        case "music/previous": send(.previous)
        default: log.notice("unknown dial:// action \(what, privacy: .public)")
        }
    }
}

/// Watches `~/.config/dial/` (config replaced atomically), the config file itself (edited in place) and
/// `faces/` (plugins added or removed), and reports changes.
final class ConfigWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []

    func rearm(paths: DialPaths, onChange: @escaping @Sendable () -> Void) {
        sources.forEach { $0.cancel() }
        sources = []
        for url in [paths.directory, paths.facesDirectory, paths.configFile] {
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend], queue: .main)
            source.setEventHandler(handler: onChange)
            source.setCancelHandler { close(fd) }
            source.resume()
            sources.append(source)
        }
    }
}
