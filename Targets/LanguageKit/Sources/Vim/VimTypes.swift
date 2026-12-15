import Foundation

/// The modes of the Vim engine.
public enum VimMode: String, Sendable, Equatable {
    case normal, insert, visual, visualLine, visualBlock, replace
    /// Typing an ex command (`:`) or a search pattern (`/`, `?`).
    case commandLine
    /// Choosing one of the labels of an easymotion-style jump.
    case jump

    /// The text shown in the status bar ("NORMAL", "INSERT", ...).
    public var label: String {
        switch self {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .visual: return "VISUAL"
        case .visualLine: return "V-LINE"
        case .visualBlock: return "V-BLOCK"
        case .replace: return "REPLACE"
        case .commandLine: return "COMMAND"
        case .jump: return "JUMP"
        }
    }

    public var isVisual: Bool { self == .visual || self == .visualLine || self == .visualBlock }
    public var isInsertLike: Bool { self == .insert || self == .replace }
}

/// A place in the buffer: 0-based line and 0-based column counted in characters (grapheme clusters).
public struct VimPosition: Equatable, Hashable, Comparable, Sendable {
    public var line: Int
    public var column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    init(_ line: Int, _ column: Int) {
        self.line = line
        self.column = column
    }

    public static func < (lhs: VimPosition, rhs: VimPosition) -> Bool {
        lhs.line != rhs.line ? lhs.line < rhs.line : lhs.column < rhs.column
    }
}

/// One change of the buffer: the text between `start` and `end` (exclusive; positions of the text before the
/// change) was replaced. A position `(line + 1, 0)` is the end of the line's newline. The host replays the edits
/// in order onto its text view.
public struct VimEdit: Equatable, Sendable {
    public var start: VimPosition
    public var end: VimPosition
    public var removed: String
    public var inserted: String

    public init(start: VimPosition, end: VimPosition, removed: String, inserted: String) {
        self.start = start
        self.end = end
        self.removed = removed
        self.inserted = inserted
    }
}

/// The content of a register.
public struct VimRegisterValue: Equatable, Sendable {
    public enum Kind: String, Sendable { case charwise, linewise, blockwise }

    /// The text; lines are separated by "\n" without a trailing newline (also for linewise values).
    public var text: String
    public var kind: Kind

    public init(text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }
}

/// How the host should scroll after `zz`, `zt`, `zb` or Ctrl-E / Ctrl-Y.
public enum VimScroll: Equatable, Sendable {
    case cursorToCenter, cursorToTop, cursorToBottom
    case lines(Int)
}

/// Something the engine asks the host to do besides editing text.
public enum VimEffect: Equatable, Sendable {
    case save
    case close(force: Bool)
    case saveAndClose
    case message(String)
    case error(String)
    case scroll(VimScroll)
    /// A `:set` of an option only the host knows (number, relativenumber, wrap, list ...).
    case option(name: String, value: String)
    /// The registers `+` and `*` changed (the text was also sent to `clipboardWrite`).
    case clipboard(String)
}

/// What one key did.
public struct VimOutput: Equatable, Sendable {
    public var edits: [VimEdit] = []
    public var effects: [VimEffect] = []
    /// False when the engine did not use the key (the host should handle it itself).
    public var handled = true

    public init() {}
}

/// Options of `:set` the engine understands (the others are handed to the host as `VimEffect.option`).
public struct VimOptions: Equatable, Sendable {
    public var ignoreCase = false
    public var smartCase = false
    public var hlsearch = false
    public var incsearch = true
    public var wrapScan = true
    public var tabStop = 4
    public var shiftWidth = 4
    public var softTabStop = 0
    public var expandTab = true
    public var autoIndent = true
    public var scrollOff = 0
    /// "unnamed" or "unnamedplus": the unnamed register is the system clipboard; "" otherwise.
    public var clipboard = ""
    public var timeoutLen = 1000
    /// Options only the host knows, by name.
    public var host: [String: String] = [:]

    public init() {}
}

/// A label of an easymotion-style jump.
public struct VimJumpLabel: Equatable, Sendable {
    public var label: Character
    public var position: VimPosition

    public init(label: Character, position: VimPosition) {
        self.label = label
        self.position = position
    }
}

/// Key tokens. A key is a string: one character ("a", " ", "$") or a name in angle brackets ("<Esc>", "<CR>",
/// "<BS>", "<Tab>", "<C-r>", "<Left>", "<F5>" ...), like Vim's key notation.
public enum VimKeys {
    public static let escape = "<Esc>"
    public static let enter = "<CR>"
    public static let backspace = "<BS>"
    public static let tab = "<Tab>"

    /// Splits Vim notation ("ciw<Esc>x") into key tokens.
    public static func parse(_ notation: String) -> [String] {
        var tokens: [String] = []
        let chars = Array(notation)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "<", let close = closingBracket(chars, from: i),
               let token = canonical(String(chars[(i + 1)..<close])) {
                tokens.append(token)
                i = close + 1
                continue
            }
            tokens.append(String(c))
            i += 1
        }
        return tokens
    }

    /// The notation of key tokens (the inverse of `parse`).
    public static func notation(_ tokens: [String]) -> String {
        tokens.map { $0 == "<" ? "<lt>" : $0 }.joined()
    }

    private static func closingBracket(_ chars: [Character], from start: Int) -> Int? {
        var j = start + 1
        while j < chars.count && j - start <= 12 {
            if chars[j] == ">" { return j > start + 1 ? j : nil }
            if chars[j] == " " || chars[j] == "<" { return nil }
            j += 1
        }
        return nil
    }

    private static func canonical(_ name: String) -> String? {
        let lower = name.lowercased()
        switch lower {
        case "esc", "escape": return "<Esc>"
        case "cr", "enter", "return", "nl": return "<CR>"
        case "bs", "backspace": return "<BS>"
        case "tab": return "<Tab>"
        case "s-tab": return "<S-Tab>"
        case "space": return " "
        case "lt": return "<"
        case "bar": return "|"
        case "bslash": return "\\"
        case "del", "delete": return "<Del>"
        case "left": return "<Left>"
        case "right": return "<Right>"
        case "up": return "<Up>"
        case "down": return "<Down>"
        case "home": return "<Home>"
        case "end": return "<End>"
        case "pageup": return "<PageUp>"
        case "pagedown": return "<PageDown>"
        case "leader": return "<leader>"
        case "nop": return "<Nop>"
        default: break
        }
        let letters = Array(lower)
        if letters.count == 3, letters[1] == "-" {
            let letter = letters[2]
            if letters[0] == "c" {
                switch letter {
                case "[": return "<Esc>"
                case "m": return "<CR>"
                case "h": return "<BS>"
                case "i": return "<Tab>"
                default: break
                }
                return "<C-\(letter)>"
            }
            if letters[0] == "a" || letters[0] == "m" { return "<A-\(letter)>" }
        }
        if letters.count >= 2, letters[0] == "f", let number = Int(String(letters.dropFirst())), (1...12).contains(number) {
            return "<F\(number)>"
        }
        return nil
    }
}
