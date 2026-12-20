import SwiftUI

enum BubbleMetrics {
    static let width: CGFloat = 196
    /// Gap between the bubble and the dial's outer edge.
    static let gap: CGFloat = 8
    /// Transparent margin around the card (room for its shadow).
    static let shadowPadding: CGFloat = 10
    /// Same for the pills.
    static let pillPadding: CGFloat = 8
    /// Where the pills and the bubble end, measured from the screen edge.
    static var trailingInset: CGFloat { DialMetrics.geometry.radius + gap }
}

/// Rounded black card to the left of the dial: title, a muted line, detail rows and an action button.
struct BubbleView: View {
    var face: FaceData
    /// Runs when the action button is clicked (the controller wires it to the face's action, or to "enter" for a group).
    var onAction: (() -> Void)?

    var body: some View {
        let tint = Palette.face(face)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                FaceGlyph(symbol: face.icon, imagePath: face.iconImage, size: 11, weight: .semibold).foregroundStyle(tint)
                Text(face.name.uppercased())
                    .font(.system(size: 9.5, weight: .semibold)).tracking(0.6)
                    .foregroundStyle(Palette.inactive)
                Spacer(minLength: 0)
            }
            .padding(.bottom, 7)

            Text(face.bubbleTitle ?? face.value)
                .font(.system(size: face.bubbleTitle == nil ? 26 : 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            if let sub = subtitle {
                Text(sub)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: 0x9AA3B2))
                    .lineLimit(2)
                    .padding(.top, 1)
            }

            if !face.detail.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(face.detail.enumerated()), id: \.offset) { i, row in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(row.label).font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(row.value).font(.system(size: 12)).foregroundStyle(Color(hex: 0x9AA3B2)).lineLimit(1)
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .top) {
                            if i > 0 { Rectangle().fill(Color(hex: 0x1C1C1F)).frame(height: 1) }
                        }
                    }
                }
                .padding(.top, 8)
            }

            if let error = face.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(ErrorLabelStyle())
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.error)
                    .padding(.top, 8)
            }

            if let label = buttonLabel {
                Button(action: { onAction?() }) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.onColor(face.colorHex))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(width: BubbleMetrics.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .padding(10)   // room for the shadow inside the panel
        .shadow(color: .black.opacity(0.45), radius: 10, y: 5)
    }

    private var subtitle: String? {
        if let s = face.bubbleSubtitle { return s }
        if let g = face.group { return "\(g.segments.count) faces" }
        guard face.error == nil, !face.caption.isEmpty, face.caption != face.name else { return nil }
        return face.caption
    }

    private var buttonLabel: String? {
        if face.isGroup { return "Open ⏎" }
        return face.buttonLabel.map { "\($0) ⏎" }
    }
}

private struct ErrorLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.font(.system(size: 10))
            configuration.title.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small dark capsule with a message: "⌥ adjusting · 5 min per step", "System › Battery".
struct PillView: View {
    enum Style: Equatable {
        case option(String)
        case breadcrumb(String)
    }

    var style: Style

    var body: some View {
        HStack(spacing: 6) {
            switch style {
            case .option(let text):
                Text("⌥")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x26262B)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0x3A3A40), lineWidth: 0.7))
                Text("adjusting · \(text)")
            case .breadcrumb(let text):
                Text(text)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .padding(8)
        .fixedSize()
    }
}
