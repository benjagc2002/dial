import AppKit
import SwiftUI

/// A face's icon at `size` pt: its own PNG/PDF (`imagePath`, drawn as a template so it takes the foreground colour
/// like an SF Symbol) or, when there is none or it cannot be loaded, the SF Symbol. An unknown symbol name (a typo
/// in a plugin) falls back to a dashed circle instead of drawing nothing.
struct FaceGlyph: View {
    var symbol: String
    var imagePath: String? = nil
    var size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        if let image = imagePath.flatMap(Self.templateImage) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: Self.resolved(symbol))
                .font(.system(size: size, weight: weight))
        }
    }

    static func resolved(_ name: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "circle.dashed"
    }

    private static let cache = NSCache<NSString, NSImage>()

    /// Loads a PNG/PDF once and marks it as a template; nil if the file is missing or not an image.
    static func templateImage(at path: String) -> NSImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        guard let image = NSImage(contentsOfFile: path), image.isValid, image.size.width > 0 else { return nil }
        image.isTemplate = true
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}
