import Foundation

/// A motion as typed: `name` is the key ("w", "gg", "f", "'" ...); `char` the argument of f/t/F/T and marks.
struct VimMotion: Equatable {
    var name: String
    var char: Character?
    /// The pattern of `/` and `?` once it has been typed.
    var text: String?

    init(_ name: String, char: Character? = nil, text: String? = nil) {
        self.name = name
        self.char = char
        self.text = text
    }
}

enum VimOperator: String {
    case delete = "d", change = "c", yank = "y"
    case indentRight = ">", indentLeft = "<", reindent = "="
    case toggleCase = "g~", lowercase = "gu", uppercase = "gU"
    case surround = "ys"
}

enum VimTarget: Equatable {
    case motion(VimMotion)
    case object(kind: Character, target: Character)
    /// The operator doubled (dd, >>, gUU ...).
    case line
}

/// A complete normal-mode or visual-mode command.
struct VimCommand {
    enum Kind {
        case motion(VimMotion)
        /// `surround` is the delimiter of `ys`.
        case op(VimOperator, VimTarget, count2: Int?, surround: String?)
        /// A command without a motion; `arg` is the character typed after r, m, q, @ ... (or the spec of S, ds, cs).
        case simple(String, arg: String?)
        /// A text object in visual mode.
        case object(kind: Character, target: Character)
    }

    var register: Character?
    var count: Int?
    /// The tokens without the register and count prefix (what `.` replays).
    var keys: [String]
    var kind: Kind
}

enum VimParse {
    case need
    case invalid
    case done(VimCommand)
}

/// A text region an operator works on.
struct VimRegion {
    enum Kind { case charwise, linewise, blockwise }

    var kind: Kind
    /// Charwise: start (inclusive) and end (exclusive). Linewise and blockwise: `start.line ... end.line`.
    var start: VimPosition
    var end: VimPosition
    /// Blockwise: the columns `left ..< right`; `toEnd` extends every line to its end.
    var left = 0
    var right = 0
    var toEnd = false
}

struct VimFind {
    var char: Character
    var forward: Bool
    var till: Bool
}

struct VimVisualExtent {
    var mode: VimMode
    var lines: Int
    var columns: Int
}

/// What `.` repeats.
struct VimChange {
    var register: Character?
    var count: Int?
    var keys: [String]
    var visual: VimVisualExtent?
}

struct VimBlockInsert {
    var firstLine: Int
    var lastLine: Int
    var column: Int
    var returnColumn: Int
    var append: Bool
    var toEnd: Bool
}

struct VimInsertState {
    enum Kind { case plain, openBelow, openAbove }

    var count = 1
    var kind: Kind = .plain
    var startPosition: VimPosition
    /// The text typed (what a repeat inserts again and what the `.` register holds).
    var typed = ""
    /// Replace mode: the characters that were overwritten (nil where text was appended).
    var replaced: [Character?] = []
    var awaitingRegister = false
    var block: VimBlockInsert?
}

struct VimUndoStep {
    var edits: [VimEdit] = []
    var cursorBefore: VimPosition
}

struct VimMapping {
    var lhs: [String]
    var rhs: [String]
    var recursive: Bool
    /// "n", "v" or "i".
    var mode: Character
}

/// A selection the host can draw.
public struct VimSelection: Equatable, Sendable {
    public enum Kind: Sendable { case characters, lines, block }

    public var kind: Kind
    /// Characters and lines: the first and the last position (both inclusive). Block: the first and last line.
    public var start: VimPosition
    public var end: VimPosition
    /// Block: the columns `left ..< right`, or to the end of every line.
    public var left: Int
    public var right: Int
    public var toEnd: Bool

    public init(kind: Kind, start: VimPosition, end: VimPosition, left: Int = 0, right: Int = 0, toEnd: Bool = false) {
        self.kind = kind
        self.start = start
        self.end = end
        self.left = left
        self.right = right
        self.toEnd = toEnd
    }
}
