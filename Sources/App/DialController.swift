import AppKit
import Combine
import SwiftUI

/// Owns the panels, the pointer tracking and the rotate / snap / knob / panel state machine.
@MainActor
final class DialController: NSObject {
    let model = DialModel()
    private let settings = DialSettings()
    private lazy var store = FaceStore(model: model, settings: settings)

    private let panel = EdgePanel(size: DialMetrics.windowSize)
    private var host: DialHostingView!
    /// The card beside the dial: a fixed transparent window; the card moves and grows inside it.
    private let cardPanel = EdgePanel(size: PanelMetrics.windowSize)
    private let adjustPill = FloatingPanel()

    private var monitors: [Any] = []
    private var sideObserver: AnyCancellable?
    private var closeTimer: Timer?
    private var settleTimer: Timer?
    private var panelShowTimer: Timer?
    private var panelUnmountTimer: Timer?
    private var hoverTimer: Timer?
    private var cardHeight: CGFloat = 160
    private var shownUntil = Date.distantPast
    /// The editor is open: the dial stays out as its live preview.
    private var pinned = false
    private lazy var editor = EditorWindow(store: store, model: model, settings: settings)
    private lazy var welcome = WelcomeWindow(editor: editor.editor, model: model)
    private var optionTimer: Timer?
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

        let card = ClickThroughHostingView(rootView: AnyView(PanelRoot(model: model, actions: panelActions())))
        card.sizingOptions = []
        card.frame = NSRect(origin: .zero, size: PanelMetrics.windowSize)
        cardPanel.contentView = card
        cardPanel.ignoresMouseEvents = true   // off only while the pointer is over the card

        positionPanel()
        panel.orderFrontRegardless()

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseUp]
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
        let firstLaunch = store.paths.isFirstLaunch
        store.start()
        sideObserver = model.$side.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.positionPanel() }
        }
        editor.onPreview = { [weak self] in self?.preview($0) }
        editor.onMove = { [weak self] in self?.positionPanel() }
        welcome.onCustomize = { [weak self] in self?.editor.open() }
        welcome.onTick = { [weak self] in self?.pointerMoved() }
        if firstLaunch { welcome.open() }
    }

    @objc private func refreshMotionPolicy() {
        model.motion = MotionPolicy(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    @objc private func screensChanged() { positionPanel() }

    /// `dial://…` URLs.
    func handle(url: URL) {
        guard url.scheme?.lowercased() == "dial" else { return }
        let what = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }.joined(separator: "/")
        let parts = what.split(separator: "/", maxSplits: 1).map(String.init)
        switch parts.first?.lowercased() {
        case "customize": customize()
        case "welcome": welcome.open()
        case "show": show(face: parts.count > 1 ? parts[1] : nil)
        default: store.runInternal(what)
        }
    }

    func customize() { editor.open() }

    /// `dial://show/<face>`: opens on that face for a few seconds (for keyboard shortcuts); the pointer keeps it open.
    private func show(face name: String?) {
        if let name = name?.lowercased() {
            guard let i = model.faces.firstIndex(where: { $0.id.lowercased() == name || $0.name.lowercased() == name }) else { return }
            var next = model.nav
            next.set(position: next.target(forFace: i))
            animateNav(to: next, haptics: 0)
        }
        shownUntil = Date().addingTimeInterval(5)
        model.hovering = true
        showPanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.05) { [weak self] in self?.pointerMoved() }
    }

    /// What the editor is looking at: that face, or that child of a group. nil unpins.
    private func preview(_ target: EditorWindow.Preview?) {
        guard let target else {
            pinned = false
            pointerMoved()
            return
        }
        pinned = true
        model.hovering = true
        if model.faces.indices.contains(target.node), target.node != model.activeIndex {
            var next = model.nav
            next.set(position: next.target(forFace: target.node))
            animateNav(to: next, haptics: 0)
        }
        showPanel()
        model.panelRoute = target.child.map { .child($0) } ?? .face
    }

    // MARK: Geometry

    private var onLeft: Bool { model.side == .left }
    private var screen: NSScreen? { NSScreen.screens.first }   // the primary display (menu bar)

    private func positionPanel() {
        guard let frame = screen?.frame else { return }
        let size = DialMetrics.windowSize
        let margin: CGFloat = 8
        let free = frame.height - size.height - 2 * margin
        // verticalPosition 0 = top, 1 = bottom.
        let y = frame.maxY - margin - size.height - free * CGFloat(settings.verticalPosition)
        panel.setFrame(NSRect(x: onLeft ? frame.minX : frame.maxX - size.width, y: y, width: size.width, height: size.height), display: true)
        let card = PanelMetrics.windowSize
        let centre = panel.frame.midY
        let cardY = max(frame.minY, min(frame.maxY - card.height, centre - card.height / 2))
        let cardX = onLeft ? frame.minX + PanelMetrics.trailingInset - PanelMetrics.margin
                           : frame.maxX - PanelMetrics.trailingInset + PanelMetrics.margin - card.width
        cardPanel.setFrame(NSRect(x: cardX, y: cardY,
                                  width: card.width, height: card.height), display: true)
        model.panelAnchorY = cardY + card.height - centre
        layoutOverlays()
    }

    /// Screen (bottom-left origin) point → dial coordinates (top-left origin, edge on the right: the left dial is the
    /// same dial mirrored).
    private func localPoint(_ screenPoint: NSPoint) -> CGPoint {
        CGPoint(x: onLeft ? panel.frame.maxX - screenPoint.x : screenPoint.x - panel.frame.minX, y: panel.frame.maxY - screenPoint.y)
    }

    private func pointerOnDial(_ screenPoint: NSPoint) -> Bool {
        // Collapsed: a thin strip on the screen edge opens it. Open: the silhouette plus a little slack keeps it open.
        DialMetrics.pointerHits(localPoint(screenPoint), open: model.hovering)
    }

    /// The card's rectangle on screen (bottom-left origin), wherever it currently sits in its window.
    private var cardRect: NSRect {
        let w = cardPanel.frame
        let mid = PanelLayout.cardCentre(anchor: model.panelAnchorY, cardHeight: cardHeight, windowHeight: w.height, margin: 10)
        return NSRect(x: w.minX + PanelMetrics.margin, y: w.maxY - mid - cardHeight / 2, width: PanelMetrics.cardWidth, height: cardHeight)
    }

    private func pointerOnCard(_ screenPoint: NSPoint, slack: CGFloat = 0) -> Bool {
        model.panelVisible && cardRect.insetBy(dx: -slack, dy: -slack).contains(screenPoint)
    }

    /// On the dial, on the card, or dragging a slider that started there.
    private func pointerKeepsOpen(_ p: NSPoint) -> Bool {
        pinned || Date() < shownUntil || pointerOnDial(p) || pointerOnCard(p, slack: 12) || (model.panelVisible && !cardPanel.ignoresMouseEvents && NSEvent.pressedMouseButtons != 0)
    }

    // MARK: Pointer

    func pointerMoved() {
        let loc = NSEvent.mouseLocation
        let onDial = pointerOnDial(loc)
        panel.ignoresMouseEvents = !onDial
        // Never change hands in the middle of a drag.
        if NSEvent.pressedMouseButtons == 0 { cardPanel.ignoresMouseEvents = !pointerOnCard(loc) }
        if onDial, !model.hovering { model.hovering = true; layoutOverlays() }
        if onDial || pointerOnCard(loc) { shownUntil = .distantPast }   // from here on the pointer decides
        if model.hovering {
            if pointerKeepsOpen(loc) {
                closeTimer?.invalidate(); closeTimer = nil
            } else if closeTimer == nil {
                // Linger a moment so a pointer that slips off the rim doesn't slam it shut.
                closeTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.closeTimer = nil
                        if !self.pointerKeepsOpen(NSEvent.mouseLocation) { self.closeDial() }
                    }
                }
            }
        }
        guard onDial else {
            panelShowTimer?.invalidate(); panelShowTimer = nil
            hover(nil)
            return
        }
        let p = localPoint(loc)
        // Brushing the screen edge (a scroll bar, a hot corner) opens the dial but not the card: that takes moving
        // onto the dial, or turning it.
        if !model.panelVisible, !model.adjusting, panelShowTimer == nil, DialMetrics.edgePoint.x - p.x > 14 { schedulePanel(after: 0.3) }
        hover(faceIndex(at: p))
    }

    private func hover(_ index: Int?) {
        let target = index == model.activeIndex ? nil : index
        guard target != nil else { hoverTimer?.invalidate(); hoverTimer = nil; if model.hoveredFace != nil { model.hoveredFace = nil }; return }
        guard target != model.hoveredFace else { return }
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: model.hoveredFace == nil ? 0.12 : 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.hovering, self.pointerOnDial(NSEvent.mouseLocation) else { return }
                self.model.hoveredFace = target
            }
        }
    }

    /// The pointer left for good: commit a knob in use, close.
    private func closeDial() {
        if model.adjustSession != nil, model.adjusting { commitAdjust() }
        model.hovering = false
        panel.ignoresMouseEvents = true
        hover(nil)
        hidePanel()
        layoutOverlays()
    }

    // MARK: Keys

    private func key(_ code: UInt16) {
        guard model.hovering else { return }
        switch code {
        case 53:   // esc
            if model.panelRoute != .face { model.panelRoute = .face } else { hidePanel() }
        case 36, 76:   // return, enter
            if model.panelVisible, let face = model.panelChild ?? model.activeFace { activate(face) } else { showPanel() }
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
        settleTimer?.invalidate()
        hover(nil)

        let old = model.nav.position
        let wasActive = model.activeIndex
        var next = model.nav
        next.scroll(by: delta)
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { model.nav = next }
        if model.activeIndex != wasActive { model.panelRoute = .face }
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
        return faces[DialRotation.nearestFace(position: position, count: faces.count)].id
    }

    private func snap() {
        var next = model.nav
        let old = next.position
        next.snap()
        animateNav(to: next, haptics: DialRotation.detentsCrossed(from: old, to: next.position))
    }

    private func animateNav(to next: DialNavigator, haptics: Int) {
        if next.activeIndex != model.activeIndex { model.panelRoute = .face }
        if model.motion.snapIsInstant {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { model.nav = next }
        } else {
            withAnimation(model.motion.snapAnimation) { model.nav = next }
        }
        haptic(times: haptics, pulseFor: haptics > 0 ? activeID(at: next.position) : nil)
        layoutOverlays()
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.didSettle() }
        }
    }

    private func didSettle() { if model.hovering, !model.adjusting, !model.panelVisible { schedulePanel(after: 0.05) } }

    private func schedulePanel(after delay: TimeInterval) {
        panelShowTimer?.invalidate()
        panelShowTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.panelShowTimer = nil
                if self.model.hovering, !self.model.adjusting { self.showPanel() }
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
        hidePanel()
        hover(nil)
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
        if model.hovering { schedulePanel(after: 0.35) }
        layoutOverlays()
    }

    // MARK: Click

    func mouseDown(at point: CGPoint) {
        model.pressedFace = faceIndex(at: point)
        click(at: point)
    }

    func mouseUp() { model.pressedFace = nil }

    private func faceIndex(at point: CGPoint) -> Int? {
        let faces = model.faces
        let count = faces.count
        let position = model.nav.position
        let slots: [(offset: Double, visibility: Double)] = (0..<count).map { i in
            let d = DialRotation.slotOffset(face: i, position: position, count: count)
            return (d, DialRotation.visibility(offset: d, count: count))
        }
        let step = DialRotation.stepDegrees(count: count)
        return DialLayout.faceIndex(at: point, slots: slots, step: step)
    }

    func click(at point: CGPoint) {
        if DialLayout.hitsReadout(point) {
            // The middle of the dial is the big button: play/pause on music, whatever a script's `click` says, or the card.
            if let face = model.activeFace, face.music?.now != nil { store.send(.playPause); haptic(times: 1, pulseFor: "music") }
            else if let face = model.activeFace, let click = face.click {
                switch click {
                case .open: activate(face)
                case .script(let action): store.act(faceID: face.id, action: action, value: nil)
                }
                haptic(times: 1, pulseFor: face.id)
            } else { togglePanel() }
            return
        }
        guard let face = faceIndex(at: point) else { return }
        if face == model.activeIndex {
            if model.panelRoute != .face { model.panelRoute = .face } else { togglePanel() }
        } else {
            hover(nil)
            var next = model.nav
            let target = next.target(forFace: face)
            let old = next.position
            next.set(position: target)
            animateNav(to: next, haptics: max(1, DialRotation.detentsCrossed(from: old, to: target)))
        }
    }

    // MARK: Panel

    private func panelActions() -> PanelActions {
        PanelActions(
            run: { [weak self] in self?.activate($0) },
            adjust: { [weak self] in self?.store.commitAdjust(faceID: $0, value: $1); self?.haptic(times: 1) },
            focus: { [weak self] in self?.store.startFocus(minutes: $0); self?.haptic(times: 1, pulseFor: "focus") },
            music: { [weak self] in self?.store.send($0) },
            route: { [weak self] in self?.model.panelRoute = $0 },
            cardHeight: { [weak self] in self?.cardHeight = $0 },
            open: { [weak self] in self?.store.run($0) },
            act: { [weak self] in self?.store.act(faceID: $0, action: $1, value: $2); self?.haptic(times: 1) })
    }

    private func togglePanel() { model.panelVisible ? hidePanel() : showPanel() }

    private func showPanel() {
        guard model.activeFace != nil, !model.adjusting else { return }
        panelShowTimer?.invalidate(); panelShowTimer = nil
        panelUnmountTimer?.invalidate(); panelUnmountTimer = nil
        guard !model.panelVisible else { return }
        if !model.panelMounted { model.panelRoute = .face; model.panelMounted = true }
        cardPanel.orderFrontRegardless()
        // One turn later, so the card exists in its hidden state and has somewhere to spring from.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.hovering, self.model.panelMounted else { return }
            self.model.panelVisible = true
            self.pointerMoved()
        }
    }

    private func hidePanel() {
        panelShowTimer?.invalidate(); panelShowTimer = nil
        cardPanel.ignoresMouseEvents = true
        guard model.panelMounted else { return }
        model.panelVisible = false
        panelUnmountTimer?.invalidate()
        panelUnmountTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.model.panelVisible else { return }
                self.model.panelMounted = false
                self.cardPanel.orderOut(nil)
            }
        }
    }

    /// The card's button (or ⏎).
    private func activate(_ face: FaceData) {
        guard let action = face.action else { return }
        store.run(action)
        // A face's own state usually changes right after its action (timer started, meeting joined…).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.store.refresh(face.id) }
    }

    // MARK: Knob pill

    private func layoutOverlays() {
        guard let frame = screen?.frame else { return }
        if model.adjusting, let session = model.adjustSession, model.hovering {
            adjustPill.show(KnobPill(text: AdjustStepper.stepLabel(session.spec)))
            let size = adjustPill.fittingSize
            let x = onLeft ? frame.minX + PanelMetrics.trailingInset - KnobPill.padding
                           : frame.maxX - PanelMetrics.trailingInset + KnobPill.padding - size.width
            adjustPill.place(origin: NSPoint(x: x,
                                             y: panel.frame.midY - size.height / 2))
            if !adjustPill.isVisible { adjustPill.fadeIn() }
        } else if adjustPill.isVisible { adjustPill.fadeOut() }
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
        menu.addItem(item("Customize…", #selector(menuCustomize)))
        menu.addItem(item("How Dial Works…", #selector(menuWelcome)))
        menu.addItem(.separator())
        menu.addItem(item("Refresh", #selector(menuRefresh)))
        menu.addItem(item("Edit dial.json…", #selector(menuEditConfig)))
        menu.addItem(item("Open faces folder", #selector(menuOpenFaces)))
        menu.addItem(item("Reload", #selector(menuReload)))

        menu.addItem(.separator())
        menu.addItem(item("Quit Dial", #selector(menuQuit)))
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func menuCustomize() { editor.open() }
    @objc private func menuWelcome() { welcome.open() }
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
}
