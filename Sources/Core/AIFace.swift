import Foundation

/// "Create with AI": Dial writes the question, the user takes it to whichever assistant they use, and brings the
/// answer back. Nothing is sent anywhere by Dial, and nothing runs until the user has seen the code and said so.
enum AIFace {
    /// A script found in an answer.
    struct Draft: Equatable, Sendable {
        var id: String
        var interval: String
        var ext: String
        var code: String
        var fileName: String { "\(id).\(interval).\(ext)" }
    }

    enum Problem: Error, Equatable {
        case empty, noScript, tooLong

        var text: String {
            switch self {
            case .empty: "Copy the assistant's answer first, then paste it here."
            case .noScript: "There is no script in that answer. It should start with “#!”. Ask for the complete script in one code block."
            case .tooLong: "That is far longer than a face needs. Ask for a shorter script."
            }
        }
    }

    static let maxLength = 60_000

    /// Finds the script in an answer: the first code block that starts with `#!`, or the whole text if it does.
    static func read(_ answer: String, description: String = "", taken: Set<String> = []) -> Result<Draft, Problem> {
        let text = answer.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.empty) }
        guard let code = script(in: text) else { return .failure(.noScript) }
        guard code.utf8.count <= maxLength else { return .failure(.tooLong) }

        // "# dial: water.1h.sh", in the first lines.
        var id = "", interval = "5m"
        let ext = fileExtension(shebang: code.prefix { $0 != "\n" }.lowercased())
        for line in code.split(separator: "\n").prefix(6) {
            guard let r = line.range(of: "dial:", options: .caseInsensitive), line.first == "#" || line.hasPrefix("//") else { continue }
            let parts = line[r.upperBound...].trimmingCharacters(in: .whitespaces).split(separator: ".").map(String.init)
            if let first = parts.first { id = ScriptText.slug(first) }
            if parts.count > 1, PluginFile.parseInterval(parts[1]) != nil, parts[1].dropLast().allSatisfy(\.isNumber) { interval = parts[1] }
            break
        }
        if id.isEmpty { id = ScriptText.slug(description.split(separator: " ").prefix(4).joined(separator: " ")) }
        return .success(Draft(id: ScriptText.freeID(id, taken: taken), interval: interval, ext: ext, code: code))
    }

    private static func script(in text: String) -> String? {
        func clean(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.hasPrefix("#!") ? t + "\n" : nil
        }
        var block: [Substring]?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let b = block { if let found = clean(b.joined(separator: "\n")) { return found }; block = nil } else { block = [] }
            } else { block?.append(line) }
        }
        // An answer cut before its closing fence is not a whole script: refuse it rather than run half of it.
        return block == nil ? clean(text) : nil
    }

    private static func fileExtension(shebang: String) -> String {
        if shebang.contains("python") { return "py" }
        if shebang.contains("node") || shebang.contains("osascript") { return "js" }
        if shebang.contains("ruby") { return "rb" }
        if shebang.contains("swift") { return "swift" }
        return "sh"
    }

    /// Things in the code worth a second look. A reading aid, not a safety check: the window says so.
    static func notes(_ code: String) -> [String] {
        func has(_ pattern: String) -> Bool { code.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        var out: [String] = []
        if code.unicodeScalars.contains(where: { (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value) || (0x200B...0x200F).contains($0.value) || $0.value == 0xFEFF }) {
            out.append("Contains invisible characters, so what you read may not be what runs.")
        }
        if has(#"\bsudo\b|with administrator privileges"#) { out.append("Asks for administrator rights. A face should never need them.") }
        if has(#"\|\s*(ba|z)?sh\b|\beval\b|base64\s+(-d|-D|--decode)"#) { out.append("Runs code it builds or downloads.") }
        if has(#"\brm\s|\bunlink\b|rmtree|os\.remove|\btrash\b"#) { out.append("Deletes files.") }
        if has(#"security\s+(find|dump)|\.ssh|\.aws|cookies|keychain"#) { out.append("Reads passwords, keys or cookies.") }
        let hosts = Self.hosts(code)
        if !hosts.isEmpty { out.append("Mentions \(hosts.prefix(4).joined(separator: ", "))\(hosts.count > 4 ? " and \(hosts.count - 4) more" : "").") }
        else if has(#"\bcurl\b|\bwget\b|urllib|requests\.|fetch\("#) { out.append("Uses the internet.") }
        if has(#"\btell\s+app|\bApplication\("#) { out.append("Controls other apps. macOS will ask you first.") }
        return out
    }

    static func hosts(_ code: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"https?://([A-Za-z0-9.-]+)"#) else { return [] }
        let ns = code as NSString
        var out: [String] = []
        for m in re.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
            let h = ns.substring(with: m.range(at: 1)).lowercased()
            if !out.contains(h) { out.append(h) }
        }
        return out
    }

    /// "5m" → "every 5 minutes".
    static func every(_ interval: String) -> String {
        guard let unit = interval.last, let n = Int(interval.dropLast()) else { return "every minute" }
        let word = switch unit { case "s": "second"; case "h": "hour"; case "d": "day"; default: "minute" }
        return n == 1 ? "every \(word)" : "every \(n) \(word)s"
    }

    // MARK: What to ask

    static func prompt(_ description: String) -> String {
        """
        Write a script for Dial, a small app for macOS that shows live information on the edge of the screen.

        What I want it to show or do:
        \(description.trimmingCharacters(in: .whitespacesAndNewlines))

        \(rules)
        """
    }

    /// For when the first try did not work.
    static func fix(_ draft: Draft, error: String) -> String {
        """
        The Dial script you wrote does not work. When Dial ran it, this happened:
        \(error)

        This is the script:
        ```
        \(draft.code)```

        Find out why and send the complete corrected script, following the same rules:

        \(rules)
        """
    }

    static let rules = """
    HOW IT WORKS
    - Dial runs the script every so often and reads ONE JSON object from standard output. Nothing else may be printed there; errors go to stderr.
    - It must finish in under 20 seconds, and it has no terminal and no input.

    YOUR ANSWER
    - One complete script in a single code block. The first line is `#!/bin/sh`. The second line is `# dial: <name>.<interval>.sh`, with a short lowercase name (letters, numbers and hyphens) and how often it runs: `10s`, `5m`, `1h`… Choose something reasonable; for internet services, no more often than every 5 minutes.
    - After the code block, tell me in one or two sentences what it does and whether I have to install or fill in anything.

    RULES
    - Only use what comes with macOS: sh, curl, awk, sed, date (BSD: `date -v-1d`), osascript, defaults, pmset, sqlite3. Do not count on jq, python3 or node. To read JSON use `osascript -l JavaScript`. If something else is truly necessary, check that it is installed and say so in the face when it is not.
    - Never build JSON by joining pieces of text. Get the data with sh, then make the JSON with this as the last command, writing straight to standard output:
        osascript -l JavaScript - "$price" "$list" <<'JS'
        function run(args) {
          const [price, list] = args
          return JSON.stringify({ value: price, caption: "today", card: [] })
        }
        JS
    - /bin/sh on macOS is bash 3.2, and a here-document inside $( ) breaks when it contains quotes. Never write `$(command <<…)`.
    - If something fails (no internet, missing setup), still print JSON: "value": "—" and a short explanation in "caption".
    - Never use sudo, never delete or change my files, never download code and run it.
    - Never write passwords or keys in the script. If one is needed, read it from a file in ~/.config/dial/secrets/ and tell me which file to create.
    - Keep saved data in "${DIAL_STATE_DIR:-$HOME/.local/state/dial}/$DIAL_FACE_ID/".

    THE JSON
    - "value" (required): the big text, very short, 7 characters at most. "caption": a small label under it, up to 16 characters.
    - "title": the name of the face. "icon": the exact name of an SF Symbol. "color": "#rrggbb".
    - "ring": progress from 0 to 1. "alert": true only when it needs my attention.
    - "open": what its button does: an https:// address, "shortcut://<name of an Apple Shortcut>" or "cmd:<shell command>". "openLabel": the text of that button.
    - "click": what clicking the middle of the dial does: "open", or the name of an action.
    - "card": a list of blocks, from top to bottom, for the details:
      {"type":"text","text":"…","style":"title" | "body" | "note"}
      {"type":"row","label":"…","value":"…"}
      {"type":"bar","label":"…","value":0.4,"text":"…","note":"…"}
      {"type":"stats","items":[{"label":"…","value":"…"}]}
      {"type":"chart","style":"line" | "bars","label":"…","text":"…","values":[1,2,3],"range":["Mon","Today"]}
      {"type":"list","items":[{"title":"…","subtitle":"…","value":"…","icon":"…","open":"…"}]}
      {"type":"buttons","items":[{"label":"…","icon":"…","primary":true,"action":"…"}]}
      {"type":"toggle","label":"…","on":true,"action":"…"}
      {"type":"slider","label":"…","value":5,"min":0,"max":10,"step":1,"action":"…"}
    - "action" is any word: when I touch it, Dial runs the script again with that word in $DIAL_ACTION (and the new value in $DIAL_VALUE: true, false or a number), and shows the JSON it prints. A button can have "open" instead of "action".
    - Colors, fonts and backgrounds of the card are Dial's; only choose what goes in it. Fewer blocks are better.
    """
}
