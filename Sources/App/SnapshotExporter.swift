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
        EditorSnapshot.render(to: out.appendingPathComponent("20-editor.png"))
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

    static func render<V: View>(_ view: V, to url: URL, settle: TimeInterval = 0.35, size: CGSize? = nil) {
        let host = NSHostingView(rootView: view)
        host.frame.size = size ?? host.fittingSize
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
            m.nav = DialNavigator(count: tree.nodes.count)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { m.nav.set(position: Double(active)) }
            m.hovering = hover
            return m
        }
        func open(_ tree: DialTree, active: Int, child: String? = nil) -> SnapshotScene {
            let m = model(tree, active: active)
            m.panelMounted = true; m.panelVisible = true
            m.panelRoute = child.map { .child($0) } ?? .face
            return SnapshotScene(model: m)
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
        scenes.append(Scene(name: "03-meeting") { open(DemoData.restTree, active: 0) })
        scenes.append(Scene(name: "04-group") { open(DemoData.groupTree, active: 2) })
        scenes.append(Scene(name: "05-group-detail") { open(DemoData.groupTree, active: 2, child: "battery") })
        scenes.append(Scene(name: "06-rotating") {
            let m = model(DemoData.restTree, active: 2)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { m.nav.set(position: 2.45) }
            return SnapshotScene(model: m) })
        scenes.append(Scene(name: "07-plugin") { open(DemoData.restTree, active: 5) })
        scenes.append(Scene(name: "08-music") { open(DemoData.restTree, active: 1) })
        scenes.append(Scene(name: "08b-music-idle") {
            let s = open(DemoData.restTree, active: 1)
            s.model.data["music"]?.music?.now = nil
            s.model.data["music"]?.value = "Idle"; s.model.data["music"]?.caption = "Nothing playing"
            s.model.data["music"]?.ring = nil; s.model.data["music"]?.colorHex = 0xFF6B8B
            return s })
        scenes.append(Scene(name: "09-focus") { open(DemoData.restTree, active: 2) })
        scenes.append(Scene(name: "11-card") { open(DemoData.cardTree, active: 1) })
        scenes.append(Scene(name: "12-card-store") { var s = open(DemoData.cardTree, active: 2); s.height = 520; return s })
        scenes.append(Scene(name: "13-left") { let s = open(DemoData.cardTree, active: 1); s.model.side = .left; return s })
        scenes.append(Scene(name: "10-hover") { let m = model(DemoData.restTree, active: 2); m.hoveredFace = 4; return SnapshotScene(model: m) })
        return scenes
    }
}

/// A dark-blue "display" with the black bezel strip on the right, the dial joined to the edge, plus the
/// card / knob pill that the app shows in their own panels.
struct SnapshotScene: View {
    @ObservedObject var model: DialModel
    var adjustPill: String?
    static let deskWidth: CGFloat = 460
    var height: CGFloat = 400
    static let bezel: CGFloat = 14

    var body: some View {
        let left = model.side == .left
        let inset = PanelMetrics.trailingInset
        HStack(spacing: 0) {
            if left { Color.black.frame(width: Self.bezel, height: height) }
            ZStack(alignment: left ? .leading : .trailing) {
                RadialGradient(colors: [Color(hex: 0x2C4F86), Color(hex: 0x1B2F55), Color(hex: 0x131D36)],
                               center: .topLeading, startRadius: 0, endRadius: 620)
                DialView(model: model)
                PanelRoot(model: model).padding(left ? .leading : .trailing, inset - PanelMetrics.margin)
                if let adjustPill {
                    KnobPill(text: adjustPill)
                        .padding(.trailing, inset - KnobPill.padding)
                }
            }
            .frame(width: Self.deskWidth, height: height)
            .clipped()
            if !left { Color.black.frame(width: Self.bezel, height: height) }
        }
        .frame(width: Self.deskWidth + Self.bezel, height: height)
    }
}

/// The editor on a throwaway config, for the README.
@MainActor
enum EditorSnapshot {
    static func render(to url: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dial-editor-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let paths = DialPaths(environment: ["DIAL_CONFIG_DIR": folder.path])
        paths.bootstrap()
        let model = DialModel()
        model.data = DemoData.faces()
        let editor = EditorModel(store: FaceStore(model: model, paths: paths), model: model, settings: DialSettings())
        editor.load()
        editor.selection = "music"
        SnapshotExporter.render(EditorView(editor: editor).background(Color(nsColor: .windowBackgroundColor)), to: url, settle: 0.8,
                                size: CGSize(width: 740, height: 600))
    }
}
