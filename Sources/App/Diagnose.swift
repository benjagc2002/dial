import Foundation

/// `Dial -diagnose`: loads the config, runs every plugin and the safe built-ins once, prints what each
/// returns, then quits. Nothing is drawn and no permission prompt is triggered (Calendar and Music are
/// skipped unless `-all` is passed).
enum Diagnose {
    static func run() {
        let paths = DialPaths()
        func line(_ text: String) { print(text); fflush(stdout) }
        line("config  \(paths.configFile.path)")
        guard let data = try? Data(contentsOf: paths.configFile) else {
            line("  no dial.json yet; it is created with defaults on first launch")
            exit(0)
        }
        let config: DialConfig
        switch DialConfig.parse(data) {
        case .failure(let e): line("  ERROR \(e)"); exit(1)
        case .success(let c): config = c
        }
        line("  \(config.nodes.count) root faces, \(config.allFaceIDs.count) distinct ids")
        for w in config.warnings { line("  warning: \(w)") }

        let all = ProcessInfo.processInfo.arguments.contains("-all")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: paths.facesDirectory.path)) ?? []
        var plugins: [String: PluginFile] = [:]
        for n in names.sorted() { if let f = PluginFile.parse(fileName: n), plugins[f.id] == nil { plugins[f.id] = f } }

        Task.detached {
            var failures = 0
            for id in config.allFaceIDs {
                let started = Date()
                var face: FaceData
                if let name = FaceCatalog.pluginID(id) {
                    guard let file = plugins[name] else { line("plugin  \(id): no script named \(name).<interval>.<ext>"); failures += 1; continue }
                    face = await PluginProvider(file: file, directory: paths.facesDirectory).sample()
                } else if id == "meeting" || id == "music", !all {
                    line("builtin \(id): skipped (asks for permission; pass -all)"); continue
                } else if id == "focus" {
                    face = await FocusProvider().sample()
                } else if FaceCatalog.isBuiltin(id) {
                    face = await sampleBuiltin(id)
                } else {
                    line("face    \(id): unknown"); failures += 1; continue
                }
                for w in face.warnings { line("  card    \(id): \(w)") }
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                if let error = face.error { failures += 1; line("face    \(id): ERROR \(error) (\(ms) ms)") }
                else {
                    line("face    \(id): value=\(face.value) caption=\(face.caption) ring=\(face.ring.map { String(format: "%.2f", $0) } ?? "-") alert=\(face.alert) detail=\(face.detail.count) card=\(face.card.count) action=\(face.buttonLabel ?? "-") adjust=\(face.adjust != nil) (\(ms) ms)")
                }
            }
            exit(failures == 0 ? 0 : 1)
        }
    }

    private static func sampleBuiltin(_ id: String) async -> FaceData {
        switch id {
        case "battery": return await BatteryProvider().sample()
        case "cpu": return await CPUProvider().sample()
        case "memory": return await MemoryProvider().sample()
        case "disk": return await DiskProvider().sample()
        case "meeting": return await MeetingProvider().sample()
        default: return await MusicProvider().sample()
        }
    }
}
