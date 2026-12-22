import SwiftUI

/// The frames of the README animation: open → knob → rotate → music → a group → one of its faces.
/// Each frame is a still of the real views at an interpolated state; `hold` is how many 1/12 s ticks it lasts.
@MainActor
enum Storyboard {
    struct Frame {
        var hold: Int
        var view: @MainActor () -> SnapshotScene
    }

    static func frames() -> [Frame] {
        let data = DemoData.faces()
        let tree = DemoData.groupTree
        var started = data
        started["focus"]?.value = "40:00"
        started["focus"]?.ring = 1
        started["focus"]?.caption = "Focus · 40 min"

        func model(data d: [String: FaceData]? = nil, position: Double = 0, open: Double? = nil) -> DialModel {
            let m = DialModel()
            m.tree = tree
            m.data = d ?? data
            m.nav = DialNavigator(count: tree.nodes.count)
            m.nav.set(position: position)
            m.hovering = open != 0
            m.openProgress = open
            return m
        }
        func card(_ m: DialModel, child: String? = nil) -> SnapshotScene {
            m.panelMounted = true; m.panelVisible = true
            m.panelRoute = child.map { .child($0) } ?? .face
            return SnapshotScene(model: m)
        }
        func session(_ value: Double) -> AdjustSession {
            let f = data["focus"]!
            var spec = f.adjust!; spec.value = 25
            return AdjustSession(faceID: f.id, faceName: f.name, colorHex: f.colorHex, spec: spec, value: value,
                                 hint: f.adjustHint ?? "release ⌥ to apply")
        }
        var out: [Frame] = []
        func add(_ hold: Int = 1, _ make: @escaping @MainActor () -> SnapshotScene) { out.append(Frame(hold: hold, view: make)) }

        // 1. Rest nub → springs open.
        add(8) { SnapshotScene(model: model(open: 0)) }
        for o in [0.35, 0.7, 1.0] { add(o == 1 ? 10 : 1) { SnapshotScene(model: model(open: o)) } }

        // 2. ⌥ + scroll: the knob replaces the arc, 25 → 40, release starts the timer.
        for mix in [0.5, 1.0] {
            add(1) { let m = model(); m.adjustSession = session(25); m.adjustProgress = mix
                return SnapshotScene(model: m, adjustPill: "5 min per step") }
        }
        for v in [25.0, 30, 35, 40] {
            add(v == 40 ? 8 : 3) { let m = model(); m.adjustSession = session(v); m.adjustProgress = 1
                return SnapshotScene(model: m, adjustPill: "5 min per step") }
        }
        add(1) { let m = model(data: started); m.adjustSession = session(40); m.adjustProgress = 0.5
            return SnapshotScene(model: m) }
        add(8) { SnapshotScene(model: model(data: started)) }

        // 3. Rotate Focus → Meeting → System → Music; the card follows.
        for p in [0.25, 0.5, 0.75] { add(1) { card(model(data: started, position: p)) } }
        add(6) { card(model(data: started, position: 1)) }
        for p in [1.25, 1.5, 1.75] { add(1) { card(model(data: started, position: p)) } }
        add(9) { card(model(data: started, position: 2)) }

        // 4. A tile opens its details in the same card, and back.
        add(12) { card(model(data: started, position: 2), child: "battery") }
        add(5) { card(model(data: started, position: 2)) }
        for p in [2.25, 2.5, 2.75] { add(1) { card(model(data: started, position: p)) } }
        add(16) { card(model(data: started, position: 3)) }

        // 5. Pointer leaves: it closes back into the bezel.
        for o in [0.6, 0.25] { add(1) { SnapshotScene(model: model(data: started, position: 3, open: o)) } }
        add(10) { SnapshotScene(model: model(data: started, position: 3, open: 0)) }
        return out
    }
}
