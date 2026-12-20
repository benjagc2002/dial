import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: DialController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let dir = SnapshotExporter.directoryArgument() {
            SnapshotExporter.run(into: dir)
            exit(0)
        }
        if ProcessInfo.processInfo.arguments.contains("-diagnose") {
            Diagnose.run()
            return
        }
        // Never NSApp.activate: the dial must not take focus from whatever the user is doing.
        let controller = DialController()
        self.controller = controller
        controller.start()
    }

    /// `dial://refresh` and friends.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { controller?.handle(url: url) }
    }
}
