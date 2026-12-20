import CoreGraphics
import Foundation

/// Fixed metrics of the dial, in points, at 100 % scale.
enum DialMetrics {
    static let geometry = BulgeGeometry.standard
    static let faceRadius: CGFloat = 106         // glyphs ride the black rim, the readout sits in the glass
    /// Once open, the silhouette grown by this much still counts as "on the dial" (no flicker at the rim).
    static let openSlack: CGFloat = 1.08
    /// While collapsed, a strip this deep along the screen edge, this tall, opens the dial.
    static let hotZoneDepth: CGFloat = 6
    static let hotZoneHalfHeight: CGFloat = 70

    /// Window size: wide enough for the bulge, tall enough for both fillets.
    static var windowSize: CGSize {
        CGSize(width: (geometry.radius + 12).rounded(.up), height: (2 * geometry.filletOffsetY).rounded(.up) + 6)
    }

    /// The point on the screen edge, vertically centred, in window (y-down) coordinates.
    static var edgePoint: CGPoint { CGPoint(x: windowSize.width, y: windowSize.height / 2) }
}

extension DialMetrics {
    /// Does a window-local point open (or keep open) the dial?
    static func pointerHits(_ p: CGPoint, open: Bool) -> Bool {
        if open { return geometry.contains(p, edge: edgePoint, scale: openSlack) }
        return edgePoint.x - p.x <= hotZoneDepth && edgePoint.x - p.x >= 0 && abs(p.y - edgePoint.y) <= hotZoneHalfHeight
    }
}

enum DialLayout {
    /// Angle (degrees from the pointer, positive = below) of the back chevron inside a group.
    static let chevronAngle: Double = -64
    static let chevronRadius: CGFloat = 108

    /// Centre of a face at slot offset `d` (0 = straight left of the edge point, negative = above).
    static func facePoint(offset d: Double, step: Double = 40, edge: CGPoint = DialMetrics.edgePoint,
                          radius: CGFloat = DialMetrics.faceRadius) -> CGPoint {
        rimPoint(angle: d * step, radius: radius, edge: edge)
    }

    /// Point on a circle of `radius` around the edge point at `angle` degrees from the 180° pointer (positive = below).
    static func rimPoint(angle degrees: Double, radius: CGFloat, edge: CGPoint = DialMetrics.edgePoint) -> CGPoint {
        let phi = degrees * .pi / 180
        return CGPoint(x: edge.x - radius * CGFloat(cos(phi)), y: edge.y + radius * CGFloat(sin(phi)))
    }

    /// Where the back chevron sits (only drawn inside a group).
    static func chevronPoint(edge: CGPoint = DialMetrics.edgePoint) -> CGPoint {
        rimPoint(angle: chevronAngle, radius: chevronRadius, edge: edge)
    }

    /// Is `point` on the back chevron?
    static func hitsChevron(_ point: CGPoint, edge: CGPoint = DialMetrics.edgePoint, hitRadius: CGFloat = 18) -> Bool {
        let c = chevronPoint(edge: edge)
        return hypot(point.x - c.x, point.y - c.y) <= hitRadius
    }

    /// Index of the face under `point` (window coordinates), or nil. `offsets` gives each face's slot offset
    /// and visibility so root (wrapping) and group (flat) levels share the hit test.
    static func faceIndex(at point: CGPoint, slots: [(offset: Double, visibility: Double)], step: Double,
                          edge: CGPoint = DialMetrics.edgePoint, hitRadius: CGFloat = 17) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (i, slot) in slots.enumerated() {
            guard slot.visibility > 0.5 else { continue }
            let c = facePoint(offset: slot.offset, step: step, edge: edge)
            let dist = hypot(point.x - c.x, point.y - c.y)
            if dist <= hitRadius, dist < (best?.distance ?? .infinity) { best = (i, dist) }
        }
        return best?.index
    }
}
