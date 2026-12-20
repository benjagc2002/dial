import AppKit
import SwiftUI

/// Owns the panels, the pointer tracking and the rotate / snap / enter / back / knob / bubble state machine.
@MainActor
final class DialController: NSObject {
    let model = DialModel()
    private let settings = DialSettings()
    private lazy var store = FaceStore(model: model, settings: settings)

    private let panel = EdgePanel(size: DialMetrics.windowSize)
    private var host: DialHostingView!
    private let bubble = FloatingPanel()
    private let adjustPill = FloatingPanel()
    private let crumbPill = FloatingPanel()

    private var monitors: [Any] = []
    private var closeTimer: Timer?
    private var settleTimer: Timer?
    private var bubbleShowTimer: Timer?
    private var bubbleHideTimer: Timer?
    private var clearPreviousTimer: Timer?
    private var optionTimer: Timer?
    private var bubbleVisible = false
    private var stepRemainder = 0.0
    private var adjustTouched = false

    // MARK: Lifecycle

    func start() {
        refreshMotionPolicy()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refreshMotionPolicy),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        host = DialHostingView(rootView: DialView(model: model))
        host.controller = self
        host.frame = NSRect(origin: .zero, size: DialMetrics.windowSize)
        panel.contentView = host
        panel.ignoresMouseEvents = true   // toggled on while the pointer is over the silhouette

        positionPanel()
        panel.orderFrontRegardless()

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            Task { @MainActor in self?.pointerMoved() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            self?.pointerMoved(); return e
        }) { monitors.append(l) }
        // ⏎ and esc while the pointer is on the dial. Delivered only if the user granted Accessibility access;
        // everything also works with the pointer alone.
        if let k = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            let code = e.keyCode
            Task { @MainActor in self?.key(code) }
        }) { monitors.append(k) }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        store.start()
    }

    @objc private func refreshMotionPolicy() {
        model.motion = MotionPolicy(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    @objc private func screensChanged() { positionPanel() }

    /// `dial://…` URLs.
    func handle(url: URL) {
        guard url.scheme?.lowercased() == "dial" else { return }
        let what = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }.joined(separator: "/")
        store.runInternal(what)
    }

    // MARK: Geometry

    private var screen: NSScreen? { NSScreen.screens.first }   // the primary display (menu bar)

    private func positionPanel() {
        guard let frame = screen?.frame else { return }
        let size = DialMetrics.windowSize
        let margin: CGFloat = 8
        let free = frame.height - size.height - 2 * margin
        // verticalPosition 0 = top, 1 = bottom.
        let y = frame.maxY - margin - size.height - free * CGFloat(settings.verticalPosition)
        panel.setFrame(NSRect(x: frame.maxX - size.width, y: y, width: size.width, height: size.height), display: true)
        layoutOverlays()
    }

    /// Screen (bottom-left origin) point → panel-local (top-left origin) point.
    private func localPoint(_ screenPoint: NSPoint) -> CGPoint {
        CGPoint(x: screenPoint.x - panel.frame.minX, y: panel.frame.maxY - screenPoint.y)
    }

    private func pointerOnDial(_ screenPoint: NSPoint) -> Bool {
        // Collapsed: a thin strip on the screen edge opens it. Open: the silhouette plus a little slack keeps it open.
        DialMetrics.pointerHits(localPoint(screenPoint), open: model.hovering)
    }

    private func pointerOnBubble(_ screenPoint: NSPoint) -> Bool {
        bubbleVisible && bubble.frame.insetBy(dx: -6, dy: -6).contains(screenPoint)
    }

    // MARK: Pointer

    func pointerMoved() {
        let loc = NSEvent.mouseLocation
        let onDial = pointerOnDial(loc)
        panel.ignoresMouseEvents = !(onDial || model.hovering)
        if onDial {
            closeTimer?.invalidate(); closeTimer = nil
            if !model.hovering { model.hovering = true; layoutOverlays() }
        } else if model.hovering, closeTimer == nil, !pointerOnBubble(loc) {
            // Linger a moment so a pointer that slips off the rim doesn't slam it shut.
            closeTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.closeTimer = nil
                    if !self.pointerOnDial(NSEvent.mouseLocation), !self.pointerOnBubble(NSEvent.mouseLocation) {
                        self.closeDial()
                    }
                }
            }
        }
        if onDial || pointerOnBubble(loc) {
            bubbleHideTimer?.invalidate()
            bubbleHideTimer = nil
        } else if bubbleVisible, bubbleHideTimer == nil {
            bubbleHideTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.hideBubble() }
            }
        }
        if !onDial { bubbleShowTimer?.invalidate(); bubbleShowTimer = nil }
    }

    /// The pointer left for good: commit a knob in use, leave the group, close.
    private func closeDial() {
        if model.adjustSession != nil, model.adjusting { commitAdjust() }
        if model.nav.inGroup { leaveGroup(animated: false) }
        model.hovering = false
        panel.ignoresMouseEvents = true
        hideBubble()
        layoutOverlays()
    }

    // MARK: Keys

    private func key(_ code: UInt16) {
        guard model.hovering else { return }
        switch code {
        case 53:   // esc
            if model.nav.inGroup { leaveGroup(animated: true) } else { hideBubble() }
        case 36, 76:   // return, enter
            if bubbleVisible { activateFace() } else if model.nav.canEnter { enterGroup() }
        default: break
        }
    }

    // MARK: Scroll: rotation, knob

    func scroll(_ event: NSEvent) {
        let precise = event.hasPreciseScrollingDeltas
        if event.modifierFlags.contains(.option) || model.adjusting {
            if scrollKnob(event, precise: precise) { return }
        }
        let delta = DialRotation.positionDelta(scrollDeltaY: Double(event.scrollingDeltaY), precise: precise)
        guard delta != 0, !model.adjusting else { return }
        hideBubble()
        bubbleShowTimer?.invalidate()
        settleTimer?.invalidate()

        let old = model.nav.position
        let before = model.snapshot
        var next = model.nav
        let outcome = next.scroll(by: delta)
        if outcome == .exitedGroup {
            model.nav = next
            transitionLevel(direction: -1, previous: before)
            haptic(times: 1, pulseFor: model.activeFace?.id)
            return
        }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { model.nav = next }
        haptic(times: DialRotation.detentsCrossed(from: old, to: next.position),
               pulseFor: DialRotation.crossedDetent(from: old, to: next.position) != nil ? activeID(at: next.position) : nil)
        layoutOverlays()
        settleTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.snap() }
        }
    }

    private func activeID(at position: Double) -> String? {
        let faces = model.faces
        guard !faces.isEmpty else { return nil }
        let i = model.nav.inGroup ? max(0, min(faces.count - 1, Int(position.rounded()))) : DialRotation.nearestFace(position: position, count: faces.count)
        return faces[i].id
    }

    private func snap() {
        var next = model.nav
        let old = next.position
        next.snap()
        animateNav(to: next, haptics: DialRotation.detentsCrossed(from: old, to: next.position))
    }

    private func animateNav(to next: DialNavigator, haptics: Int) {
        if model.motion.snapIsInstant {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { model.nav = next }
        } else {
            withAnimation(model.motion.snapAnimation) { model.nav = next }
        }
        haptic(times: haptics, pulseFor: haptics > 0 ? activeID(at: next.position) : nil)
        layoutOverlays()
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.didSettle() }
        }
    }

    private func didSettle() {
        guard model.hovering, !model.adjusting else { return }
        bubbleShowTimer?.invalidate()
        bubbleShowTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.hovering, !self.model.adjusting else { return }
                self.showBubble()
            }
        }
    }

    /// Haptic tick(s); the ring pulse of the face landing on the pointer fires in the same instant.
    private func haptic(times: Int, pulseFor faceID: String? = nil) {
        guard times > 0 else { return }
        if let faceID { model.firePulse(faceID) }
        let performer = NSHapticFeedbackManager.defaultPerformer
        performer.perform(.alignment, performanceTime: .now)
        if times > 1 {
            for i in 1..<min(times, 3) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(i)) {
                    performer.perform(.alignment, performanceTime: .now)
                }
            }
        }
    }

    // MARK: Knob (⌥ + scroll)

    /// Returns true when the event was consumed by the knob.
    private func scrollKnob(_ event: NSEvent, precise: Bool) -> Bool {
        if !model.adjusting {
            guard let face = model.activeFace, let spec = face.adjust else { return false }
            beginAdjust(face: face, spec: spec)
        }
        guard var session = model.adjustSession else { return true }
        let r = AdjustStepper.steps(scrollDeltaY: Double(event.scrollingDeltaY), precise: precise, remainder: stepRemainder)
        stepRemainder = r.remainder
        guard r.steps != 0 else { return true }
        var spec = session.spec
        spec.value = session.value
        let value = AdjustStepper.apply(spec, steps: r.steps)
        adjustTouched = true
        if value != session.value {
            session.value = value
            model.adjustSession = session
            haptic(times: 1)
        }
        return true
    }

    private func beginAdjust(face: FaceData, spec: AdjustSpec) {
        hideBubble()
        bubbleShowTimer?.invalidate()
        settleTimer?.invalidate()
        stepRemainder = 0
        adjustTouched = false
        model.adjustSession = AdjustSession(faceID: face.id, faceName: face.name, colorHex: face.colorHex, spec: spec,
                                            value: spec.value, hint: face.adjustHint ?? "release ⌥ to apply")
        withAnimation(model.motion.levelAnimation) { model.adjusting = true }
        haptic(times: 1)
        layoutOverlays()
        optionTimer?.invalidate()
        optionTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !NSEvent.modifierFlags.contains(.option) { self.commitAdjust() }
            }
        }
    }

    private func commitAdjust() {
        optionTimer?.invalidate(); optionTimer = nil
        guard model.adjusting, let session = model.adjustSession else { return }
        withAnimation(model.motion.levelAnimation) { model.adjusting = false }
        if adjustTouched { store.commitAdjust(faceID: session.faceID, value: session.value); haptic(times: 1) }
        layoutOverlays()
    }

    // MARK: Groups

    private func enterGroup() {
        guard model.nav.canEnter else { return }
        hideBubble()
        settleTimer?.invalidate()
        let before = model.snapshot
        var next = model.nav
        guard next.enter() else { return }
        model.nav = next
        transitionLevel(direction: 1, previous: before)
        haptic(times: 1, pulseFor: model.activeFace?.id)
    }

    private func leaveGroup(animated: Bool) {
        guard model.nav.inGroup else { return }
        hideBubble()
        settleTimer?.invalidate()
        let before = model.snapshot
        var next = model.nav
        next.back()
        model.nav = next
        if animated { transitionLevel(direction: -1, previous: before) } else { layoutOverlays() }
        if animated { haptic(times: 1, pulseFor: model.activeFace?.id) }
    }

    /// Cross-fades from `previous` (the level just left) to the current one.
    private func transitionLevel(direction: Double, previous: LevelSnapshot) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            model.previous = previous
            model.levelDirection = direction
            model.blend = 0
        }
        withAnimation(model.motion.levelAnimation) { model.blend = 1 }
        clearPreviousTimer?.invalidate()
        clearPreviousTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.model.previous = nil }
        }
        layoutOverlays()
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.didSettle() }
        }
    }

    // MARK: Click

    func mouseDown(at point: CGPoint) {
        if model.nav.inGroup, DialLayout.hitsChevron(point) { leaveGroup(animated: true); return }
        model.pressedFace = faceIndex(at: point)
        click(at: point)
    }

    func mouseUp() { model.pressedFace = nil }

    private func faceIndex(at point: CGPoint) -> Int? {
        let faces = model.faces
        let count = faces.count
        let inGroup = model.nav.inGroup
        let position = model.nav.position
        let slots: [(offset: Double, visibility: Double)] = (0..<count).map { i in
            if inGroup {
                let d = DialRotation.groupSlotOffset(face: i, position: position)
                return (d, DialRotation.groupVisibility(offset: d))
            }
            let d = DialRotation.slotOffset(face: i, position: position, count: count)
            return (d, DialRotation.visibility(offset: d, count: count))
        }
        let step = inGroup ? 40.0 : DialRotation.stepDegrees(count: count)
        return DialLayout.faceIndex(at: point, slots: slots, step: step)
    }

    func click(at point: CGPoint) {
        guard let face = faceIndex(at: point) else { return }
        if face == model.activeIndex {
            if model.nav.canEnter { enterGroup() }
            else { bubbleVisible ? hideBubble() : showBubble() }
        } else {
            hideBubble()
            var next = model.nav
            let target = next.target(forFace: face)
            let old = next.position
            next.set(position: target)
            animateNav(to: next, haptics: max(1, DialRotation.detentsCrossed(from: old, to: target)))
        }
    }

    // MARK: Bubble

    private func showBubble() {
        guard let face = model.activeFace, !model.adjusting else { return }
        bubbleHideTimer?.invalidate(); bubbleHideTimer = nil
        bubble.show(BubbleView(face: face, onAction: { [weak self] in self?.activateFace() }), interactive: true)
        bubbleVisible = true
        layoutOverlays()
        bubble.fadeIn()
    }

    private func hideBubble() {
        bubbleHideTimer?.invalidate(); bubbleHideTimer = nil
        guard bubbleVisible else { return }
        bubbleVisible = false
        bubble.fadeOut()
    }

    /// The bubble's button (or ⏎): enter a group, or run the face's action.
    private func activateFace() {
        guard let face = model.activeFace else { return }
        if face.isGroup { hideBubble(); enterGroup(); return }
        guard let action = face.action else { return }
        hideBubble()
        store.run(action)
        // A face's own state usually changes right after its action (timer started, track paused…).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.store.refresh(face.id) }
    }

    // MARK: Overlays (bubble, pills)

    private func layoutOverlays() {
        guard let frame = screen?.frame else { return }
        let inset = BubbleMetrics.trailingInset
        let centerY = panel.frame.midY

        if bubbleVisible, let face = model.activeFace {
            bubble.show(BubbleView(face: face, onAction: { [weak self] in self?.activateFace() }), interactive: true)
            let size = bubble.fittingSize
            var y = centerY - size.height / 2
            y = max(frame.minY + 8, min(frame.maxY - 8 - size.height, y))
            bubble.place(origin: NSPoint(x: frame.maxX - inset + BubbleMetrics.shadowPadding - size.width, y: y))
        }

        if model.adjusting, let session = model.adjustSession, model.hovering {
            adjustPill.show(PillView(style: .option(AdjustStepper.stepLabel(session.spec))))
            let size = adjustPill.fittingSize
            adjustPill.place(origin: NSPoint(x: frame.maxX - inset + BubbleMetrics.pillPadding - size.width, y: centerY - size.height / 2))
            if !adjustPill.isVisible { adjustPill.fadeIn() }
        } else if adjustPill.isVisible { adjustPill.fadeOut() }

        if model.nav.inGroup, model.hovering, let crumb = model.breadcrumb {
            crumbPill.show(PillView(style: .breadcrumb(crumb)))
            let size = crumbPill.fittingSize
            crumbPill.place(origin: NSPoint(x: frame.maxX - inset + BubbleMetrics.pillPadding - size.width,
                                            y: panel.frame.maxY - size.height - 6))
            if !crumbPill.isVisible { crumbPill.fadeIn() }
        } else if crumbPill.isVisible { crumbPill.fadeOut() }
    }

    // MARK: Context menu

    func showMenu(_ event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let error = store.configError {
            let item = NSMenuItem(title: "⚠︎ \(error)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(.separator())
        }
        menu.addItem(item("Refresh", #selector(menuRefresh)))
        menu.addItem(item("Edit config…", #selector(menuEditConfig)))
        menu.addItem(item("Open faces folder", #selector(menuOpenFaces)))
        menu.addItem(item("Reload", #selector(menuReload)))

        let pos = NSMenuItem(title: "Vertical position", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (title, value) in [("Top", 0.0), ("Upper", 0.25), ("Center", 0.5), ("Lower", 0.75), ("Bottom", 1.0)] {
            let i = item(title, #selector(menuPosition(_:)))
            i.representedObject = value
            if abs(settings.verticalPosition - value) < 0.01 { i.state = .on }
            sub.addItem(i)
        }
        sub.addItem(.separator())
        let up = item("Nudge up", #selector(menuNudge(_:))); up.representedObject = -0.05
        let down = item("Nudge down", #selector(menuNudge(_:))); down.representedObject = 0.05
        sub.addItem(up); sub.addItem(down)
        pos.submenu = sub
        menu.addItem(pos)

        menu.addItem(.separator())
        menu.addItem(item("Quit Dial", #selector(menuQuit)))
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func menuRefresh() { store.refreshAll() }
    @objc private func menuReload() { store.reloadConfig() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func menuEditConfig() {
        store.paths.bootstrap()
        NSWorkspace.shared.open(store.paths.configFile)
    }
    @objc private func menuOpenFaces() {
        store.paths.bootstrap()
        NSWorkspace.shared.open(store.paths.facesDirectory)
    }
    @objc private func menuPosition(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? Double else { return }
        settings.verticalPosition = v
        positionPanel()
    }
    @objc private func menuNudge(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? Double else { return }
        settings.verticalPosition += d
        positionPanel()
    }
}
