import Foundation

/// Faces made by filling in a form. Each one becomes an ordinary script in `faces/`, so it can be read, edited and
/// shared like any other.
enum FaceTemplate: Equatable, Sendable {
    case website(String)
    case app(path: String)
    case shortcut(String)
    case counter(goal: Int?, daily: Bool)
    case countdown(DateComponents)

    struct Script: Equatable, Sendable {
        var fileName: String
        var code: String
    }

    /// nil when a field is missing or makes no sense. `taken` are the script ids already in the folder.
    func script(name: String, icon: String? = nil, taken: Set<String> = []) -> Script? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = ScriptText.freeID(ScriptText.slug(name), taken: taken)
        switch self {
        case .website(let text):
            guard let url = Self.webAddress(text) else { return nil }
            return Script(fileName: "\(id).1d.sh", code: Self.launcher(name, icon ?? "globe", 0x5AC8FA, open: url, verb: "Open"))
        case .app(let path):
            guard path.hasPrefix("/"), path.hasSuffix(".app") else { return nil }
            return Script(fileName: "\(id).1d.sh", code: Self.launcher(name, icon ?? "app.dashed", 0x3D7BFD,
                                                                      open: "cmd:open \(ScriptText.shellQuoted(path))", verb: "Open"))
        case .shortcut(let shortcut):
            let shortcut = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !shortcut.isEmpty else { return nil }
            let encoded = shortcut.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? shortcut
            return Script(fileName: "\(id).1d.sh", code: Self.launcher(name, icon ?? "wand.and.stars", 0xFF6B8B,
                                                                      open: "shortcut://\(encoded)", verb: "Run"))
        case .counter(let goal, let daily):
            if let goal, goal < 1 { return nil }
            return Script(fileName: "\(id).\(daily ? "1m" : "1h").sh", code: Self.counter(name, icon ?? "plus.circle", goal: goal, daily: daily))
        case .countdown(let day):
            guard let y = day.year, let m = day.month, let d = day.day, (1...9999).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
            return Script(fileName: "\(id).1m.sh", code: Self.countdown(name, icon ?? "calendar", date: String(format: "%04d-%02d-%02d", y, m, d)))
        }
    }

    /// "github.com/pulls" → "https://github.com/pulls". Only web addresses: a form must never end up running a command.
    static func webAddress(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(where: \.isWhitespace) else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let u = URLComponents(string: t), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = u.host, host.contains(".") || host == "localhost" else { return nil }
        return t
    }

    // MARK: Scripts

    private static func launcher(_ name: String, _ icon: String, _ color: UInt32, open: String, verb: String) -> String {
        """
        #!/bin/sh
        # Made with Dial. Clicking the middle of the dial opens it.
        cat <<'JSON'
        {
          "value": \(ScriptText.json(verb)), "caption": \(ScriptText.json(name)), "title": \(ScriptText.json(name)),
          "icon": \(ScriptText.json(icon)), "color": "\(HexColor.format(color))",
          "open": \(ScriptText.json(open)), "openLabel": \(ScriptText.json("\(verb) \(name)")),
          "click": "open"
        }
        JSON

        """
    }

    private static func counter(_ name: String, _ icon: String, goal: Int?, daily: Bool) -> String {
        let n = ScriptText.heredocJSON(name)
        let caption = goal.map { "of \($0)\(daily ? " today" : "")" } ?? (daily ? "today" : name)
        let ring = goal == nil ? "" : #""ring": $(awk "BEGIN { print ($count >= $goal) ? 1 : $count / $goal }"),"#
        let chart = !daily ? "" : """
            { "type": "chart", "style": "bars", "label": "Last 7 days", "values": [${week#,}], "range": ["$(date -v-6d +%a)", "Today"] },

        """
        return """
        #!/bin/sh
        # Made with Dial. Clicking the middle of the dial adds one.
        dir="${DIAL_STATE_DIR:-$HOME/.local/state/dial}/$DIAL_FACE_ID"; mkdir -p "$dir"
        read_n() { n=$(cat "$1" 2>/dev/null); case "$n" in ''|*[!0-9]*) echo 0;; *) echo "$n";; esac; }
        \(daily ? #"file="$dir/$(date +%F)""# : #"file="$dir/total""#)
        \(goal.map { "goal=\($0)" } ?? "")
        count=$(read_n "$file")

        case "$DIAL_ACTION" in
          add)    count=$((count + 1)); echo "$count" > "$file" ;;
          remove) [ "$count" -gt 0 ] && count=$((count - 1)); echo "$count" > "$file" ;;
          reset)  count=0; echo 0 > "$file" ;;
        esac
        \(daily ? #"week=""; for ago in 6 5 4 3 2 1 0; do week="$week,$(read_n "$dir/$(date -v-${ago}d +%F)")"; done"# : "")

        cat <<JSON
        {
          "value": "$count", "caption": \(ScriptText.heredocJSON(caption)), "title": \(n),
          "icon": \(ScriptText.json(icon)), "color": "#4ade80", \(ring)
          "click": "add",
          "card": [
            { "type": "buttons", "items": [
              { "icon": "minus", "action": "remove" },
              { "label": "Add one", "icon": "plus", "action": "add", "primary": true } ] },
        \(chart)    { "type": "buttons", "items": [ { "label": "Start over", "action": "reset" } ] }
          ]
        }
        JSON

        """
    }

    private static func countdown(_ name: String, _ icon: String, date: String) -> String {
        """
        #!/bin/sh
        # Made with Dial. Change the date below whenever you like.
        date="\(date)"
        # Both days as UTC midnights, so a clock change never adds or drops a day.
        utc() { date -j -u -f "%Y-%m-%d %H:%M:%S" "$1 00:00:00" +%s; }
        left=$(( ($(utc "$date") - $(utc "$(date +%F)")) / 86400 ))
        if   [ "$left" -eq 0 ];  then value="Today"; caption=""
        elif [ "$left" -eq 1 ];  then value="1";      caption="day left"
        elif [ "$left" -gt 1 ];  then value="$left";  caption="days left"
        elif [ "$left" -eq -1 ]; then value="1";      caption="day ago"
        else                          value="${left#-}"; caption="days ago"; fi

        cat <<JSON
        {
          "value": "$value", "caption": "$caption", "title": \(ScriptText.heredocJSON(name)),
          "icon": \(ScriptText.json(icon)), "color": "#ff9f43",
          "card": [
            { "type": "text", "style": "title", "text": "$value $caption" },
            { "type": "text", "style": "note", "text": "$(date -j -f %Y-%m-%d "$date" "+%A, %d %B %Y")" }
          ]
        }
        JSON

        """
    }
}

/// Putting what people type inside a shell script without it ever becoming code.
enum ScriptText {
    /// A JSON string literal. Newlines are escaped, so it always stays on one line.
    static func json(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else { return "\"\"" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The same, inside an unquoted here-document, where `$`, a backtick and a backslash still mean something.
    static func heredocJSON(_ text: String) -> String {
        json(text).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "$", with: "\\$").replacingOccurrences(of: "`", with: "\\`")
    }

    static func shellQuoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// "Días de playa!" → "dias-de-playa".
    static func slug(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let mapped = String(plain.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        let s = mapped.split(separator: "-").joined(separator: "-").prefix(40)
        return s.isEmpty ? "face" : String(s)
    }

    static func freeID(_ id: String, taken: Set<String>) -> String {
        var out = id, n = 2
        while taken.contains(out) { out = "\(id)-\(n)"; n += 1 }
        return out
    }
}
