import SwiftUI

enum PanelMetrics {
    static let cardWidth: CGFloat = 272
    static let corner: CGFloat = 22
    static let padding: CGFloat = 16
    /// Gap between the card and the dial's outer edge.
    static let gap: CGFloat = 8
    /// Transparent margin around the card (room for its shadow).
    static let margin: CGFloat = 22
    /// Fixed window: the card grows and shrinks inside it, so its size can animate smoothly.
    static let windowSize = CGSize(width: cardWidth + 2 * margin, height: 560)
    /// Where the card ends, measured from the screen edge.
    static var trailingInset: CGFloat { DialMetrics.geometry.radius + gap }
}

/// What the panel can ask for; the controller wires these to the store.
struct PanelActions {
    var run: (FaceData) -> Void = { _ in }
    var adjust: (_ faceID: String, _ value: Double) -> Void = { _, _ in }
    var focus: (_ minutes: Int) -> Void = { _ in }
    var music: (MusicCommand) -> Void = { _ in }
    var route: (PanelRoute) -> Void = { _ in }
    var cardHeight: (CGFloat) -> Void = { _ in }
    var open: (FaceAction) -> Void = { _ in }
    var act: (_ faceID: String, _ action: String, _ value: String?) -> Void = { _, _, _ in }
}

/// The card beside the dial. It stays put while you turn the dial; only its contents change.
struct PanelRoot: View {
    @ObservedObject var model: DialModel
    var actions = PanelActions()
    @State private var height: CGFloat = 160
    @State private var natural: CGFloat = 0
    /// Taller cards scroll.
    static let maxContent: CGFloat = 500

    var body: some View {
        let shown = model.panelVisible
        let still = model.motion.reduceMotion
        let toward: CGFloat = model.side == .right ? 1 : -1   // where the dial is
        ZStack {
            if model.panelMounted, let face = model.activeFace {
                card(face)
                    .position(x: PanelMetrics.windowSize.width / 2,
                              y: PanelLayout.cardCentre(anchor: model.panelAnchorY, cardHeight: height,
                                                        windowHeight: PanelMetrics.windowSize.height, margin: 10))
                    .scaleEffect(shown || still ? 1 : 0.94, anchor: UnitPoint(x: toward > 0 ? 1 : 0, y: 0.5))
                    .offset(x: shown || still ? 0 : 14 * toward)
                    .opacity(shown ? 1 : 0)
                    .animation(still ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.86), value: shown)
            }
        }
        .frame(width: PanelMetrics.windowSize.width, height: PanelMetrics.windowSize.height)
        .environment(\.colorScheme, .dark)
    }

    private func card(_ face: FaceData) -> some View {
        let child = model.panelChild
        let subject = child ?? face
        let shape = RoundedRectangle(cornerRadius: PanelMetrics.corner, style: .continuous)
        let content = PanelContent(face: subject, parent: child == nil ? nil : face, children: model.panelChildren, busy: model.busy, actions: actions)
            .frame(width: PanelMetrics.cardWidth - 2 * PanelMetrics.padding, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear.onAppear { natural = g.size.height }.onChange(of: g.size.height) { _, h in natural = h }
            })
        return Group {
            if natural > Self.maxContent { ScrollView(showsIndicators: false) { content }.frame(height: Self.maxContent) } else { content }
        }
            .id("\(face.id)/\(child?.id ?? "")")
            .transition(.opacity)
            .padding(PanelMetrics.padding)
            .frame(width: PanelMetrics.cardWidth, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { report(g.size.height) }
                    .onChange(of: g.size.height) { _, h in report(h) }
            })
            .background(shape.fill(Color.black))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            .animation(model.motion.reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.9),
                       value: "\(face.id)/\(child?.id ?? "")")
    }

    private func report(_ h: CGFloat) {
        height = h
        actions.cardHeight(h)
    }
}

/// Header plus the body that fits the face: music, a group's tiles, the focus timer, or the generic layout.
struct PanelContent: View {
    var face: FaceData
    /// The group this face was opened from; draws the way back.
    var parent: FaceData?
    var children: [FaceData]
    var busy: Set<String> = []
    var actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let state = face.music, state.now != nil || face.error == nil {
                MusicPanel(state: state, tint: Color(hex: face.colorHex), send: actions.music)
            } else {
                header
                if face.isGroup {
                    GroupTiles(children: children) { actions.route(.child($0)) }
                } else if !face.card.isEmpty {
                    CardView(face: face, busy: busy, actions: actions)
                } else {
                    FaceBody(face: face, actions: actions)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if let parent {
                Button { actions.route(.face) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                        Text(parent.name).font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Palette.secondary)
                    .padding(.vertical, 4).padding(.trailing, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Back to \(parent.name)")
                Spacer(minLength: 0)
            }
            FaceGlyph(symbol: face.icon, imagePath: face.iconImage, size: 13).foregroundStyle(Palette.face(face))
            Text(face.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            if parent == nil { Spacer(minLength: 0) }
        }
        .frame(minHeight: 22)
    }
}

/// Everything in a group at a glance: one tile per child, click for its details.
struct GroupTiles: View {
    var children: [FaceData]
    var open: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(children) { child in
                Button { open(child.id) } label: { Tile(face: child) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(child.name): \(child.value)")
            }
        }
    }

    struct Tile: View {
        var face: FaceData
        @State private var hover = false

        var body: some View {
            let tint = Palette.face(face)
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    FaceGlyph(symbol: face.icon, imagePath: face.iconImage, size: 12).foregroundStyle(tint)
                    Text(face.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.inactive).opacity(hover ? 1 : 0.45)
                }
                Text(face.value)
                    .font(.system(size: 21, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(face.alert ? Palette.alert : .white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .padding(.top, 7)
                Bar(fraction: face.ring ?? 0, color: tint).padding(.top, 8)
            }
            .padding(11)
            .background(shape.fill(Color.white.opacity(hover ? 0.13 : 0.075)))
            .overlay(shape.strokeBorder(face.alert ? Palette.alert.opacity(0.5) : .clear, lineWidth: 1))
            .contentShape(shape)
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}

/// A face without a layout of its own: the value, what it means, its rows, a slider if it can be adjusted, a button.
struct FaceBody: View {
    var face: FaceData
    var actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(face.value)
                    .font(.system(size: 32, weight: .semibold)).monospacedDigit().tracking(-0.6)
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if let title = face.headline, title != face.name {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                }
                if let line = subtitle {
                    Text(line).font(.system(size: 12.5)).foregroundStyle(Palette.muted).lineLimit(2)
                }
            }

            if face.id == "focus" {
                FocusPresets(tint: Palette.face(face), current: face.adjust.map { Int($0.value) },
                             running: face.ring ?? 0 > 0, start: actions.focus)
            } else if let spec = face.adjust {
                AdjustSlider(label: face.name, tint: Palette.face(face), spec: spec, commit: { actions.adjust(face.id, $0) })
            }

            if !face.detail.isEmpty {
                VStack(spacing: 9) {
                    ForEach(Array(face.detail.enumerated()), id: \.offset) { _, row in
                        DetailLine(row: row, tint: Palette.face(face))
                    }
                }
            }

            if let error = face.error {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    Text(error).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Palette.error)
            }

            // The focus presets already start it: the button is only for stopping.
            if let label = face.buttonLabel, !(face.id == "focus" && face.action == .dial("focus/start")) {
                PrimaryButton(face: face, label: label) { actions.run(face) }
            }
        }
    }

    private var subtitle: String? {
        if let s = face.subheadline { return s }
        guard face.error == nil, !face.caption.isEmpty, face.caption != face.name else { return nil }
        return face.caption
    }
}

/// "Claude … 82% left", with a bar when the value is a percentage and a quiet note under it.
struct DetailLine: View {
    var row: DetailRow
    var tint: Color

    var body: some View {
        let p = DetailParser.split(row.value)
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.label).foregroundStyle(Palette.muted)
                Spacer(minLength: 4)
                if p.fraction != nil, let note = p.note { Text(note).foregroundStyle(Palette.inactive).font(.system(size: 11)) }
                Text(p.fraction == nil ? row.value : p.main).foregroundStyle(.white).monospacedDigit()
            }
            .font(.system(size: 12.5))
            .lineLimit(1)
            if let f = p.fraction { Bar(fraction: f, color: f < 0.2 ? Palette.alert : tint) }
        }
    }
}

struct PrimaryButton: View {
    var face: FaceData
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.onColor(face.colorHex))
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.face(face)))
        }
        .buttonStyle(PressStyle())
    }
}

struct FocusPresets: View {
    var tint: Color
    var current: Int?
    var running: Bool
    var start: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(running ? "Start over with" : "Start").font(.system(size: 12)).foregroundStyle(Palette.muted)
            HStack(spacing: 6) {
                ForEach([15, 25, 45, 60, 90], id: \.self) { m in
                    Button { start(m) } label: {
                        Text("\(m)")
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(m == current ? tint : .white)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(m == current ? tint.opacity(0.22) : Color.white.opacity(0.09)))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Focus for \(m) minutes")
                }
            }
        }
    }
}

struct AdjustSlider: View {
    var label: String
    /// Shown over the slider, before the value ("Goal   2 L").
    var title: String?
    var tint: Color
    var spec: AdjustSpec
    var commit: (Double) -> Void
    @State private var dragging: Double?

    var body: some View {
        let value = dragging ?? spec.value
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let title, !title.isEmpty { Text(title).foregroundStyle(Palette.muted); Spacer(minLength: 4) }
                Text(AdjustStepper.format(value) + (spec.unit.isEmpty ? "" : spec.unit == "%" ? "%" : " \(spec.unit)"))
                    .monospacedDigit().foregroundStyle(Palette.secondary)
            }
            .font(.system(size: 12.5, weight: .medium))
            TrackSlider(fraction: (value - spec.min) / (spec.max - spec.min), tint: tint, label: label) { f, done in
                let v = AdjustStepper.snapped(spec.min + f * (spec.max - spec.min), min: spec.min, max: spec.max, step: spec.step)
                dragging = done ? nil : v
                if done { commit(v) }
            }
        }
    }
}

// MARK: - Pieces

struct Bar: View {
    var fraction: Double
    var color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(color).frame(width: fraction <= 0 ? 0 : max(4, g.size.width * min(1, fraction)))
            }
        }
        .frame(height: 4)
    }
}

/// A bar you can grab. It thickens under the pointer, follows it 1:1 and reports `(fraction, finished)`.
struct TrackSlider: View {
    var fraction: Double
    var tint: Color
    var label: String
    var onChange: (Double, Bool) -> Void
    @State private var hover = false
    @State private var held = false

    var body: some View {
        let thick = hover || held
        GeometryReader { g in
            let w = g.size.width, f = min(1, max(0, fraction))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(height: thick ? 8 : 5)
                Capsule().fill(tint).frame(width: max(thick ? 8 : 5, w * f), height: thick ? 8 : 5)
                Circle().fill(.white).frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(x: min(w - 13, max(0, w * f - 6.5)))
                    .opacity(thick ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { held = true; onChange(min(1, max(0, $0.location.x / w)), false) }
                .onEnded { held = false; onChange(min(1, max(0, $0.location.x / w)), true) })
        }
        .frame(height: 18)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: thick)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(fraction * 100)) percent")
        .accessibilityAdjustableAction { d in
            onChange(min(1, max(0, fraction + (d == .increment ? 0.05 : -0.05))), true)
        }
    }
}

/// Buttons answer on press, not on release.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

/// "⌥ adjusting · 5 min per step".
struct KnobPill: View {
    static let padding: CGFloat = 8
    var text: String

    var body: some View {
        HStack(spacing: 6) {
            Text("⌥")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x26262B)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0x3A3A40), lineWidth: 0.7))
            Text("adjusting · \(text)")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .padding(Self.padding)
        .fixedSize()
    }
}
