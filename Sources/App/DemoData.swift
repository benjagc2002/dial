import Foundation

/// Synthetic faces for `-snapshot` (never real data).
enum DemoData {
    static func faces() -> [String: FaceData] {
        func e(_ id: String) -> FaceCatalog.Entry { FaceCatalog.entry(id)! }
        var out: [String: FaceData] = [:]

        var focus = FaceData(id: "focus", name: "Focus", icon: e("focus").icon, colorHex: e("focus").colorHex,
                             value: "18:12", caption: "Focus · 25 min", ring: 0.72,
                             detail: [DetailRow(label: "Started with", value: "25 min"), DetailRow(label: "Ends at", value: "3:42 PM")],
                             action: .dial("focus/stop"), actionLabel: "Stop timer",
                             adjust: AdjustSpec(value: 25, min: 5, max: 90, step: 5, unit: "min"),
                             headline: "Focus session", subheadline: "18 min left")
        focus.adjustHint = "release ⌥ to start"
        out["focus"] = focus

        out["meeting"] = FaceData(id: "meeting", name: "Meeting", icon: e("meeting").icon, colorHex: e("meeting").colorHex,
                                  value: "12m", caption: "Meeting", ring: 0.8,
                                  detail: [DetailRow(label: "After", value: "3:30 PM 1:1 Ana"), DetailRow(label: "Free", value: "from 4:00 PM")],
                                  action: .url("https://meet.google.com/abc-defg-hij"), actionLabel: "Join",
                                  headline: "Weekly design", subheadline: "in 12 min · Meet")

        let song = NowPlaying(player: .spotify, isPlaying: true, title: "Midnight City", artist: "M83", album: "Hurry Up, We’re Dreaming",
                              position: 102, duration: 243, volume: 45, shuffle: true, repeating: false, sampledAt: Date())
        out["music"] = FaceData(id: "music", name: "Music", icon: e("music").icon, colorHex: 0xC77DFF,
                                value: song.title, caption: song.artist, ring: song.progress(at: song.sampledAt),
                                adjust: AdjustSpec(value: 45, min: 0, max: 100, step: 5, unit: "%"),
                                adjustHint: "Spotify volume",
                                music: MusicState(now: song, player: .spotify, installed: MusicPlayer.allCases))

        out["battery"] = FaceData(id: "battery", name: "Battery", icon: "battery.25percent", colorHex: FaceColors.alert,
                                  value: "18%", caption: "Battery · 40 min", ring: 0.18, alert: true,
                                  detail: [DetailRow(label: "Source", value: "Battery"), DetailRow(label: "Time left", value: "40 min")],
                                  action: FaceAction.parse("x-apple.systempreferences:com.apple.Battery-Settings.extension"),
                                  actionLabel: "Battery settings", subheadline: "Running low")
        out["cpu"] = FaceData(id: "cpu", name: "CPU", icon: e("cpu").icon, colorHex: e("cpu").colorHex,
                              value: "24%", caption: "CPU load", ring: 0.24,
                              detail: [DetailRow(label: "Cores", value: "10")],
                              action: FaceAction.parse("cmd:open -a 'Activity Monitor'"), actionLabel: "Activity Monitor")
        out["memory"] = FaceData(id: "memory", name: "Memory", icon: e("memory").icon, colorHex: e("memory").colorHex,
                                 value: "61%", caption: "Memory in use", ring: 0.61,
                                 detail: [DetailRow(label: "In use", value: "10 GB"), DetailRow(label: "Installed", value: "16 GB")],
                                 action: FaceAction.parse("cmd:open -a 'Activity Monitor'"), actionLabel: "Activity Monitor")
        out["disk"] = FaceData(id: "disk", name: "Disk", icon: e("disk").icon, colorHex: e("disk").colorHex,
                               value: "412 GB", caption: "Free on this Mac", ring: 0.55,
                               detail: [DetailRow(label: "Used", value: "506 GB"), DetailRow(label: "Total", value: "918 GB")],
                               action: FaceAction.parse("x-apple.systempreferences:com.apple.settings.Storage"), actionLabel: "Storage settings")
        out["plugin:github-prs"] = FaceData(id: "plugin:github-prs", name: "GitHub PRs", icon: "arrow.triangle.pull",
                                            colorHex: 0xA78BFA, value: "3", caption: "PRs", ring: 0.4, alert: true,
                                            detail: [DetailRow(label: "Waiting", value: "2 days"), DetailRow(label: "Oldest", value: "fix-login")],
                                            action: FaceAction.parse("https://github.com/pulls"))
        out["plugin:ci"] = FaceData(id: "plugin:ci", name: "CI", icon: "checkmark.seal", colorHex: 0x4ADE80,
                                    value: "Green", caption: "main", ring: 1,
                                    detail: [DetailRow(label: "Last run", value: "4 min ago")],
                                    action: FaceAction.parse("https://github.com/actions"))
        let water = """
        {"value":"6","caption":"of 8 glasses","title":"Water","icon":"drop","color":"#5ac8fa","ring":0.75,"card":[
        {"type":"text","style":"title","text":"6 of 8 glasses"},{"type":"text","style":"note","text":"2 to go"},
        {"type":"buttons","items":[{"icon":"minus","action":"remove"},{"label":"Drink one","icon":"drop","action":"add","primary":true}]},
        {"type":"chart","style":"bars","label":"Last 7 days","values":[5,8,7,4,8,9,6],"range":["Wed","Today"]},
        {"type":"slider","label":"Daily goal","action":"goal","value":8,"min":4,"max":16}]}
        """
        let shop = """
        {"value":"$248","caption":"Today","title":"Store","icon":"storefront","color":"#4ade80","card":[
        {"type":"stats","items":[{"label":"Orders","value":"12"},{"label":"Visits","value":"431"},{"label":"Rate","value":"2.8%"}]},
        {"type":"chart","label":"Sales","text":"$248","values":[90,120,80,160,140,210,190,248],"range":["8 AM","Now"]},
        {"type":"list","items":[{"title":"Order 1042","subtitle":"2 items","value":"$38","icon":"shippingbox","open":"example.com"},{"title":"Order 1041","subtitle":"1 item","value":"$19","icon":"shippingbox","open":"example.com"}]},
        {"type":"bar","label":"Monthly goal","value":0.62,"note":"9 days left"},
        {"type":"toggle","label":"Accepting orders","on":true,"action":"open"}]}
        """
        for (id, json) in [("plugin:water", water), ("plugin:store", shop)] {
            if case .success(let o) = PluginOutput.parse(Data(json.utf8)) { out[id] = o.face(id: id, fallbackName: id) }
        }
        return out
    }

    static let cardTree = DialTree(nodes: ["focus", "plugin:water", "plugin:store", "music", "battery"].map { .face($0) })

    /// Root of the "rest" scene: six faces, Focus in the middle.
    static let restTree = DialTree(nodes: ["meeting", "music", "focus", "battery", "disk", "plugin:github-prs"].map { .face($0) })

    /// Root with two groups: System (one child needs attention) and Work.
    static let groupTree = DialTree(nodes: [
        .face("focus"), .face("meeting"),
        .group(GroupSpec(name: "System", icon: "square.grid.2x2", colorHex: nil, faces: ["cpu", "battery", "memory", "disk"])),
        .face("music"),
        .group(GroupSpec(name: "Work", icon: "folder", colorHex: nil, faces: ["plugin:github-prs", "plugin:ci"])),
    ])
}
