import Foundation

/// The icons offered by the editor. `words` adds what people actually type.
enum SymbolSet {
    static let words: [String: String] = [
        "timer": "focus clock pomodoro", "dollarsign": "money revenue sales", "chart.line.uptrend.xyaxis": "growth stats graph",
        "drop": "water", "cup.and.saucer": "coffee tea", "dumbbell": "gym workout", "figure.run": "exercise sport", "bolt": "energy power",
        "house": "home", "lightbulb": "light lamp", "lock": "vpn security", "network": "vpn internet", "wifi": "internet", "cloud.sun": "weather",
        "envelope": "mail email", "bubble": "chat message", "cart": "shopping store orders", "shippingbox": "package delivery",
        "terminal": "code console", "chevron.left.forwardslash.chevron.right": "code dev", "arrow.triangle.pull": "github pr git",
        "arrow.triangle.branch": "git branch", "checkmark.seal": "ci build ok", "ladybug": "bug issue", "server.rack": "deploy hosting",
        "sparkles": "ai", "brain": "ai mind", "music.note": "song", "headphones": "music audio", "camera": "photo", "airplane": "travel flight",
        "car": "drive traffic", "tram": "metro train bus", "bicycle": "bike", "fork.knife": "food eat", "pawprint": "pet dog cat",
        "leaf": "plant nature", "bed.double": "sleep", "moon": "night sleep", "heart": "health love", "pills": "medicine", "book": "read study",
        "graduationcap": "school study", "calendar": "date meeting", "checklist": "todo tasks", "flag": "goal", "target": "goal focus",
        "trophy": "win goal", "gamecontroller": "games", "gift": "birthday", "creditcard": "bank payment", "bitcoinsign": "crypto",
        "eye": "views visits", "person.2": "users people followers", "star": "rating review favorite", "globe": "web site internet",
    ]

    static let names = """
    timer clock alarm hourglass calendar checklist target flag trophy star heart bolt flame drop leaf sun.max moon cloud.sun cloud.rain snowflake
    house lightbulb fan lock key wifi network antenna.radiowaves.left.and.right server.rack externaldrive internaldrive cpu memorychip display laptopcomputer keyboard
    printer battery.75percent powerplug terminal chevron.left.forwardslash.chevron.right curlybraces arrow.triangle.pull arrow.triangle.branch checkmark.seal ladybug
    hammer wrench.adjustable sparkles brain wand.and.stars paintbrush photo camera video music.note headphones speaker.wave.2 mic play.circle gamecontroller
    envelope bubble bell phone paperplane person person.2 globe link magnifyingglass bookmark book graduationcap newspaper doc.text folder tray square.grid.2x2
    dollarsign creditcard cart bag shippingbox storefront chart.line.uptrend.xyaxis chart.bar chart.pie percent eurosign bitcoinsign eye hand.thumbsup
    figure.run dumbbell bed.double pills cross.case cup.and.saucer fork.knife pawprint tree airplane car tram bicycle map mappin.and.ellipse
    gift party.popper ticket film tv puzzlepiece.extension dice scissors trash archivebox clipboard pencil gauge.with.needle thermometer.medium power arrow.clockwise
    """.split(whereSeparator: \.isWhitespace).map(String.init)
}
