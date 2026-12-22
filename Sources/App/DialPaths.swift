import Foundation

/// Where Dial keeps its files: `~/.config/dial/` (override the directory with `DIAL_CONFIG_DIR`).
struct DialPaths: Sendable {
    var directory: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let custom = environment["DIAL_CONFIG_DIR"], !custom.isEmpty {
            directory = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            directory = home.appendingPathComponent(".config/dial", isDirectory: true)
        }
    }

    var configFile: URL { directory.appendingPathComponent("dial.json") }
    var facesDirectory: URL { directory.appendingPathComponent("faces", isDirectory: true) }

    var isFirstLaunch: Bool { !FileManager.default.fileExists(atPath: configFile.path) }

    /// Creates the folders and, on first launch, the default config. Never overwrites anything.
    func bootstrap() {
        let fm = FileManager.default
        try? fm.createDirectory(at: facesDirectory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: configFile.path) {
            try? Data(DialConfig.defaultJSON.utf8).write(to: configFile, options: .atomic)
        }
    }
}
