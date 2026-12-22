import AppKit
import Combine
import SwiftUI

/// First launch: an app without a window or a Dock icon has to say where it is. The real dial is the tutorial.
@MainActor
final class WelcomeWindow: NSObject, NSWindowDelegate {
    var onCustomize: (() -> Void)?
    /// Called often while the window is open: with Dial in front, macOS does not report every pointer move.
    var onTick: (() -> Void)?
    private let editor: EditorModel
    private let tour: WelcomeTour
    private var window: NSWindow?
    private var timer: Timer?

    init(editor: EditorModel, model: DialModel) {
        self.editor = editor
        tour = WelcomeTour(model: model)
        super.init()
    }

    func open() {
        EditorWindow.installMenu()
        editor.load()
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Welcome to Dial"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: WelcomeView(editor: editor, tour: tour,
                                                                customize: { [weak self] in self?.window?.close(); self?.onCustomize?() },
                                                                done: { [weak self] in self?.window?.close() }))
            w.delegate = self
            w.center()
            window = w
        }
        tour.restart()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in Task { @MainActor in self?.onTick?() } }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { timer?.invalidate(); timer = nil }
}

/// Ticks each step when it really happens on the dial.
@MainActor
final class WelcomeTour: ObservableObject {
    @Published var opened = false
    @Published var turned = false
    @Published var adjusted = false
    private var watching: Set<AnyCancellable> = []
    private let model: DialModel

    init(model: DialModel) {
        self.model = model
        model.$hovering.sink { [weak self] in if $0 { self?.opened = true } }.store(in: &watching)
        model.$nav.map(\.activeIndex).removeDuplicates().dropFirst().sink { [weak self] _ in
            if self?.model.hovering == true { self?.turned = true }
        }.store(in: &watching)
        model.$adjusting.sink { [weak self] in if $0 { self?.adjusted = true } }.store(in: &watching)
    }

    func restart() { opened = false; turned = false; adjusted = false }
}

struct WelcomeView: View {
    @ObservedObject var editor: EditorModel
    @ObservedObject var tour: WelcomeTour
    var customize: () -> Void
    var done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                Text("Dial lives on the \(editor.config.side.rawValue) edge of your screen").font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text("Move the pointer there and try it:").foregroundStyle(.secondary)
            }
            .padding(.top, 34).padding(.horizontal, 28)

            Form {
                Section {
                    TourStep(done: tour.opened, icon: "cursorarrow.motionlines", title: "Point at the edge", text: "It opens, and closes when you leave.")
                    TourStep(done: tour.turned, icon: "dial.medium", title: "Turn it", text: "Scroll with two fingers, or with the wheel.")
                    TourStep(done: tour.adjusted, icon: "option", title: "Set the timer", text: "With Focus in front, hold ⌥ and scroll. Let go to start.")
                }
                Section {
                    if !MusicProvider.installed.isEmpty {
                        face("music", "Music", "See and control Spotify or Apple Music.", icon: "music.note")
                    }
                    face("meeting", "Next meeting", "Your calendar, with the link to join.", icon: "calendar")
                } header: { Text("Want these too?") } footer: {
                    Text("macOS will ask for your permission. What Dial reads stays on this Mac.").foregroundStyle(.secondary)
                }
                Section { Toggle("Open Dial at login", isOn: Binding(get: { editor.opensAtLogin }, set: { editor.opensAtLogin = $0 })) }
            }
            .formStyle(.grouped).scrollDisabled(true)

            HStack {
                Text("Right-click the dial to come back here.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Customize…", action: customize)
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.bottom, 20)
        }
        .frame(width: 480).fixedSize()
    }

    private func face(_ id: String, _ title: String, _ text: String, icon: String) -> some View {
        Toggle(isOn: Binding(get: { editor.config.allFaceIDs.contains(id) },
                             set: { on in editor.change(on ? "Add Face" : "Remove") { $0.nodes = LayoutEdit.set(id, on: on, in: $0.nodes) } })) {
            Label { VStack(alignment: .leading, spacing: 1) { Text(title); Text(text).font(.callout).foregroundStyle(.secondary) } } icon: {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
        }
    }
}

private struct TourStep: View {
    var done: Bool, icon: String, title: String, text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.secondary).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) { Text(title); Text(text).font(.callout).foregroundStyle(.secondary) }
            Spacer()
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityLabel(done ? "Done" : "Not yet")
        }
        .animation(.snappy, value: done)
    }
}
