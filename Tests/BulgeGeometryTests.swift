import XCTest
import SwiftUI

final class BulgeGeometryTests: XCTestCase {
    let g = BulgeGeometry(radius: 78, fillet: 18)
    let edge = CGPoint(x: 100, y: 200)

    func testFilletOffsetMatchesFormula() {
        XCTAssertEqual(g.filletOffsetY, ((96.0 * 96.0) - 18.0 * 18.0).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(g.filletOffsetY, 94.29, accuracy: 0.01)
    }

    func testEdgeTangentsLieOnTheEdgeLine() {
        XCTAssertEqual(g.upperEdgeTangent(edge: edge).x, edge.x, accuracy: 1e-9)
        XCTAssertEqual(g.lowerEdgeTangent(edge: edge).x, edge.x, accuracy: 1e-9)
        XCTAssertEqual(g.upperEdgeTangent(edge: edge).y, edge.y - g.filletOffsetY, accuracy: 1e-9)
        XCTAssertEqual(g.lowerEdgeTangent(edge: edge).y, edge.y + g.filletOffsetY, accuracy: 1e-9)
    }

    func testFilletCircleIsTangentToEdgeLine() {
        // Distance from the fillet centre to the edge line x = edge.x equals the fillet radius.
        for c in [g.upperFilletCenter(edge: edge), g.lowerFilletCenter(edge: edge)] {
            XCTAssertEqual(edge.x - c.x, g.fillet, accuracy: 1e-9)
        }
        // And the edge tangent is the foot of that perpendicular.
        XCTAssertEqual(g.upperEdgeTangent(edge: edge).y, g.upperFilletCenter(edge: edge).y, accuracy: 1e-9)
    }

    func testFilletIsExternallyTangentToTheSemicircle() {
        for c in [g.upperFilletCenter(edge: edge), g.lowerFilletCenter(edge: edge)] {
            let d = hypot(c.x - edge.x, c.y - edge.y)
            XCTAssertEqual(d, g.radius + g.fillet, accuracy: 1e-9)
        }
    }

    func testArcTangentPointsLieOnBothCircles() {
        for (t, c) in [(g.upperArcTangent(edge: edge), g.upperFilletCenter(edge: edge)),
                       (g.lowerArcTangent(edge: edge), g.lowerFilletCenter(edge: edge))] {
            XCTAssertEqual(hypot(t.x - edge.x, t.y - edge.y), g.radius, accuracy: 1e-9)   // on the semicircle
            XCTAssertEqual(hypot(t.x - c.x, t.y - c.y), g.fillet, accuracy: 1e-9)         // on the fillet
        }
    }

    func testTangentPointIsCollinearWithBothCentres() {
        let c = g.upperFilletCenter(edge: edge), t = g.upperArcTangent(edge: edge)
        let cross = (t.x - edge.x) * (c.y - edge.y) - (t.y - edge.y) * (c.x - edge.x)
        XCTAssertEqual(cross, 0, accuracy: 1e-9)
    }

    func testPathIsSymmetricAndReachesRadiusIntoTheScreen() {
        let box = g.path(edge: edge).boundingBoxOfPath
        XCTAssertEqual(box.minX, edge.x - g.radius, accuracy: 0.05)
        XCTAssertEqual(box.maxX, edge.x, accuracy: 1e-6)
        XCTAssertEqual(box.minY, edge.y - g.filletOffsetY, accuracy: 0.05)
        XCTAssertEqual(box.maxY, edge.y + g.filletOffsetY, accuracy: 0.05)
    }

    func testPathContainsCentreAndFilletWebButNotOutside() {
        let p = g.path(edge: edge)
        XCTAssertTrue(p.contains(CGPoint(x: edge.x - 40, y: edge.y)))
        XCTAssertFalse(p.contains(CGPoint(x: edge.x - g.radius - 3, y: edge.y)))
        // A point inside the concave web next to the edge, just beyond the semicircle:
        let web = CGPoint(x: edge.x - 2, y: edge.y - 80)
        XCTAssertTrue(p.contains(web))
        // ...and one inside the fillet circle (outside the black).
        let hole = CGPoint(x: edge.x - g.fillet, y: edge.y - g.filletOffsetY + 4)
        XCTAssertFalse(p.contains(hole))
    }

    func testContainsAgreesWithPathAcrossAGrid() {
        let p = g.path(edge: edge)
        var mismatches = 0
        for x in stride(from: edge.x - 90, to: edge.x, by: 1.3) {
            for y in stride(from: edge.y - 110, to: edge.y + 110, by: 1.3) {
                let pt = CGPoint(x: x, y: y)
                if p.contains(pt) != g.contains(pt, edge: edge) { mismatches += 1 }
            }
        }
        // Only sample points hugging an arc may disagree (flattening); anything systematic would be hundreds.
        XCTAssertLessThan(mismatches, 8)
    }

    func testScaledContains() {
        // At 85 % the silhouette reaches only 0.85 * r into the screen.
        let r = g.radius
        XCTAssertTrue(g.contains(CGPoint(x: edge.x - r * 0.8, y: edge.y), edge: edge, scale: 0.85))
        XCTAssertFalse(g.contains(CGPoint(x: edge.x - r * 0.9, y: edge.y), edge: edge, scale: 0.85))
        XCTAssertTrue(g.contains(CGPoint(x: edge.x - r * 0.9, y: edge.y), edge: edge, scale: 1))
        XCTAssertFalse(g.contains(CGPoint(x: edge.x + 1, y: edge.y), edge: edge))
    }

    func testShapePathUsesRectEdge() {
        let rect = CGRect(x: 0, y: 0, width: 90, height: 200)
        let box = BulgeShape(geometry: g).path(in: rect).boundingRect
        XCTAssertEqual(box.maxX, 90, accuracy: 1e-6)
        XCTAssertEqual(box.minX, 90 - 78, accuracy: 0.05)
        XCTAssertEqual(box.midY, 100, accuracy: 0.05)
    }
}
