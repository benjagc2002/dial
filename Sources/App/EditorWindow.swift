import AppKit
import ServiceManagement
import SwiftUI

/// Owns the "Customize Dial" window. Unlike the dial, this is a normal window: it takes focus because the user asked
/// for it.
@MainActor
final class EditorWindow: NSObject, NSWindowDelegate {
    struct Preview: Equatable { var node: Int; var child: String? }

    var onPreview: ((Preview?) -> Void)?
    var onMove: (() -> Void)? { didSet { editor.onMove = onMove } }
    let editor: EditorModel
    private var window: NSWindow?

    init(store: FaceStore, model: DialModel, settings: DialSettings) {
        editor = EditorModel(store: store, model: model, settings: settings)
        super.init()
        // The welcome window edits through the same model, but must leave the dial free to be tried out.
        editor.onPreview = { [weak self] in if self?.window?.isVisible == true { self?.onPreview?($0) } }
    }

    func open() {
        Self.installMenu()
        editor.load()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Customize Dial"
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 720, height: 460)
            w.contentView = NSHostingView(rootView: EditorView(editor: editor))
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("CustomizeDial")
            window = w
        }
        editor.undoManager = window?.undoManager
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        editor.previewSelection()
    }

    func windowWillClose(_ notification: Notification) {
        editor.commitPending()
        onPreview?(nil)
    }

    /// An agent app has no menu bar, but ⌘Z, ⌘C, ⌘V and ⌘W only exist through a main menu.
    static func installMenu() {
        guard NSApp.mainMenu == nil else { return }
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let sub = NSMenu(title: title)
            for (t, s, k) in items { sub.addItem(NSMenuItem(title: t, action: s, keyEquivalent: k)) }
            let holder = NSMenuItem(); holder.submenu = sub
            main.addItem(holder)
        }
        add("Dial", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
                     ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        NSApp.mainMenu = main
    }
}

/// The config being edited. Every change is written to `dial.json` at once and shows on the real dial.
@MainActor
final class EditorModel: ObservableObject {
    struct Item: Identifiable, Equatable {
        var id: String
        var row: LayoutEdit.Row
        var face: FaceData
        var isGroup: Bool
    }

    @Published private(set) var config = DialConfig(nodes: [], warnings: [])
    @Published private(set) var problem: String?
    @Published var selection: String? { didSet { if selection != oldValue { previewSelection() } } }
    @Published private(set) var scripts: [String] = []
    @Published var verticalPosition = 0.5 { didSet { if verticalPosition != oldValue { settings.verticalPosition = verticalPosition; onMove?() } } }

    var onPreview: ((EditorWindow.Preview?) -> Void)?
    var onMove: (() -> Void)?
    var undoManager: UndoManager?
    /// The form for a new face that is open, if any.
    @Published var creating: CreateKind?
    /// A text field with something typed but not applied yet.
    var pending: (() -> Void)?

    let store: FaceStore
    let model: DialModel
    private let settings: DialSettings
    private var writing = false
    private var backedUp = false

    init(store: FaceStore, model: DialModel, settings: DialSettings) {
        self.store = store; self.model = model; self.settings = settings
        store.onReload = { [weak self] in guard let self, !self.writing else { return }; self.load() }
    }

    func commitPending() { pending?(); pending = nil }

    func load() {
        verticalPosition = settings.verticalPosition
        scripts = store.scanPlugins().keys.sorted()
        guard let data = try? Data(contentsOf: store.paths.configFile) else { problem = "There is no dial.json yet."; return }
        switch DialConfig.parse(data, keepingEmptyGroups: true) {
        case .success(let c): if c != config { config = c }; problem = nil
        case .failure: problem = "dial.json has an error, so it cannot be edited here until it is fixed."
        }
        if selection == nil || !items.contains(where: { $0.id == selection }) { selection = items.first?.id }
    }

    var items: [Item] {
        var seen: [String: Int] = [:]
        return LayoutEdit.rows(config.nodes).compactMap { row in
            let base: String, face: FaceData, isGroup: Bool
            if let id = LayoutEdit.faceID(row, in: config.nodes) {
                let shown = resolvedStyles[id]?.applied(to: raw(id)) ?? raw(id)
                (base, face, isGroup) = (id, shown, false)
            } else if case .group(let g) = config.nodes[row.node] {
                (base, face, isGroup) = ("group:\(g.name)", GroupSummary.make(g, children: []), true)
            } else { return nil }
            let n = seen[base, default: 0]; seen[base] = n + 1
            return Item(id: n == 0 ? base : "\(base)#\(n)", row: row, face: face, isGroup: isGroup)
        }
    }

    func raw(_ id: String) -> FaceData { model.data[id] ?? FaceCatalog.placeholder(id: id) }

    private var resolvedStyles: [String: FaceStyle] {
        config.styles.mapValues { s in
            var s = s
            s.iconImage = IconImagePath.resolve(s.iconImage, relativeTo: store.paths.directory)
            return s
        }
    }

    var selected: Item? { items.first { $0.id == selection } }

    func previewSelection() {
        guard let item = selected else { return }
        // Empty groups are not on the dial, so the dial's own index can be lower than the editor's.
        let node = config.nodes[..<item.row.node].filter { if case .group(let g) = $0 { !g.faces.isEmpty } else { true } }.count
        onPreview?(.init(node: node, child: item.row.child != nil ? LayoutEdit.faceID(item.row, in: config.nodes) : nil))
    }

    // MARK: Changes

    func change(_ name: String, _ edit: (inout DialConfig) -> Void) {
        var next = config
        edit(&next)
        guard next != config else { return }
        guard next.nodes.contains(where: { if case .group(let g) = $0 { !g.faces.isEmpty } else { true } }) else { NSSound.beep(); return }
        let before = config
        undoManager?.registerUndo(withTarget: self) { me in MainActor.assumeIsolated { me.change(name) { $0 = before } } }
        undoManager?.setActionName(name)
        config = next
        write()
        if !items.contains(where: { $0.id == selection }) { selection = items.first?.id } else { previewSelection() }
    }

    private func write() {
        let file = store.paths.configFile
        let old = try? Data(contentsOf: file)
        if !backedUp, let old {
            // One copy of the file as it was before this session's edits.
            try? old.write(to: store.paths.directory.appendingPathComponent("dial.backup.json"), options: .atomic)
            backedUp = true
        }
        do { try config.json(updating: old).write(to: file, options: .atomic) }
        catch { problem = "dial.json could not be saved: \(error.localizedDescription)"; return }
        writing = true
        store.reloadConfig()
        writing = false
    }

    func setStyle(_ id: String, _ name: String, _ edit: (inout FaceStyle) -> Void) {
        change(name) { c in
            var s = c.styles[id] ?? FaceStyle()
            edit(&s)
            c.styles[id] = s.isEmpty ? nil : s
        }
    }

    func editGroup(_ node: Int, _ name: String, _ edit: (inout GroupSpec) -> Void) {
        change(name) { c in
            guard case .group(var g) = c.nodes[node] else { return }
            edit(&g)
            c.nodes[node] = .group(g)
        }
        if case .group(let g) = config.nodes[node], selection?.hasPrefix("group:") == true { selection = "group:\(g.name)" }
    }

    func move(from: IndexSet, to: Int) {
        guard let f = from.first else { return }
        change("Move") { $0.nodes = LayoutEdit.move($0.nodes, from: f, to: to) }
    }

    func add(_ id: String) {
        change("Add Face") { c in
            // Next to what is selected, inside its group if it is in one.
            guard let row = selected?.row else { c.nodes.append(.face(id)); return }
            if case .group(var g) = c.nodes[row.node] {
                g.faces.insert(id, at: row.child.map { $0 + 1 } ?? g.faces.count)
                c.nodes[row.node] = .group(g)
            } else { c.nodes.insert(.face(id), at: row.node + 1) }
        }
        selection = id
    }

    func addGroup() {
        let name = LayoutEdit.freeGroupName(config.nodes)
        change("New Group") { $0.nodes.append(.group(GroupSpec(name: name, icon: DialConfig.defaultIcon, colorHex: nil, faces: []))) }
        selection = "group:\(name)"
    }

    func remove(_ item: Item) {
        let all = items, at = all.firstIndex(of: item) ?? 0
        let next = all.indices.contains(at + 1) ? all[at + 1].id : (at > 0 ? all[at - 1].id : nil)
        change("Remove") { $0.nodes = LayoutEdit.remove(item.row, from: $0.nodes) }
        if let next, items.contains(where: { $0.id == next }) { selection = next }
    }

    // MARK: Creating faces

    /// Script ids that are already in use, in the folder or as built-ins.
    var takenIDs: Set<String> { Set(store.scanPlugins().keys).union(FaceCatalog.builtins.map(\.id)) }

    /// Writes a new script and puts its face on the dial. Never replaces a file.
    func install(fileName: String, code: String) throws {
        let folder = store.paths.facesDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName)
        try Data(code.utf8).write(to: file, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        scripts = store.scanPlugins().keys.sorted()
        if let id = PluginFile.parse(fileName: fileName)?.id { add(FaceCatalog.pluginPrefix + id) }
    }

    /// Runs a script that is not installed yet, from a temporary folder, to see what it shows.
    func tryOut(_ draft: AIFace.Draft) async -> FaceData {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dial-try-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let file = folder.appendingPathComponent(draft.fileName)
            try Data(draft.code.utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        } catch { return .unavailable(id: "try", name: draft.id, error: error.localizedDescription) }
        guard let file = PluginFile.parse(fileName: draft.fileName) else { return .unavailable(id: "try", name: draft.id, error: "The name is not valid.") }
        return await PluginProvider(file: file, directory: folder).sample()
    }

    // MARK: What can be added

    var unusedBuiltins: [FaceCatalog.Entry] { FaceCatalog.builtins.filter { !config.allFaceIDs.contains($0.id) } }
    var unusedScripts: [String] { scripts.map { FaceCatalog.pluginPrefix + $0 }.filter { !config.allFaceIDs.contains($0) } }

    var groups: [(node: Int, name: String)] {
        config.nodes.enumerated().compactMap { i, n in if case .group(let g) = n { (i, g.name) } else { nil } }
    }

    /// Copies the picture next to the config, so the look survives the original being moved.
    func chooseImage(for id: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .pdf]
        panel.message = "A black shape on a transparent background works best: Dial tints it."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let folder = store.paths.directory.appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var name = url.lastPathComponent, n = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) {
            name = "\(url.deletingPathExtension().lastPathComponent)-\(n).\(url.pathExtension)"; n += 1
        }
        do { try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name)) } catch { problem = error.localizedDescription; return }
        setStyle(id, "Icon") { $0.iconImage = "icons/\(name)"; $0.icon = nil }
    }

    // MARK: Login item

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { problem = "macOS did not allow it: \(error.localizedDescription)" }
        }
    }
}
