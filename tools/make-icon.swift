// swift tools/make-icon.swift Sources/App/Assets.xcassets/AppIcon.appiconset
// The dial itself, seen up close: black bulge on the right edge, faces on the rim, a ring around the active one.
import AppKit

let out = CommandLine.arguments[1]
func color(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    color(0xE9E9EE).setFill(); tile.fill()
    tile.addClip()
    let c = NSPoint(x: 850, y: 512), r: CGFloat = 520
    NSColor.black.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
    func dot(_ degrees: CGFloat, _ radius: CGFloat, _ size: CGFloat, _ hex: UInt32) {
        let a = degrees * .pi / 180
        let p = NSPoint(x: c.x + cos(a) * radius, y: c.y + sin(a) * radius)
        color(hex).setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)).fill()
    }
    dot(180, 420, 92, 0xFF9F43)
    dot(148, 420, 62, 0x6B6F78); dot(212, 420, 62, 0x6B6F78)
    dot(119, 420, 62, 0x3A3D44); dot(241, 420, 62, 0x3A3D44)
    // The ring in the middle, three quarters full.
    let ring = NSPoint(x: 706, y: 512), rr: CGFloat = 138
    for (start, end, hex) in [(0.0, 360.0, UInt32(0x2A2A30)), (90.0, -180.0, UInt32(0xFF9F43))] {
        let p = NSBezierPath()
        p.appendArc(withCenter: ring, radius: rr, startAngle: start, endAngle: end, clockwise: end < start)
        p.lineWidth = 46; p.lineCapStyle = .round
        color(hex).setStroke(); p.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)@\(scale)x.png"
        try! draw(pt * scale).write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
        images.append(#"{ "idiom": "mac", "size": "\#(pt)x\#(pt)", "scale": "\#(scale)x", "filename": "\#(name)" }"#)
    }
}
try! "{ \"images\": [\n\(images.joined(separator: ",\n"))\n], \"info\": { \"version\": 1, \"author\": \"xcode\" } }\n"
    .write(toFile: out + "/Contents.json", atomically: true, encoding: .utf8)
