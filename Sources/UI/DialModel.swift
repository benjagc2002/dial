import SwiftUI
import Combine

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

/// Observable state shared by the dial view, the panel and the controller.
@MainActor
final class DialModel: ObservableObject {
    @Published var tree = DialTree(nodes: [])
    @Published var data: [String: FaceData] = [:]
    @Published var side = DialSide.right
    /// Card actions still running, as "face/action".
    @Published var busy: Set<String> = []
    @Published var nav = DialNavigator(count: 0)
    @Published var hovering = false
    /// Face under the pointer while the mouse button is down (icon scales to 0.92).
    @Published var pressedFace: Int?
    /// Rim icon under the resting pointer: the readout previews it until the pointer moves on.
    @Published var hoveredFace: Int?
    /// Last detent pulse; a new `token` replays the ring pulse.
    @Published var pulse: PulseEvent?
    @Published var motion = MotionPolicy(reduceMotion: false)
    @Published var adjustSession: AdjustSession?
    @Published var adjusting = false
    /// The card beside the dial: on screen, still mounted (animating out), and what it shows.
    @Published var panelVisible = false
    @Published var panelMounted = false
    @Published var panelRoute = PanelRoute.face
    /// The dial's centre in the panel window's coordinates (y down).
    @Published var panelAnchorY: CGFloat = PanelMetrics.windowSize.height / 2
    /// Snapshots only: freeze the pulse at this progress instead of animating.
    var pulseProgressOverride: Double?
    /// Snapshots only: draw the dial this far open (0…1) instead of following `hovering`.
    @Published var openProgress: Double?
    /// Snapshots only: draw the knob view this far in (0…1) instead of following `adjusting`.
    @Published var adjustProgress: Double?

    /// Content scale used by hit testing: the open dial is drawn at 1:1.
    var scale: CGFloat { 1 }

    var faces: [FaceData] { tree.rootFaces(data: data) }

    var position: Double { nav.position }
    var activeIndex: Int { nav.activeIndex }
    var activeFace: FaceData? {
        let f = faces
        return f.indices.contains(activeIndex) ? f[activeIndex] : nil
    }

    /// Children of the active group, in order (empty for a plain face).
    var panelChildren: [FaceData] {
        tree.groupSpec(at: activeIndex).map { tree.children(of: $0, data: data) } ?? []
    }

    /// The child whose details the panel shows, if any.
    var panelChild: FaceData? {
        guard case .child(let id) = panelRoute else { return nil }
        return panelChildren.first { $0.id == id }
    }

    func firePulse(_ faceID: String) {
        if let next = PulseEvent.next(after: pulse, faceID: faceID, policy: motion) { pulse = next }
    }

    func setTree(_ newTree: DialTree) {
        tree = newTree
        nav.reload(count: newTree.nodes.count)
        panelRoute = .face
    }

    func setFace(_ face: FaceData) {
        guard data[face.id] != face else { return }
        data[face.id] = face
    }
}
