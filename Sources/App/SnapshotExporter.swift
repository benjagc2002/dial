import AppKit
import SwiftUI

/// Renders the dial offscreen to PNGs and quits: `Dial -snapshot <dir>`. Fixture data only.
/// With `-frames` it also writes the numbered frames of the README animation into `<dir>/frames/`.
@MainActor
enum SnapshotExporter {
    static func directoryArgument() -> String? {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count { return args[i + 1] }
        return nil
    }

    static func run(into dir: String) {
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let scenes = Scene.all()
        for scene in scenes {
            render(scene.view(), to: out.appendingPathComponent("\(scene.name).png"))
        }
        if ProcessInfo.processInfo.arguments.contains("-frames") {
            let frames = out.appendingPathComponent("frames", isDirectory: true)
            try? FileManager.default.removeItem(at: frames)
            try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
            // frames.txt is an ffmpeg concat list: each still with its duration (hold × 1/12 s).
            var list = ""
            for (i, frame) in Storyboard.frames().enumerated() {
                let name = String(format: "f%03d.png", i)
                render(frame.view(), to: frames.appendingPathComponent(name), settle: 0.12)
                list += "file '\(name)'\nduration \(String(format: "%.4f", Double(frame.hold) / 12))\n"
            }
            try? list.write(to: frames.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
        }
    }

    fileprivate static func render<V: View>(_ view: V, to url: URL, settle: TimeInterval = 0.35) {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: host.frame.size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        defer { window.orderOut(nil) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// A named still: the mockup scenes plus a few extra states.
struct Scene {
    var name: String
    var view: @MainActor () -> SnapshotScene

    @MainActor
    static func all() -> [Scene] {
        let data = DemoData.faces()

        func model(_ tree: DialTree, active: Int, hover: Bool = true) -> DialModel {
            let m = DialModel()
            m.tree = tree
            m.data = data
            m.nav = DialNavigator(root: tree.shapes)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { m.nav.set(position: Double(active)) }
            m.hovering = hover
            return m
        }
        func inGroup(_ group: Int, child: Int) -> DialModel {
            let tree = DemoData.groupTree
            let m = model(tree, active: group)
            m.nav.enter()
            m.nav.set(position: Double(child))
            return m
        }
        var scenes: [Scene] = []
        scenes.append(Scene(name: "01-rest") { SnapshotScene(model: model(DemoData.restTree, active: 2)) })
        scenes.append(Scene(name: "00-collapsed") {
            let m = model(DemoData.restTree, active: 2, hover: false); return SnapshotScene(model: m) })
        scenes.append(Scene(name: "02-knob") {
            let m = model(DemoData.restTree, active: 2)
            let f = data["focus"]!
            var spec = f.adjust!; spec.value = 25
            m.adjustSession = AdjustSession(faceID: f.id, faceName: f.name, colorHex: f.colorHex, spec: spec, value: 40,
                                            hint: f.adjustHint ?? "release ⌥ to apply")
            m.adjusting = true
            return SnapshotScene(model: m, adjustPill: AdjustStepper.stepLabel(spec))
        })
        scenes.append(Scene(name: "03-bubble") {
            let m = model(DemoData.restTree, active: 0)
            return SnapshotScene(model: m, bubble: data["meeting"]) })
        scenes.append(Scene(name: "04-group-root") { SnapshotScene(model: model(DemoData.groupTree, active: 2)) })
        scenes.append(Scene(name: "04b-group-bubble") {
            let m = model(DemoData.groupTree, active: 2)
            return SnapshotScene(model: m, bubble: m.activeFace) })
        scenes.append(Scene(name: "05-group-inside") {
            let m = inGroup(2, child: 1)
            return SnapshotScene(model: m, crumb: m.breadcrumb) })
        scenes.append(Scene(name: "06-rotating") {
            let m = model(DemoData.restTree, active: 2)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { m.nav.set(position: 2.45) }
            return SnapshotScene(model: m) })
        scenes.append(Scene(name: "07-bubble-plugin") {
            let m = model(DemoData.restTree, active: 5)
            return SnapshotScene(model: m, bubble: data["plugin:github-prs"]) })
        return scenes
    }
}

/// A dark-blue "display" with the black bezel strip on the right, the dial joined to the edge, plus the
/// bubble / pills that the app shows in their own panels.
struct SnapshotScene: View {
    @ObservedObject var model: DialModel
    var bubble: FaceData?
    var adjustPill: String?
    var crumb: String?
    static let deskWidth: CGFloat = 460
    static let height: CGFloat = 360
    static let bezel: CGFloat = 14

    var body: some View {
        let inset = BubbleMetrics.trailingInset
        HStack(spacing: 0) {
            ZStack(alignment: .trailing) {
                RadialGradient(colors: [Color(hex: 0x2C4F86), Color(hex: 0x1B2F55), Color(hex: 0x131D36)],
                               center: .topLeading, startRadius: 0, endRadius: 620)
                DialView(model: model)
                if let bubble {
                    BubbleView(face: bubble)
                        .padding(.trailing, inset - BubbleMetrics.shadowPadding)
                }
                if let adjustPill {
                    PillView(style: .option(adjustPill))
                        .padding(.trailing, inset - BubbleMetrics.pillPadding)
                }
                if let crumb {
                    PillView(style: .breadcrumb(crumb))
                        .padding(.trailing, inset - BubbleMetrics.pillPadding)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, (Self.height - DialMetrics.windowSize.height) / 2 + 6)
                }
            }
            .frame(width: Self.deskWidth, height: Self.height)
            Color.black.frame(width: Self.bezel, height: Self.height)
        }
        .frame(width: Self.deskWidth + Self.bezel, height: Self.height)
    }
}
