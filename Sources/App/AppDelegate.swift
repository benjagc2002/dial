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

    /// Opening the app again (there is no Dock icon to click) brings up its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows || NSApp.windows.allSatisfy({ !$0.canBecomeKey || !$0.isVisible }) { controller?.customize() }
        return false
    }

    /// `dial://refresh` and friends.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { controller?.handle(url: url) }
    }
}
