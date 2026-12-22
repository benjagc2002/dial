import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Black bezel + SF greys; colour appears only on data.
enum Palette {
    static let bezel = Color.black
    static let track = Color(hex: 0x2A2A30)
    static let inactive = Color(hex: 0x8A8F99)
    static let secondary = Color(hex: 0xC7C7CC)
    /// Secondary text inside the panel.
    static let muted = Color(hex: 0xA6ABB5)
    static let alert = Color(hex: FaceColors.alert)
    static let error = Color(hex: 0xFF6B5E)

    static func face(_ face: FaceData) -> Color { Color(hex: face.colorHex) }

    static func color(_ state: SegmentState, group: Color) -> Color {
        switch state {
        case .normal: group
        case .alert: alert
        case .unavailable: Color(hex: FaceColors.gray).opacity(0.5)
        }
    }

    /// Black or white text for a label drawn on top of `hex`.
    static func onColor(_ hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luma > 0.62 ? .black : .white
    }
}
