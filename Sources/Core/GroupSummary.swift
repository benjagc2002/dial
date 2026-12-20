import Foundation

enum GroupSummary {
    /// The root-level face of a group: icon, a segmented ring (one segment per child), the child count
    /// or "N alerts", and "NAME ›".
    static func make(_ spec: GroupSpec, children: [FaceData]) -> FaceData {
        let segments: [SegmentState] = children.map { child in
            if child.alert { return .alert }
            return child.value == "—" ? .unavailable : .normal
        }
        let alerts = segments.filter { $0 == .alert }.count
        let value: String
        switch alerts {
        case 0: value = "\(children.count)"
        case 1: value = "1 alert"
        default: value = "\(alerts) alerts"
        }
        return FaceData(id: "group:\(spec.name)", name: spec.name, icon: spec.icon,
                        colorHex: spec.colorHex ?? FaceColors.group, value: value,
                        caption: spec.name.uppercased() + " ›", ring: nil, alert: alerts > 0,
                        detail: children.map { DetailRow(label: $0.name, value: $0.value) },
                        group: GroupInfo(segments: segments))
    }
}
