import AppKit
import SwiftUI

/// Borderless, non-activating, never-key panel. Never steals focus.
class EdgePanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A panel that hosts one SwiftUI view and resizes to fit it (the knob pill).
@MainActor
final class FloatingPanel {
    let panel = EdgePanel(size: NSSize(width: 10, height: 10))
    private let host = ClickThroughHostingView(rootView: AnyView(EmptyView()))
    private(set) var isVisible = false

    init() {
        panel.contentView = host
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
    }

    var frame: NSRect { panel.frame }

    func show<V: View>(_ view: V, interactive: Bool = false) {
        host.rootView = AnyView(view)
        host.layoutSubtreeIfNeeded()
        panel.setContentSize(host.fittingSize)
        panel.ignoresMouseEvents = !interactive
    }

    var fittingSize: NSSize { host.fittingSize }

    func place(origin: NSPoint) { panel.setFrameOrigin(origin) }

    func fadeIn(duration: TimeInterval = 0.16) {
        isVisible = true
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            panel.animator().alphaValue = 1
        }
    }

    func fadeOut(duration: TimeInterval = 0.12) {
        guard isVisible else { return }
        isVisible = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isVisible else { return }
                self.panel.orderOut(nil)
            }
        })
    }
}

/// Hosting view whose first click is not swallowed: the panel is never key, so a plain NSHostingView would
/// need two clicks on a button.
final class ClickThroughHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Hosting view that forwards pointer input to the controller instead of SwiftUI.
final class DialHostingView: NSHostingView<DialView> {
    weak var controller: DialController?

    required init(rootView: DialView) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Window-local, top-left-origin coordinates of an event.
    func topLeftPoint(of event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return dialPoint(p)
    }

    /// View point → dial coordinates (the left dial is mirrored).
    private func dialPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: controller?.model.side == .left ? bounds.width - p.x : p.x, y: isFlipped ? p.y : bounds.height - p.y)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Outside the silhouette the panel should be transparent to the pointer.
        let local = convert(point, from: superview)
        let p = dialPoint(local)
        let open = controller?.model.hovering ?? false
        return DialMetrics.pointerHits(p, open: open) ? self : nil
    }

    override func scrollWheel(with event: NSEvent) { controller?.scroll(event) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { controller?.showMenu(event, in: self) }
        else { controller?.mouseDown(at: topLeftPoint(of: event)) }
    }
    override func mouseUp(with event: NSEvent) { controller?.mouseUp() }
    override func rightMouseDown(with event: NSEvent) { controller?.showMenu(event, in: self) }
}
