import AppKit
import SwiftUI

enum DialStyle {
    /// Active-face readout, measured in from the screen edge.
    static let readoutInset: CGFloat = 42
    /// Drops the stack so the tile sits level with the index and the active glyph.
    static let readoutDrop: CGFloat = 4
    static let ringSide: CGFloat = 50
    static let ringWidth: CGFloat = 3
    static let tileSide: CGFloat = 36
    static let knobRadius: CGFloat = 106
    static let knobSpan: Double = 80
}

/// Window-sized, right edge = screen edge. Collapsed it is a nub on the bezel; hovering springs it open.
struct DialView: View {
    @ObservedObject var model: DialModel

    var body: some View {
        DialBody(open: model.openProgress ?? (model.hovering ? 1 : 0), position: model.position, blend: model.blend,
                 adjustMix: model.adjustProgress ?? (model.adjusting ? 1 : 0), faces: model.faces, previous: model.previous,
                 direction: model.levelDirection, inGroup: model.nav.inGroup, adjust: model.adjustSession,
                 pressedFace: model.pressedFace, motion: model.motion, pulse: model.pulse,
                 pulseOverride: model.pulseProgressOverride)
            .frame(width: DialMetrics.windowSize.width, height: DialMetrics.windowSize.height)
            .animation(openAnimation, value: model.hovering)
            .animation(model.motion.pressAnimation, value: model.pressedFace)
            .animation(model.motion.levelAnimation, value: model.adjusting)
    }

    private var openAnimation: Animation? {
        if model.motion.reduceMotion { return .easeOut(duration: 0.12) }
        return model.hovering ? .spring(response: 0.42, dampingFraction: 0.74)
                              : .spring(response: 0.32, dampingFraction: 0.95)
    }
}

/// Everything that depends on how open the dial is, where the carousel stands, which level is showing and
/// whether the knob is in use; all four animate per frame.
struct DialBody: View, @preconcurrency Animatable {
    var open: Double
    var position: Double
    var blend: Double
    var adjustMix: Double
    var faces: [FaceData]
    var previous: LevelSnapshot?
    var direction: Double
    var inGroup: Bool
    var adjust: AdjustSession?
    var pressedFace: Int?
    var motion: MotionPolicy
    var pulse: PulseEvent?
    var pulseOverride: Double?

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(open, position), AnimatablePair(blend, adjustMix)) }
        set {
            open = newValue.first.first; position = newValue.first.second
            blend = newValue.second.first; adjustMix = newValue.second.second
        }
    }

    var body: some View {
        let geo = BulgeGeometry.collapsed.mixed(with: .standard, CGFloat(open))
        // Content waits until the shape is mostly out, then fades and settles in.
        let c = max(0, min(1, (open - 0.45) / 0.55))
        let edge = DialMetrics.edgePoint
        let active = faces.indices.contains(activeIndex) ? faces[activeIndex] : nil
        let tint = adjustMix > 0.5 ? (adjust.map { Color(hex: $0.colorHex) } ?? .clear) : (active.map(Palette.face) ?? .clear)
        ZStack {
            DialSurface(geometry: geo, tint: tint, open: open)

            // Resting hint: a short line in the active face's colour (yellow if something needs attention).
            Capsule()
                .fill(nubColor(active))
                .frame(width: 2, height: 14)
                .position(x: edge.x - 3.5, y: edge.y)
                .opacity(max(0, 1 - open * 3))

            if c > 0.001 {
                ZStack {
                    let faceMix = 1 - adjustMix
                    levelLayer(faces: faces, position: position, inGroup: inGroup, c: c,
                               opacity: blend * faceMix, scale: (1 - direction * 0.12) + direction * 0.12 * blend,
                               live: true)
                    if let previous, blend < 0.999 {
                        levelLayer(faces: previous.faces, position: previous.position, inGroup: previous.inGroup, c: c,
                                   opacity: (1 - blend) * faceMix, scale: 1 + direction * 0.12 * blend, live: false)
                    }
                    if adjustMix > 0.001, let adjust {
                        AdjustOverlay(session: adjust, motion: motion)
                            .opacity(adjustMix)
                    }
                    IndexTick(radius: geo.radius)
                        .opacity(1 - adjustMix)
                }
                .opacity(c)
                .scaleEffect(0.92 + 0.08 * c, anchor: UnitPoint(x: 1, y: 0.5))
            }
        }
        .frame(width: DialMetrics.windowSize.width, height: DialMetrics.windowSize.height)
        .accessibilityLabel(Text(active.map { "\($0.name): \($0.value)" } ?? "Dial"))
    }

    private var activeIndex: Int {
        inGroup ? max(0, min(faces.count - 1, Int(position.rounded()))) : DialRotation.nearestFace(position: position, count: faces.count)
    }

    private func nubColor(_ active: FaceData?) -> Color {
        if faces.contains(where: \.alert) { return Palette.alert }
        return active.map(Palette.face) ?? .gray
    }

    /// One level's glyphs on the rim, its readouts in the middle and (inside a group) the back chevron.
    @ViewBuilder
    private func levelLayer(faces: [FaceData], position: Double, inGroup: Bool, c: Double, opacity: Double,
                            scale: Double, live: Bool) -> some View {
        let edge = DialMetrics.edgePoint
        let count = faces.count
        let step = inGroup ? 40.0 : DialRotation.stepDegrees(count: count)
        let activeIdx = inGroup ? max(0, min(count - 1, Int(position.rounded()))) : DialRotation.nearestFace(position: position, count: count)
        ZStack {
            ForEach(Array(faces.enumerated()), id: \.offset) { index, face in
                let d = inGroup ? DialRotation.groupSlotOffset(face: index, position: position)
                                : DialRotation.slotOffset(face: index, position: position, count: count)
                let vis = inGroup ? DialRotation.groupVisibility(offset: d) : DialRotation.visibility(offset: d, count: count)
                let prox = DialFeedback.proximity(offset: d)
                let focus = max(0, 1 - abs(d) * 2.2)
                let pressed = live && pressedFace == index ? DialFeedback.pressedScale : 1
                RimGlyph(face: face, prox: prox, motion: motion)
                    .scaleEffect(pressed)
                    .position(DialLayout.facePoint(offset: d, step: step, edge: edge,
                                                   radius: DialMetrics.faceRadius * (0.9 + 0.1 * c)))
                    .opacity(vis * c)
                Readout(face: face, focused: DialFeedback.isFocused(offset: d), motion: motion,
                        pulse: index == activeIdx && live && pulse?.faceID == face.id ? pulse : nil,
                        pulseOverride: live ? pulseOverride : nil)
                    .position(x: edge.x - DialStyle.readoutInset, y: edge.y + DialStyle.readoutDrop)
                    .opacity(focus * focus * vis * c)
            }
            if inGroup {
                BackChevron()
                    .position(DialLayout.chevronPoint(edge: edge))
                    .opacity(c)
            }
        }
        .opacity(opacity)
        .scaleEffect(scale, anchor: UnitPoint(x: 1, y: 0.5))
    }
}

/// One piece of solid bezel black with a faint wash of the active face's colour toward the middle, and a
/// hairline catch-light on the outer arc.
struct DialSurface: View {
    var geometry: BulgeGeometry
    var tint: Color
    var open: Double

    var body: some View {
        let shape = BulgeShape(geometry: geometry)
        let r = geometry.radius
        ZStack {
            shape.fill(Color.black)
            shape.fill(
                RadialGradient(colors: [tint.opacity(0.26), tint.opacity(0.07), .clear],
                               center: UnitPoint(x: 0.82, y: 0.5), startRadius: 0, endRadius: max(r, 1))
            )
            .opacity(min(1, open * 1.5))
            .animation(.easeInOut(duration: 0.3), value: tint)
            CatchLight(radius: r)
                .opacity(max(0, min(1, open * 1.3)))
        }
    }
}

/// Hairline highlight along the outer arc: brighter at the top (light from above), faint in the middle.
struct CatchLight: View {
    var radius: CGFloat

    var body: some View {
        let edge = DialMetrics.edgePoint
        let span = 74.0
        Path { path in
            let steps = 56
            for i in 0...steps {
                let a = -span + 2 * span * Double(i) / Double(steps)
                let pt = DialLayout.rimPoint(angle: a, radius: radius - 0.5, edge: edge)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
        }
        .stroke(LinearGradient(stops: [
            .init(color: .white.opacity(0.36), location: 0.1),
            .init(color: .white.opacity(0.05), location: 0.5),
            .init(color: .white.opacity(0.16), location: 0.9),
        ], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
    }
}

/// A face on the rim: a bare SF Symbol, dim at rest, taking its colour as it reaches the pointer.
struct RimGlyph: View {
    var face: FaceData
    var prox: Double
    var motion: MotionPolicy

    var body: some View {
        let tint = Palette.face(face)
        ZStack(alignment: .topTrailing) {
            FaceGlyph(symbol: face.icon, imagePath: face.iconImage, size: 15 + 4 * prox)
                .foregroundStyle(prox > 0.5 ? tint : Color(hex: 0x8A8F99))
                .opacity(0.5 + 0.5 * prox)
                .frame(width: 26, height: 26)
            if face.alert {
                AttentionDot(color: face.isGroup ? Palette.alert : tint, motion: motion)
                    .offset(x: -1, y: 3)
            }
        }
    }
}

/// The back chevron at the top of the arc, inside a group.
struct BackChevron: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x1C1C22))
            Circle().strokeBorder(Color(hex: 0x3A3A42), lineWidth: 0.8)
            Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 24, height: 24)
    }
}

/// The active face: symbol (or, for a group, its child count) on a round tile inside a ring that is the
/// progress, the value, and a caption. Bounces a touch on every detent.
struct Readout: View {
    var face: FaceData
    var focused: Bool
    var motion: MotionPolicy
    var pulse: PulseEvent?
    var pulseOverride: Double?
    @State private var bounce: Double = 0

    var body: some View {
        let tint = Palette.face(face)
        let b = pulseOverride.map { 1 - $0 } ?? bounce
        VStack(spacing: 0) {
            ZStack {
                if let group = face.group {
                    SegmentedRing(segments: group.segments, color: tint)
                        .frame(width: DialStyle.ringSide, height: DialStyle.ringSide)
                } else {
                    RingFill(target: face.ring ?? 0, color: tint, focused: focused, animated: motion.ringFillAnimated)
                        .frame(width: DialStyle.ringSide, height: DialStyle.ringSide)
                }
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: 0x232326), Color(hex: 0x050506)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                    .frame(width: DialStyle.tileSide, height: DialStyle.tileSide)
                if let group = face.group {
                    Text("\(group.segments.count)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    FaceGlyph(symbol: face.icon, imagePath: face.iconImage, size: 16)
                        .foregroundStyle(tint)
                }
            }
            .scaleEffect(1 + 0.07 * b)
            .padding(.bottom, 4)

            RollingValue(text: face.value, focused: focused, animated: motion.numberRollEnabled)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 66)

            Text(face.caption.uppercased())
                .font(.system(size: 8, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Palette.inactive)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(width: 70)
                .padding(.top, 1)
        }
        .onChange(of: pulse) { _, new in
            guard new != nil, motion.pulseEnabled else { return }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { bounce = 1 }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.5)) { bounce = 0 }
            }
        }
    }
}

/// Fixed white index on the rim at the 180° pointer.
struct IndexTick: View {
    var radius: CGFloat

    var body: some View {
        let edge = DialMetrics.edgePoint
        Path { path in
            path.move(to: DialLayout.rimPoint(angle: 0, radius: radius - 1.5, edge: edge))
            path.addLine(to: DialLayout.rimPoint(angle: 0, radius: radius - 5.5, edge: edge))
        }
        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
}

/// The face's main text; rolls up from zeros when its face reaches the pointer.
struct RollingValue: View {
    var text: String
    var focused: Bool
    var animated: Bool
    @State private var shown: String

    init(text: String, focused: Bool, animated: Bool) {
        self.text = text; self.focused = focused; self.animated = animated
        _shown = State(initialValue: text)
    }

    var body: some View {
        // Font set on the Text itself: an inherited font can be lost mid numeric-text transition.
        Text(shown)
            .font(.system(size: 22, weight: .bold))
            .monospacedDigit()
            .tracking(-0.6)
            .contentTransition(.numericText())
            .onChange(of: focused) { _, now in
                guard now, animated else { shown = text; return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = DialFeedback.zeroed(text) }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.55)) { shown = text }
                }
            }
            .onChange(of: text) { _, new in
                if animated { withAnimation(.easeOut(duration: 0.4)) { shown = new } } else { shown = new }
            }
    }
}

/// Ring whose fill springs up from empty when its face reaches the pointer.
struct RingFill: View {
    var target: Double?
    var color: Color
    var focused: Bool
    var animated: Bool
    @State private var shown: Double?

    var body: some View {
        Ring(fraction: shown ?? target, color: color)
            .onAppear { shown = target }
            .onChange(of: focused) { _, now in
                guard now, animated, target != nil else { shown = target; return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = 0 }
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { shown = target }
                }
            }
            .onChange(of: target) { _, new in
                if animated { withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { shown = new } } else { shown = new }
            }
    }
}

/// Circular progress around the tile, over a dim track, starting at 12 o'clock.
struct Ring: View {
    var fraction: Double?
    var color: Color

    var body: some View {
        let f = min(0.999, max(0, fraction ?? 0))
        let shape = Circle().inset(by: DialStyle.ringWidth / 2)
        ZStack {
            shape.stroke(Color(hex: 0x2A2A30), lineWidth: DialStyle.ringWidth)
            // Always present (not conditionally inserted) so `f` animates smoothly from 0.
            shape.trim(from: 0, to: f)
                .stroke(color, style: StrokeStyle(lineWidth: DialStyle.ringWidth, lineCap: .round))
                // A circle path starts at 3 o'clock; a quarter turn back starts it at 12.
                .rotationEffect(.degrees(-90))
                .opacity(min(1, f * 60))
        }
    }
}

/// A group's ring: one segment per child, coloured by the child's state.
struct SegmentedRing: View {
    var segments: [SegmentState]
    var color: Color

    var body: some View {
        let n = max(1, segments.count)
        let gap = n == 1 ? 0.0 : 0.045
        let shape = Circle().inset(by: DialStyle.ringWidth / 2)
        ZStack {
            ForEach(Array(segments.enumerated()), id: \.offset) { i, state in
                let from = Double(i) / Double(n) + gap / 2
                let to = Double(i + 1) / Double(n) - gap / 2
                shape.trim(from: from, to: to)
                    .stroke(Palette.color(state, group: color), style: StrokeStyle(lineWidth: DialStyle.ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

/// Attention dot that breathes (0.55 ↔ 1.0 over 1.6 s) unless Reduce Motion is on.
struct AttentionDot: View {
    var color: Color
    var motion: MotionPolicy

    var body: some View {
        if motion.breathingEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { ctx in
                dot(opacity: DialFeedback.breathingOpacity(at: ctx.date.timeIntervalSinceReferenceDate, reduceMotion: false))
            }
        } else {
            dot(opacity: 1)
        }
    }

    private func dot(opacity: Double) -> some View {
        Circle().fill(color).frame(width: 5, height: 5).opacity(opacity)
    }
}

/// The ⌥ knob: a scale of ticks around the arc, the value as a fill with a white knob, the number in the middle.
struct AdjustOverlay: View {
    var session: AdjustSession
    var motion: MotionPolicy

    var body: some View {
        let edge = DialMetrics.edgePoint
        let spec = session.spec
        let tint = Color(hex: session.colorHex)
        let f = AdjustStepper.fraction(value: session.value, spec: spec)
        let n = AdjustStepper.tickCount(spec)
        ZStack {
            ForEach(0..<n, id: \.self) { i in
                let t = n == 1 ? 0 : Double(i) / Double(n - 1)
                Path { p in
                    p.move(to: DialLayout.rimPoint(angle: Self.angle(t), radius: 113, edge: edge))
                    p.addLine(to: DialLayout.rimPoint(angle: Self.angle(t), radius: 118, edge: edge))
                }
                .stroke(t <= f + 1e-9 ? tint.opacity(0.9) : Color(hex: 0x3A3A42),
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            arc(from: 0, to: 1, edge: edge).stroke(Color(hex: 0x2E2E35), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            arc(from: 0, to: f, edge: edge).stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            Circle().fill(.white).frame(width: 12, height: 12)
                .position(DialLayout.rimPoint(angle: Self.angle(f), radius: DialStyle.knobRadius, edge: edge))

            VStack(spacing: 1) {
                Text(AdjustStepper.format(session.value))
                    .font(.system(size: 36, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(caption)
                    .font(.system(size: 8.5, weight: .semibold)).tracking(0.5)
                    .foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(session.hint)
                    .font(.system(size: 8))
                    .foregroundStyle(Palette.inactive)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 6)
            }
            .frame(width: 84)
            .position(x: edge.x - 44, y: edge.y)
        }
        .animation(motion.reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: session.value)
    }

    /// Minimum at the bottom of the arc, maximum at the top.
    static func angle(_ t: Double) -> Double { DialStyle.knobSpan - 2 * DialStyle.knobSpan * t }

    private var caption: String {
        let unit = session.spec.unit
        return (unit.isEmpty ? session.faceName : "\(unit) of \(session.faceName)").uppercased()
    }

    /// Arc along the knob radius between two positions of the scale (0 = minimum, 1 = maximum).
    private func arc(from a: Double, to b: Double, edge: CGPoint) -> Path {
        return Path { p in
            let steps = 48
            for i in 0...steps {
                let t = a + (b - a) * Double(i) / Double(steps)
                let pt = DialLayout.rimPoint(angle: Self.angle(t), radius: DialStyle.knobRadius, edge: edge)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
        }
    }
}
