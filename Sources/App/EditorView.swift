import AppKit
import SwiftUI

/// "Customize Dial": the faces on the left, the selected one's look on the right. The dial itself is the preview.
struct EditorView: View {
    @ObservedObject var editor: EditorModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 250)
            Divider()
            VStack(spacing: 0) {
                if let problem = editor.problem { ProblemBanner(text: problem) { NSWorkspace.shared.open(editor.store.paths.configFile) } }
                if let item = editor.selected {
                    Inspector(editor: editor, item: item).id(item.id)
                } else {
                    Text("Select a face").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                DialOptions(editor: editor)
            }
        }
        .frame(minWidth: 720, minHeight: 460)
        .sheet(item: $editor.creating) { kind in
            if kind == .ai { AIFaceView(editor: editor) } else { TemplateForm(editor: editor, kind: kind) }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $editor.selection) {
                ForEach(editor.items) { item in
                    FaceRow(item: item)
                        .contextMenu { Button("Remove", role: .destructive) { editor.remove(item) } }
                }
                .onMove { editor.move(from: $0, to: $1) }
            }
            .listStyle(.sidebar)
            .onDeleteCommand { if let item = editor.selected { editor.remove(item) } }
            Divider()
            HStack(spacing: 12) {
                AddMenu(editor: editor)
                Button { if let item = editor.selected { editor.remove(item) } } label: { Image(systemName: "minus").frame(width: 20, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .disabled(editor.selected == nil)
                    .help("Remove the selected face")
                    .accessibilityLabel("Remove")
                Spacer()
                Text("Drag to reorder").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }
}

private struct FaceRow: View {
    var item: EditorModel.Item

    var body: some View {
        HStack(spacing: 9) {
            FaceGlyph(symbol: item.face.icon, imagePath: item.face.iconImage, size: 12)
                .foregroundStyle(Color(hex: item.face.colorHex))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black))
            Text(item.face.name).fontWeight(item.isGroup ? .semibold : .regular).lineLimit(1)
        }
        .padding(.leading, item.row.child == nil ? 0 : 18)
        .padding(.vertical, 1)
        .tag(item.id)
    }
}

private struct AddMenu: View {
    @ObservedObject var editor: EditorModel

    var body: some View {
        Menu {
            Button { editor.creating = .ai } label: { Label(CreateKind.ai.title, systemImage: CreateKind.ai.icon) }
            Section("Make your own") {
                ForEach(CreateKind.forms) { kind in Button { editor.creating = kind } label: { Label(kind.title, systemImage: kind.icon) } }
            }
            if !editor.unusedBuiltins.isEmpty {
                Section("Built in") {
                    ForEach(editor.unusedBuiltins, id: \.id) { e in Button { editor.add(e.id) } label: { Label(e.name, systemImage: e.icon) } }
                }
            }
            if !editor.unusedScripts.isEmpty {
                Section("Your scripts") {
                    ForEach(editor.unusedScripts, id: \.self) { id in
                        Button { editor.add(id) } label: { Label(FaceCatalog.placeholder(id: id).name, systemImage: "puzzlepiece.extension") }
                    }
                }
            }
            Divider()
            Button { editor.addGroup() } label: { Label("New Group", systemImage: "folder.badge.plus") }
            Button { NSWorkspace.shared.open(editor.store.paths.facesDirectory) } label: { Label("Open Scripts Folder", systemImage: "arrow.up.forward.square") }
        } label: { Image(systemName: "plus").frame(width: 20, height: 20) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Add a face or a group")
            .accessibilityLabel("Add")
    }
}

private struct ProblemBanner: View {
    var text: String
    var open: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.callout)
            Spacer()
            Button("Open File", action: open)
        }
        .padding(12).background(.yellow.opacity(0.12))
    }
}

/// Name, icon, colour and group of one face; or name, icon and colour of a group.
private struct Inspector: View {
    @ObservedObject var editor: EditorModel
    var item: EditorModel.Item

    private var faceID: String? { LayoutEdit.faceID(item.row, in: editor.config.nodes) }
    private var group: GroupSpec? { if item.isGroup, case .group(let g) = editor.config.nodes[item.row.node] { g } else { nil } }
    private var style: FaceStyle { faceID.flatMap { editor.config.styles[$0] } ?? FaceStyle() }

    var body: some View {
        Form {
            Section {
                NameField(editor: editor, name: item.face.name, commit: setName)
                if let id = faceID {
                    Picker("Group", selection: Binding(get: { item.row.child == nil ? -1 : item.row.node },
                                                      set: { g in editor.change("Move") { $0.nodes = LayoutEdit.assign(item.row, toGroup: g < 0 ? nil : g, in: $0.nodes) }; editor.selection = id })) {
                        Text("None").tag(-1)
                        ForEach(editor.groups, id: \.node) { Text($0.name).tag($0.node) }
                    }
                }
            }
            Section("Color") {
                ColorRow(current: item.face.colorHex, isCustom: item.isGroup ? group?.colorHex != nil : style.colorHex != nil, set: setColor)
            }
            Section("Icon") {
                IconGrid(current: item.face.iconImage == nil ? item.face.icon : nil, tint: Color(hex: item.face.colorHex)) { symbol in
                    if let id = faceID { editor.setStyle(id, "Icon") { $0.icon = symbol; $0.iconImage = nil } }
                    else { editor.editGroup(item.row.node, "Icon") { $0.icon = symbol } }
                }
                if let id = faceID { Button("Use My Own Picture…") { editor.chooseImage(for: id) } }
            }
            Section {
                if let id = faceID, !style.isEmpty {
                    Button("Restore Original Look") { editor.setStyle(id, "Restore Look") { $0 = FaceStyle() } }
                }
                if let g = group, !g.faces.isEmpty {
                    Button("Ungroup") { editor.change("Ungroup") { $0.nodes = LayoutEdit.ungroup(item.row.node, in: $0.nodes) } }
                }
                if let g = group, g.faces.isEmpty {
                    Text("Empty groups stay off the dial. Drag faces here, or pick this group in a face.").foregroundStyle(.secondary)
                }
                if let id = faceID, let script = FaceCatalog.pluginID(id), let file = editor.store.scanPlugins()[script] {
                    Button("Edit Script…") { NSWorkspace.shared.activateFileViewerSelecting([editor.store.paths.facesDirectory.appendingPathComponent(file.fileName)]) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setName(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = faceID {
            let original = editor.raw(id).name
            editor.setStyle(id, "Rename") { $0.name = t.isEmpty || t == original ? nil : t }
        } else if !t.isEmpty, t != group?.name {
            let free = LayoutEdit.freeGroupName(editor.config.nodes, base: t)
            editor.editGroup(item.row.node, "Rename") { $0.name = free }
        }
    }

    private func setColor(_ hex: UInt32?) {
        if let id = faceID { editor.setStyle(id, "Color") { $0.colorHex = hex } }
        else { editor.editGroup(item.row.node, "Color") { $0.colorHex = hex } }
    }
}

/// Applies on ⏎, on losing focus and when the window closes, not on every letter.
private struct NameField: View {
    @ObservedObject var editor: EditorModel
    var name: String
    var commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $text)
            .focused($focused)
            .onAppear { text = name }
            .onChange(of: name) { _, n in if !focused { text = n } }
            .onChange(of: text) { _, t in editor.pending = t == name ? nil : { commit(t) } }
            .onSubmit { editor.commitPending() }
            .onChange(of: focused) { _, now in if !now { editor.commitPending() } }
            .onDisappear { editor.commitPending() }
    }
}

private struct ColorRow: View {
    var current: UInt32
    var isCustom: Bool
    var set: (UInt32?) -> Void
    private static let swatches: [UInt32] = [0xFF6B5E, 0xFF9F43, 0xFACC15, 0x4ADE80, 0x2DD4BF, 0x5AC8FA, 0x3D7BFD, 0xBF5AF2, 0xFF6B8B, 0xC7C7CC]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.swatches, id: \.self) { hex in
                Button { set(hex) } label: {
                    Circle().fill(Color(hex: hex)).frame(width: 20, height: 20)
                        .overlay { if hex == current { Circle().strokeBorder(.primary, lineWidth: 2).padding(-3.5) } }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HexColor.format(hex))
            }
            ColorPicker("Other color", selection: Binding(get: { Color(hex: current) }, set: { c in
                guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
                func b(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
                set(b(n.redComponent) << 16 | b(n.greenComponent) << 8 | b(n.blueComponent))
            }), supportsOpacity: false).labelsHidden()
            Spacer(minLength: 0)
            if isCustom { Button("Reset") { set(nil) }.controlSize(.small) }
        }
    }
}

/// Searchable SF Symbols: a hand-picked set, and any other one by its exact name.
private struct IconGrid: View {
    var current: String?
    var tint: Color
    var pick: (String) -> Void
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let hits = q.isEmpty ? SymbolSet.names : SymbolSet.names.filter { $0.contains(q) || SymbolSet.words[$0]?.contains(q) == true }
        let exact = !q.isEmpty && !hits.contains(q) && NSImage(systemSymbolName: q, accessibilityDescription: nil) != nil
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search", text: $query, prompt: Text("Search, or type any SF Symbol name"))
                .labelsHidden().textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], spacing: 6) {
                    // What it has now comes first, so it is never a scroll away.
                    ForEach((exact ? [q] : []) + (q.isEmpty && current != nil ? [current!] + hits.filter { $0 != current } : hits), id: \.self) { name in
                        Button { pick(name) } label: {
                            Image(systemName: name).font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(name == current ? tint : .secondary)
                                .frame(width: 34, height: 30)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(name == current ? AnyShapeStyle(.black) : AnyShapeStyle(.quaternary.opacity(0.5))))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(name)
                        .accessibilityLabel(name)
                    }
                }
                if hits.isEmpty, !exact { Text("Nothing called “\(query)”.").foregroundStyle(.secondary).padding(.top, 12) }
            }
            .frame(height: 142)
        }
    }
}

/// Where the dial lives.
private struct DialOptions: View {
    @ObservedObject var editor: EditorModel

    var body: some View {
        HStack(spacing: 18) {
            Picker("Side", selection: Binding(get: { editor.config.side }, set: { s in editor.change("Side") { $0.side = s } })) {
                Text("Left").tag(DialSide.left); Text("Right").tag(DialSide.right)
            }
            .pickerStyle(.segmented).fixedSize()
            HStack(spacing: 6) {
                Text("Height").fixedSize()
                // Top of the slider = top of the screen would need a vertical one; left is up.
                Image(systemName: "arrow.up").font(.caption).foregroundStyle(.secondary)
                Slider(value: $editor.verticalPosition, in: 0...1).frame(minWidth: 70)
                Image(systemName: "arrow.down").font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Open at login", isOn: Binding(get: { editor.opensAtLogin }, set: { editor.opensAtLogin = $0 })).fixedSize()
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}
