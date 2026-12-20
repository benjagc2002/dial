import AppKit
import SwiftUI

/// A face's SF Symbol at `size` pt. An unknown symbol name (a typo in a plugin) falls back to a dashed circle
/// instead of drawing nothing.
struct FaceGlyph: View {
    var symbol: String
    var size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: Self.resolved(symbol))
            .font(.system(size: size, weight: weight))
    }

    static func resolved(_ name: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "circle.dashed"
    }
}
