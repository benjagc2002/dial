import AppKit
import SwiftUI

/// What the `+` menu can make from scratch.
enum CreateKind: String, Identifiable, CaseIterable {
    case ai, website, app, shortcut, counter, countdown

    var id: String { rawValue }
    static let forms: [CreateKind] = [.website, .app, .shortcut, .counter, .countdown]

    var title: String {
        switch self {
        case .ai: "Create with AI…"
        case .website: "Open a Website…"
        case .app: "Open an App…"
        case .shortcut: "Run a Shortcut…"
        case .counter: "Counter…"
        case .countdown: "Countdown…"
        }
    }

    var icon: String {
        switch self {
        case .ai: "text.bubble"
        case .website: "globe"
        case .app: "app.dashed"
        case .shortcut: "wand.and.stars"
        case .counter: "plus.circle"
        case .countdown: "calendar"
        }
    }

    var explanation: String {
        switch self {
        case .ai: ""
        case .website: "Click the middle of the dial and the page opens."
        case .app: "Click the middle of the dial and the app opens."
        case .shortcut: "Click the middle of the dial and the shortcut runs. Make shortcuts in Apple’s Shortcuts app."
        case .counter: "Click the middle of the dial to add one: coffees, push-ups, pages read."
        case .countdown: "How many days are left until a date, or how many have passed since."
        }
    }
}

/// One short form for every template.
struct TemplateForm: View {
    @ObservedObject var editor: EditorModel
    var kind: CreateKind
    @Environment(\.dismiss) private var dismiss

    @State var name = ""
    @State var address = ""
    @State private var appPath = ""
    @State private var shortcut = ""
    @State private var shortcuts: [String]?
    @State private var hasGoal = true
    @State private var goal = 8
    @State private var daily = true
    @State private var day = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetTitle(icon: kind.icon, title: String(kind.title.dropLast()), text: kind.explanation)
            Form {
                fields
                TextField("Name", text: $name, prompt: example(suggestedName.isEmpty ? namePrompt : suggestedName))
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .formStyle(.grouped).scrollDisabled(true)
            SheetButtons(cancel: { dismiss() }) {
                Button("Add to Dial", action: add).keyboardShortcut(.defaultAction).disabled(script == nil)
            }
        }
        .frame(width: 440).fixedSize()
        .task { if kind == .shortcut { await loadShortcuts() } }
    }

    @ViewBuilder private var fields: some View {
        switch kind {
        case .website:
            TextField("Address", text: $address, prompt: example("github.com/pulls"))
        case .app:
            LabeledContent("App") {
                HStack {
                    if !appPath.isEmpty {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: appPath)).resizable().frame(width: 18, height: 18)
                        Text(Self.appName(appPath)).foregroundStyle(.primary)
                    }
                    Button("Choose…", action: chooseApp)
                }
            }
        case .shortcut:
            if let shortcuts, !shortcuts.isEmpty {
                Picker("Shortcut", selection: $shortcut) {
                    if shortcut.isEmpty { Text("Choose one").tag("") }
                    ForEach(shortcuts, id: \.self) { Text($0).tag($0) }
                }
            } else if shortcuts == nil {
                LabeledContent("Shortcut") { ProgressView().controlSize(.small) }
            } else {
                LabeledContent("Shortcut") {
                    HStack { Text("You have none yet."); Button("Open Shortcuts") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) } }
                }
            }
        case .counter:
            Toggle("Start over every day", isOn: $daily)
            Toggle("Goal", isOn: $hasGoal)
            if hasGoal { Stepper(value: $goal, in: 1...1000) { LabeledContent("How many") { Text("\(goal)").monospacedDigit() } } }
        case .countdown:
            DatePicker("Date", selection: $day, displayedComponents: .date)
        case .ai: EmptyView()
        }
    }

    private var namePrompt: String {
        switch kind { case .counter: "Coffees"; case .countdown: "Vacation"; default: "" }
    }

    private func example(_ text: String) -> Text { Text(text).foregroundStyle(.tertiary) }

    /// What the face is called if nobody types a name.
    private var suggestedName: String {
        switch kind {
        case .website:
            guard let host = FaceTemplate.webAddress(address).flatMap({ URLComponents(string: $0)?.host }) else { return "" }
            let parts = (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host).split(separator: ".")
            return parts.count > 1 ? parts[parts.count - 2].capitalized : host
        case .app: return appPath.isEmpty ? "" : Self.appName(appPath)
        case .shortcut: return shortcut
        default: return ""
        }
    }

    private var script: FaceTemplate.Script? {
        let template: FaceTemplate = switch kind {
        case .website, .ai: .website(address)
        case .app: .app(path: appPath)
        case .shortcut: .shortcut(shortcut)
        case .counter: .counter(goal: hasGoal ? goal : nil, daily: daily)
        // The picker's day in the user's calendar, written as a plain Gregorian date.
        case .countdown: .countdown(Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day))
        }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return template.script(name: typed.isEmpty ? suggestedName : typed, taken: editor.takenIDs)
    }

    private func add() {
        guard let script else { return }
        do { try editor.install(fileName: script.fileName, code: script.code); dismiss() }
        catch { problem = error.localizedDescription }
    }

    private static func appName(_ path: String) -> String {
        FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url { appPath = url.path }
    }

    private func loadShortcuts() async {
        let out = await Task.detached { await ProcessRunner.run(executable: "/usr/bin/shortcuts", arguments: ["list"], timeout: 10) }.value
        shortcuts = String(decoding: out.stdout, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Ask any assistant for a script, bring the answer back, read it, try it, add it.
struct AIFaceView: View {
    @ObservedObject var editor: EditorModel
    @Environment(\.dismiss) private var dismiss

    enum Step: Equatable { case ask, review(AIFace.Draft), result(AIFace.Draft, FaceData) }

    @State var step = Step.ask
    @State var wish = ""
    @State private var copied = false
    @State private var problem: String?
    @State private var running = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch step {
            case .ask: ask
            case .review(let draft): review(draft)
            case .result(let draft, let face): result(draft, face)
            }
        }
        .frame(width: 560).fixedSize()
    }

    // MARK: 1. Ask

    private var ask: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetTitle(icon: CreateKind.ai.icon, title: "Create with AI", text: "Use the assistant you already have: Claude, ChatGPT, Gemini… Dial writes the question and reads the answer. It never talks to them for you.")
            VStack(alignment: .leading, spacing: 18) {
                StepRow(number: 1, title: "Say what you want") {
                    TextField("What it should show or do", text: $wish, prompt: Text("The price of the dollar today, with a chart of the last month"), axis: .vertical)
                        .labelsHidden().lineLimit(3, reservesSpace: true).textFieldStyle(.roundedBorder)
                        .onChange(of: wish) { copied = false }
                }
                StepRow(number: 2, title: "Copy the question and send it to your assistant") {
                    Button { put(AIFace.prompt(wish)); copied = true } label: {
                        Label(copied ? "Copied" : "Copy Question", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                StepRow(number: 3, title: "Copy its whole answer and come back") {
                    Button { paste() } label: { Label("Paste Answer", systemImage: "doc.on.clipboard") }
                    if let problem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                    else { Text("You will see the code before anything runs.").font(.callout).foregroundStyle(.secondary) }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            SheetButtons(cancel: { dismiss() }) { EmptyView() }
        }
    }

    private func paste() {
        switch AIFace.read(NSPasteboard.general.string(forType: .string) ?? "", description: wish, taken: editor.takenIDs) {
        case .success(let draft): problem = nil; step = .review(draft)
        case .failure(let p): problem = p.text
        }
    }

    // MARK: 2. Read it

    private func review(_ draft: AIFace.Draft) -> some View {
        let notes = AIFace.notes(draft.code)
        return VStack(alignment: .leading, spacing: 0) {
            SheetTitle(icon: "eye", title: "Read it before it runs", text: "This code will run on your Mac \(AIFace.every(draft.interval)), and it can do anything you can do. If something looks strange, ask your assistant or don’t run it.")
            CodeBox(code: draft.code).padding(.horizontal, 24).padding(.top, 16)
            VStack(alignment: .leading, spacing: 6) {
                if notes.isEmpty { Text("Nothing in it stands out. That is a quick look, not a guarantee.").foregroundStyle(.secondary) }
                ForEach(notes, id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(.primary) }
                if !notes.isEmpty { Text("Things worth a second look. Dial does not check that code is safe.").foregroundStyle(.secondary) }
            }
            .font(.callout).padding(.horizontal, 24).padding(.vertical, 14)
            SheetButtons(cancel: { dismiss() }, back: { step = .ask }) {
                if running { ProgressView().controlSize(.small) }
                // Not the default button: ⏎ must never run code by accident.
                Button("Run It Once") { tryOut(draft) }.disabled(running)
            }
        }
    }

    private func tryOut(_ draft: AIFace.Draft) {
        running = true
        Task {
            let face = await editor.tryOut(draft)
            running = false
            step = .result(draft, face)
        }
    }

    // MARK: 3. See it

    private func result(_ draft: AIFace.Draft, _ face: FaceData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = face.error {
                SheetTitle(icon: "exclamationmark.triangle", title: "It did not work", text: "Send this back to your assistant and paste the corrected answer.")
                Text(error).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
                    .padding(.horizontal, 24).padding(.vertical, 16)
                SheetButtons(cancel: { dismiss() }, back: { step = .review(draft) }) {
                    Button { paste() } label: { Text("Paste New Answer") }
                    Button(copied ? "Copied" : "Copy Problem") { put(AIFace.fix(draft, error: error)); copied = true }.keyboardShortcut(.defaultAction)
                }
                .onAppear { copied = false }
                if let problem { Text(problem).foregroundStyle(.red).padding([.horizontal, .bottom], 24) }
            } else {
                SheetTitle(icon: "checkmark.circle", title: "It works", text: "This is what it shows now. You can change its name, color and icon afterwards.")
                VStack(alignment: .leading, spacing: 14) {
                    // What the middle of the dial will say, then its card.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(face.value).font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        Text(face.caption).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                    }
                    PanelContent(face: face, children: [], actions: PanelActions())
                }
                    .padding(PanelMetrics.padding)
                    .frame(width: PanelMetrics.cardWidth)
                    .background(RoundedRectangle(cornerRadius: PanelMetrics.corner, style: .continuous).fill(.black))
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                if let problem { Text(problem).foregroundStyle(.red).padding(.horizontal, 24) }
                SheetButtons(cancel: { dismiss() }, back: { step = .review(draft) }) {
                    Button("Add to Dial") {
                        do { try editor.install(fileName: draft.fileName, code: draft.code); dismiss() } catch { problem = error.localizedDescription }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func put(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Pieces

private struct SheetTitle: View {
    var icon: String, title: String, text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold))
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24).padding(.top, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StepRow<Content: View>: View {
    var number: Int, title: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.headline).monospacedDigit().foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SheetButtons<Actions: View>: View {
    var cancel: () -> Void
    var back: (() -> Void)?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack {
            if let back { Button("Back", action: back) }
            Spacer()
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            actions
        }
        .padding(.horizontal, 24).padding(.bottom, 20).padding(.top, 4)
    }
}

private struct CodeBox: View {
    var code: String

    var body: some View {
        ScrollView {
            Text(code).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .frame(height: 280)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
    }
}
