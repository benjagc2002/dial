import CoreGraphics
import SwiftUI

/// The dial silhouette: a semicircle of `radius` centred ON the screen edge, joined to the edge by two
/// concave fillet arcs of radius `fillet`. Each fillet circle is tangent to the edge line and externally
/// tangent to the semicircle, exactly like the notch / Dynamic Island junction.
///
/// Coordinates are y-down (UIKit/SwiftUI style). `edge` is the centre of the semicircle: the point on the
/// screen edge at the vertical middle of the dial. The bulge extends toward negative x (into the screen).
struct BulgeGeometry: Equatable, Sendable {
    var radius: CGFloat = 124
    var fillet: CGFloat = 24

    static let standard = BulgeGeometry()
    /// The resting nub: barely a bump on the bezel.
    static let collapsed = BulgeGeometry(radius: 9, fillet: 12)

    /// Linear blend from `self` (t = 0) to `other` (t = 1); t may overshoot for springs.
    func mixed(with other: BulgeGeometry, _ t: CGFloat) -> BulgeGeometry {
        BulgeGeometry(radius: max(1, radius + (other.radius - radius) * t),
                      fillet: max(1, fillet + (other.fillet - fillet) * min(1, max(0, t))))
    }

    /// Vertical offset (from the dial's centre line) of the fillet circle centres:
    /// `sqrt((r+f)^2 - f^2)` — the distance at which a circle tangent to the edge also touches the semicircle.
    var filletOffsetY: CGFloat { (((radius + fillet) * (radius + fillet)) - fillet * fillet).squareRoot() }

    /// `r / (r+f)`: how far along the line from the semicircle centre to a fillet centre the two arcs touch (relative to their centre distance).
    var tangentRatio: CGFloat { radius / (radius + fillet) }

    /// Half the height the silhouette occupies along the screen edge (where the fillets meet it).
    var footprintHalfHeight: CGFloat { filletOffsetY }

    // MARK: Key points

    func upperFilletCenter(edge: CGPoint) -> CGPoint { CGPoint(x: edge.x - fillet, y: edge.y - filletOffsetY) }
    func lowerFilletCenter(edge: CGPoint) -> CGPoint { CGPoint(x: edge.x - fillet, y: edge.y + filletOffsetY) }

    /// Where the upper fillet leaves the screen edge line.
    func upperEdgeTangent(edge: CGPoint) -> CGPoint { CGPoint(x: edge.x, y: edge.y - filletOffsetY) }
    func lowerEdgeTangent(edge: CGPoint) -> CGPoint { CGPoint(x: edge.x, y: edge.y + filletOffsetY) }

    /// Where the upper fillet meets the semicircle.
    func upperArcTangent(edge: CGPoint) -> CGPoint {
        CGPoint(x: edge.x - fillet * tangentRatio, y: edge.y - filletOffsetY * tangentRatio)
    }
    func lowerArcTangent(edge: CGPoint) -> CGPoint {
        CGPoint(x: edge.x - fillet * tangentRatio, y: edge.y + filletOffsetY * tangentRatio)
    }

    // MARK: Hit testing

    /// Is `point` inside the silhouette, when the whole shape is scaled by `scale` about `edge`?
    func contains(_ point: CGPoint, edge: CGPoint, scale: CGFloat = 1) -> Bool {
        guard scale > 0 else { return false }
        let dx = (edge.x - point.x) / scale      // distance into the screen
        let dy = (point.y - edge.y) / scale
        guard dx >= 0 else { return false }
        if dx * dx + dy * dy <= radius * radius { return true }
        // The concave web between a fillet arc, the edge line and the semicircle.
        let yc = filletOffsetY
        guard dx <= fillet, abs(dy) <= yc else { return false }
        let ddx = dx - fillet
        let ddy = abs(dy) - yc
        return ddx * ddx + ddy * ddy >= fillet * fillet
    }

    // MARK: Path

    func path(edge: CGPoint) -> CGPath {
        let yc = filletOffsetY
        let path = CGMutablePath()
        let upperTop = upperEdgeTangent(edge: edge)
        path.move(to: upperTop)

        // Upper fillet: from the edge tangent (angle 0 about its centre) to the semicircle tangent.
        let aU = atan2(yc, fillet)
        Self.addArc(to: path, center: upperFilletCenter(edge: edge), radius: fillet, from: 0, to: aU)

        // Main semicircle, bulging toward -x. Angles about `edge`.
        let aP = atan2(-yc, -fillet)            // ≈ -100.8°, upper tangent point
        let sweepEnd = -2 * .pi - aP            // ≡ lower tangent point, travelling through 180°
        Self.addArc(to: path, center: edge, radius: radius, from: aP, to: sweepEnd)

        // Lower fillet: from the semicircle tangent down to the edge line.
        Self.addArc(to: path, center: lowerFilletCenter(edge: edge), radius: fillet, from: -aU, to: 0)

        path.closeSubpath()   // straight along the screen edge back to the start
        return path
    }

    /// Appends an arc as cubic Béziers (≤ 90° each). Angles are y-down screen angles, direction = sign of `to - from`.
    static func addArc(to path: CGMutablePath, center: CGPoint, radius: CGFloat, from a0: CGFloat, to a1: CGFloat) {
        let total = a1 - a0
        let segments = max(1, Int((abs(total) / (.pi / 2)).rounded(.up)))
        let delta = total / CGFloat(segments)
        let k = 4.0 / 3.0 * tan(delta / 4)
        var start = a0
        for _ in 0..<segments {
            let end = start + delta
            let p0 = CGPoint(x: center.x + radius * cos(start), y: center.y + radius * sin(start))
            let p1 = CGPoint(x: center.x + radius * cos(end), y: center.y + radius * sin(end))
            let c1 = CGPoint(x: p0.x - k * radius * sin(start), y: p0.y + k * radius * cos(start))
            let c2 = CGPoint(x: p1.x + k * radius * sin(end), y: p1.y - k * radius * cos(end))
            path.addCurve(to: p1, control1: c1, control2: c2)
            start = end
        }
    }
}

/// SwiftUI shape: the right edge of the rect is the screen edge, the centre line is the vertical middle of the dial.
struct BulgeShape: Shape {
    var geometry: BulgeGeometry = .standard

    func path(in rect: CGRect) -> Path {
        Path(geometry.path(edge: CGPoint(x: rect.maxX, y: rect.midY)))
    }
}
