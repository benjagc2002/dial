import SwiftUI
import Combine

/// A level of the dial as it was drawn: kept for the cross-fade when entering or leaving a group.
struct LevelSnapshot: Equatable {
    var faces: [FaceData]
    var position: Double
    var inGroup: Bool
}

/// The ⌥ + scroll knob while it is in use.
struct AdjustSession: Equatable {
    var faceID: String
    var faceName: String
    var colorHex: UInt32
    var spec: AdjustSpec
    /// Current (uncommitted) value.
    var value: Double
    var hint: String
}

/// Observable state shared by the dial view, the bubble view and the controller.
@MainActor
final class DialModel: ObservableObject {
    @Published var tree = DialTree(nodes: [])
    @Published var data: [String: FaceData] = [:]
    @Published var nav = DialNavigator(root: [])
    @Published var hovering = false
    /// Face under the pointer while the mouse button is down (icon scales to 0.92).
    @Published var pressedFace: Int?
    /// Last detent pulse; a new `token` replays the ring pulse.
    @Published var pulse: PulseEvent?
    @Published var motion = MotionPolicy(reduceMotion: false)
    /// Cross-fade between levels: `previous` fades out while the current level fades in (`blend` 0 → 1).
    @Published var previous: LevelSnapshot?
    @Published var blend: Double = 1
    /// +1 when entering a group, -1 when leaving it.
    @Published var levelDirection: Double = 1
    @Published var adjustSession: AdjustSession?
    @Published var adjusting = false
    /// Snapshots only: freeze the pulse at this progress instead of animating.
    var pulseProgressOverride: Double?
    /// Snapshots only: draw the dial this far open (0…1) instead of following `hovering`.
    @Published var openProgress: Double?
    /// Snapshots only: draw the knob view this far in (0…1) instead of following `adjusting`.
    @Published var adjustProgress: Double?

    /// Content scale used by hit testing: the open dial is drawn at 1:1.
    var scale: CGFloat { 1 }

    var faces: [FaceData] {
        if let g = nav.group { return tree.groupFaces(at: g, data: data) }
        return tree.rootFaces(data: data)
    }

    var position: Double { nav.displayPosition }
    var activeIndex: Int { nav.activeIndex }
    var activeFace: FaceData? {
        let f = faces
        return f.indices.contains(activeIndex) ? f[activeIndex] : nil
    }

    var snapshot: LevelSnapshot { LevelSnapshot(faces: faces, position: nav.position, inGroup: nav.inGroup) }

    /// "System › Battery" while inside a group.
    var breadcrumb: String? {
        guard let g = nav.group, let spec = tree.groupSpec(at: g) else { return nil }
        let child = activeFace?.name ?? ""
        return child.isEmpty ? spec.name : "\(spec.name) › \(child)"
    }

    func firePulse(_ faceID: String) {
        if let next = PulseEvent.next(after: pulse, faceID: faceID, policy: motion) { pulse = next }
    }

    func setTree(_ newTree: DialTree) {
        tree = newTree
        nav.reload(root: newTree.shapes)
    }

    func setFace(_ face: FaceData) {
        guard data[face.id] != face else { return }
        data[face.id] = face
    }
}
