import SwiftUI

/// A plugin's own card: its blocks, top to bottom, in Dial's look.
struct CardView: View {
    var face: FaceData
    var busy: Set<String>
    var actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(face.card.enumerated()), id: \.offset) { _, block in view(block) }
            if let label = face.buttonLabel { PrimaryButton(face: face, label: label) { actions.run(face) } }
        }
    }

    private var tint: Color { Palette.face(face) }

    private func isBusy(_ action: BlockAction) -> Bool {
        if case .script(let id) = action { return busy.contains("\(face.id)/\(id)") }
        return false
    }

    private func perform(_ action: BlockAction) {
        switch action {
        case .open(let a): actions.open(a)
        case .script(let id): actions.act(face.id, id, nil)
        }
    }

    @ViewBuilder private func view(_ block: CardBlock) -> some View {
        switch block {
        case .text(let text, let style): Self.text(text, style)
        case .row(let row): DetailLine(row: row, tint: tint)
        case .bar(let label, let fraction, let text, let note):
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(label).foregroundStyle(Palette.muted)
                    Spacer(minLength: 4)
                    if let note { Text(note).foregroundStyle(Palette.inactive).font(.system(size: 11)) }
                    Text(text ?? "\(Int((fraction * 100).rounded()))%").foregroundStyle(.white).monospacedDigit()
                }
                .font(.system(size: 12.5)).lineLimit(1)
                Bar(fraction: fraction, color: tint)
            }
        case .stats(let items): StatsBlock(items: items)
        case .chart(let values, let style, let label, let text, let range):
            ChartBlock(values: values, style: style, label: label, text: text, range: range, tint: tint)
        case .list(let items):
            VStack(spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    ListItem(item: item, tint: tint, busy: item.action.map(isBusy) ?? false, perform: perform)
                }
            }
            .padding(.horizontal, -8)
        case .image(let path, let height):
            if let image = CoverCache.image(at: path) {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text("No picture at \(path)").font(.system(size: 11)).foregroundStyle(Palette.inactive).lineLimit(2)
            }
        case .buttons(let buttons):
            HStack(spacing: 7) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, b in
                    BlockButton(button: b, face: face, busy: isBusy(b.action),
                                narrow: b.label == nil && buttons.contains { $0.label != nil }) { perform(b.action) }
                }
            }
        case .toggle(let label, let isOn, let action):
            ToggleBlock(label: label, isOn: isOn, tint: tint) { actions.act(face.id, action, $0 ? "true" : "false") }
        case .slider(let label, let spec, let action):
            AdjustSlider(label: label, title: label, tint: tint, spec: spec) { actions.act(face.id, action, AdjustStepper.format($0)) }
        }
    }

    @ViewBuilder private static func text(_ text: String, _ style: CardBlock.TextStyle) -> some View {
        switch style {
        case .title:
            Text(text).font(.system(size: 26, weight: .semibold)).tracking(-0.4).monospacedDigit().foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.6).contentTransition(.numericText())
        case .body: Text(text).font(.system(size: 13)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        case .note: Text(text).font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Two or three numbers side by side, more in a second line.
struct StatsBlock: View {
    var items: [DetailRow]

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: min(3, max(1, items.count == 4 ? 2 : items.count)))
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.value).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(item.label).font(.system(size: 11.5)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct ChartBlock: View {
    var values: [Double]
    var style: CardBlock.ChartStyle
    var label: String?
    var text: String?
    var range: [String]
    var tint: Color

    var body: some View {
        let h = ChartMath.heights(values, style: style)
        VStack(alignment: .leading, spacing: 6) {
            if label != nil || text != nil {
                HStack {
                    Text(label ?? "").foregroundStyle(Palette.muted)
                    Spacer(minLength: 4)
                    Text(text ?? "").foregroundStyle(.white).monospacedDigit()
                }
                .font(.system(size: 12.5)).lineLimit(1)
            }
            GeometryReader { g in
                switch style {
                case .bars: bars(h, g.size)
                case .line: line(h, g.size)
                }
            }
            .frame(height: 54)
            if range.count == 2 {
                HStack { Text(range[0]); Spacer(); Text(range[1]) }
                    .font(.system(size: 10.5)).foregroundStyle(Palette.inactive)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label ?? "Chart")
        .accessibilityValue(text ?? AdjustStepper.format(values.last ?? 0))
    }

    /// The last bar is today: full colour. The rest step back.
    private func bars(_ h: [Double], _ size: CGSize) -> some View {
        let gap: CGFloat = h.count > 30 ? 1 : 4
        return HStack(alignment: .bottom, spacing: gap) {
            ForEach(h.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: h.count > 30 ? 1 : 3, style: .continuous)
                    .fill(i == h.count - 1 ? tint : Color.white.opacity(0.24))
                    .frame(height: max(3, size.height * h[i]))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
    }

    private func line(_ h: [Double], _ size: CGSize) -> some View {
        let inset: CGFloat = 4
        func point(_ i: Int) -> CGPoint {
            CGPoint(x: inset + (size.width - 2 * inset) * CGFloat(i) / CGFloat(h.count - 1),
                    y: inset + (size.height - 2 * inset) * (1 - h[i]))
        }
        return ZStack {
            Path { p in
                p.move(to: point(0))
                for i in 1..<h.count { p.addLine(to: point(i)) }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            Circle().fill(tint).frame(width: 7, height: 7).position(point(h.count - 1))
        }
    }
}

struct ListItem: View {
    var item: CardBlock.Item
    var tint: Color
    var busy: Bool
    var perform: (BlockAction) -> Void
    @State private var hover = false

    var body: some View {
        if let action = item.action {
            Button { perform(action) } label: { row }
                .buttonStyle(PressStyle())
                .onHover { hover = $0 }
        } else { row }
    }

    private var row: some View {
        HStack(spacing: 9) {
            if let icon = item.icon {
                FaceGlyph(symbol: icon, size: 13).foregroundStyle(tint).frame(width: 18)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                if let s = item.subtitle, !s.isEmpty { Text(s).font(.system(size: 11.5)).foregroundStyle(Palette.muted) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if busy { ProgressView().controlSize(.mini) } else if let v = item.value {
                Text(v).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hover ? 0.10 : 0)))
        .contentShape(Rectangle())
    }
}

struct BlockButton: View {
    var button: CardBlock.Button
    var face: FaceData
    var busy: Bool
    /// An icon next to buttons with words takes only the room it needs.
    var narrow = false
    var action: () -> Void

    var body: some View {
        let ink = button.primary ? Palette.onColor(face.colorHex) : .white
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = button.icon { FaceGlyph(symbol: icon, size: 12) }
                if let label = button.label { Text(label).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .foregroundStyle(ink)
            .opacity(busy ? 0 : 1)
            .overlay { if busy { ProgressView().controlSize(.mini) } }
            .frame(maxWidth: narrow ? 30 : .infinity, minHeight: 18).padding(.vertical, 8).padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(button.primary ? Palette.face(face) : Color.white.opacity(0.11)))
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
        .accessibilityLabel(button.label ?? button.icon ?? "Button")
    }
}

/// Flips at once; the script's answer has the last word.
struct ToggleBlock: View {
    var label: String
    var isOn: Bool
    var tint: Color
    var change: (Bool) -> Void
    @State private var pending: Bool?

    var body: some View {
        let on = pending ?? isOn
        Button {
            pending = !on
            change(!on)
        } label: {
            HStack {
                Text(label).font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 8)
                Capsule().fill(on ? tint : Color.white.opacity(0.18))
                    .frame(width: 36, height: 21)
                    .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(2.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: on)
        .onChange(of: isOn) { _, _ in pending = nil }
        .task(id: pending) {   // a script that did not change anything: go back to what it says
            guard pending != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { pending = nil }
        }
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}
