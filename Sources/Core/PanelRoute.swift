import CoreGraphics
import Foundation

/// What the panel shows for the active face: the face itself, or one child of the active group.
enum PanelRoute: Equatable, Sendable {
    case face
    case child(String)
}

enum PanelLayout {
    /// Vertical centre of the card inside its window: level with the dial, pushed in just enough to stay on screen.
    static func cardCentre(anchor: CGFloat, cardHeight: CGFloat, windowHeight: CGFloat, margin: CGFloat) -> CGFloat {
        let half = cardHeight / 2 + margin
        guard windowHeight > 2 * half else { return windowHeight / 2 }
        return min(windowHeight - half, max(half, anchor))
    }
}

enum DetailParser {
    /// "82% left · resets in 1h" → (0.82, "82% left", "resets in 1h"); rows without a leading percentage have no bar.
    static func split(_ value: String) -> (fraction: Double?, main: String, note: String?) {
        let parts = value.components(separatedBy: " · ")
        let main = parts[0], note = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : nil
        let digits = main.prefix { $0.isNumber || $0 == "." }
        guard !digits.isEmpty, main.dropFirst(digits.count).first == "%", let n = Double(digits) else { return (nil, main, note) }
        return (min(1, max(0, n / 100)), main, note)
    }
}
