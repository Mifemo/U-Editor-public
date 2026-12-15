import Foundation

/// One line of the which-key hint list.
public struct VimHint: Equatable, Sendable {
    public var key: String
    public var detail: String

    public init(key: String, detail: String) {
        self.key = key
        self.detail = detail
    }
}

/// The keys that can follow an unfinished command (shown in a popover while a command is pending).
public enum VimWhichKey {
    private static let motions: [VimHint] = [
        VimHint(key: "w / W", detail: "to next word start"),
        VimHint(key: "b / B", detail: "to previous word start"),
        VimHint(key: "e / E", detail: "to word end"),
        VimHint(key: "$", detail: "to end of line"),
        VimHint(key: "0 / ^", detail: "to line start / first non-blank"),
        VimHint(key: "j / k", detail: "lines down / up"),
        VimHint(key: "h / l", detail: "characters left / right"),
        VimHint(key: "gg / G", detail: "to first / last line"),
        VimHint(key: "{ / }", detail: "to previous / next paragraph"),
        VimHint(key: "f{c} / t{c}", detail: "to / before character"),
        VimHint(key: "F{c} / T{c}", detail: "back to / after character"),
        VimHint(key: "%", detail: "to matching bracket"),
        VimHint(key: "/pattern", detail: "to search match"),
        VimHint(key: "i{obj}", detail: "inner text object"),
        VimHint(key: "a{obj}", detail: "around text object"),
    ]

    private static let objects: [VimHint] = [
        VimHint(key: "w / W", detail: "word"),
        VimHint(key: "( ) b", detail: "parentheses"),
        VimHint(key: "[ ]", detail: "brackets"),
        VimHint(key: "{ } B", detail: "braces"),
        VimHint(key: "< >", detail: "angle brackets"),
        VimHint(key: "\" ' `", detail: "quotes"),
        VimHint(key: "t", detail: "HTML / XML tag"),
        VimHint(key: "p", detail: "paragraph"),
    ]

    private static let gCommands: [VimHint] = [
        VimHint(key: "g", detail: "first line"),
        VimHint(key: "e / E", detail: "end of previous word"),
        VimHint(key: "j / k", detail: "line down / up"),
        VimHint(key: "_", detail: "last non-blank"),
        VimHint(key: "~ / u / U", detail: "toggle / lower / upper case operator"),
        VimHint(key: "J", detail: "join without spaces"),
        VimHint(key: "p / P", detail: "paste, cursor after"),
        VimHint(key: "v", detail: "reselect last selection"),
        VimHint(key: "i / I", detail: "insert at last insert / column 0"),
        VimHint(key: "s", detail: "jump to a label (w b e j k f)"),
    ]

    private static let zCommands: [VimHint] = [
        VimHint(key: "z", detail: "cursor line to center"),
        VimHint(key: "t", detail: "cursor line to top"),
        VimHint(key: "b", detail: "cursor line to bottom"),
    ]

    /// The hints for the unfinished command `pending` (key tokens), or an empty list.
    public static func hints(forPending pending: [String], mode: VimMode, surround: Bool = true) -> [VimHint] {
        var body = pending[...]
        var awaitingRegister = false
        while let first = body.first {
            if first == "\"" {
                if body.count >= 2 {
                    body = body.dropFirst(2)
                } else {
                    body = body.dropFirst()
                    awaitingRegister = true
                }
            } else if first.count == 1, let c = first.first, c.isASCII, c.isNumber, !(first == "0" && body.count == 1) {
                body = body.dropFirst()
            } else {
                break
            }
        }
        guard let first = body.first else {
            if awaitingRegister {
                return [VimHint(key: "a-z", detail: "named register"), VimHint(key: "+ *", detail: "system clipboard"),
                        VimHint(key: "0", detail: "last yank"), VimHint(key: "_", detail: "black hole")]
            }
            return []
        }
        let rest = Array(body.dropFirst())
        let operators = ["d": "delete", "c": "change", "y": "yank", ">": "indent", "<": "unindent", "=": "reindent"]
        if !mode.isVisual, let name = operators[first] {
            return operatorHints(name: name, rest: rest, surround: surround, key: first)
        }
        switch first {
        case "g":
            if rest.isEmpty { return gCommands }
            if rest == ["s"] {
                return [VimHint(key: "w / b / e", detail: "word starts / starts back / ends"),
                        VimHint(key: "j / k", detail: "lines below / above"),
                        VimHint(key: "f{c} / F{c}", detail: "character forward / back")]
            }
            if ["~", "u", "U"].contains(rest[0]) {
                return operatorHints(name: "change case", rest: Array(rest.dropFirst()), surround: surround, key: "g" + rest[0])
            }
            return []
        case "z":
            return rest.isEmpty ? zCommands : []
        case "Z":
            return rest.isEmpty ? [VimHint(key: "Z", detail: "save and close"), VimHint(key: "Q", detail: "close without saving")] : []
        case "m":
            return rest.isEmpty ? [VimHint(key: "a-z", detail: "set mark")] : []
        case "'", "`":
            return rest.isEmpty ? [VimHint(key: "a-z", detail: "jump to mark")] : []
        case "q":
            return rest.isEmpty ? [VimHint(key: "a-z", detail: "record macro into register")] : []
        case "@":
            return rest.isEmpty ? [VimHint(key: "a-z", detail: "play macro"), VimHint(key: "@", detail: "play last macro")] : []
        case "r":
            return rest.isEmpty ? [VimHint(key: "{c}", detail: "replace character")] : []
        case "f", "t", "F", "T":
            return rest.isEmpty ? [VimHint(key: "{c}", detail: "character to find")] : []
        case "i", "a":
            return mode.isVisual && rest.isEmpty ? objects : []
        default:
            return []
        }
    }

    public static func hints(forPending notation: String, mode: VimMode, surround: Bool = true) -> [VimHint] {
        hints(forPending: VimKeys.parse(notation), mode: mode, surround: surround)
    }

    private static func operatorHints(name: String, rest: [String], surround: Bool, key: String) -> [VimHint] {
        var rest = rest[...]
        while let first = rest.first, first.count == 1, let c = first.first, c.isASCII, c.isNumber {
            rest = rest.dropFirst()
        }
        if rest.isEmpty {
            var list = [VimHint(key: String(key.last ?? "?"), detail: "\(name) the line (\(key)\(key.last ?? "?"))")]
            list.append(contentsOf: motions)
            if surround {
                if key == "d" { list.append(VimHint(key: "s{c}", detail: "delete surrounding character")) }
                if key == "c" { list.append(VimHint(key: "s{old}{new}", detail: "change surrounding character")) }
                if key == "y" { list.append(VimHint(key: "s{motion}{c}", detail: "surround with character")) }
            }
            return list
        }
        if rest.count == 1, rest[rest.startIndex] == "i" || rest[rest.startIndex] == "a" { return objects }
        if rest.count == 1, rest[rest.startIndex] == "g" { return [VimHint(key: "g", detail: "to first line"), VimHint(key: "e / E", detail: "to end of previous word"), VimHint(key: "j / k", detail: "line down / up")] }
        if rest.count == 1, rest[rest.startIndex] == "s", surround {
            return [VimHint(key: "( ) [ ] { } < > \" ' `", detail: "delimiter"), VimHint(key: "t", detail: "HTML tag")]
        }
        return []
    }
}
