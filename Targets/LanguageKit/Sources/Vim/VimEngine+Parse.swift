import Foundation

private enum VimTargetParse {
    case need
    case invalid
    case target(VimTarget, next: Int)
}

private enum VimSpecParse {
    case need
    case invalid
    case spec(String, next: Int)
}

/// Splits key tokens into commands. The parser is run again over all pending tokens with every key, so it is a
/// pure function of the tokens (and the mode).
extension VimEngine {
    private static let plainMotions: Set<String> = [
        "h", "j", "k", "l", "<Left>", "<Right>", "<Up>", "<Down>", "<BS>", " ", "0", "^", "$", "<Home>", "<End>",
        "w", "b", "e", "W", "B", "E", "G", "H", "M", "L", "%", "{", "}", "(", ")", "+", "-", "<CR>", "_", "|",
        "n", "N", "*", "#", ";", ",", "/", "?",
    ]
    private static let gMotions: Set<String> = ["g", "e", "E", "j", "k", "_", "0", "^", "$", "m"]
    private static let normalSimple: Set<String> = [
        "x", "X", "D", "C", "s", "S", "Y", "p", "P", "J", "u", "<C-r>", ".", "i", "a", "I", "A", "o", "O", "R",
        "v", "V", "<C-v>", "~", "&", "<C-a>", "<C-x>", ":", "<C-d>", "<C-u>", "<C-f>", "<C-b>", "<C-e>", "<C-y>",
        "<C-o>", "<Tab>", "<Del>", "<PageUp>", "<PageDown>",
    ]
    private static let visualSimple: Set<String> = [
        "d", "x", "<Del>", "X", "D", "y", "Y", "c", "s", "C", "R", ">", "<", "=", "~", "u", "U", "J", "p", "P",
        "o", "O", ":", "v", "V", "<C-v>", "I", "A", "<C-d>", "<C-u>", "<C-f>", "<C-b>", "<C-e>", "<C-y>",
    ]

    static func digitValue(_ token: String) -> Int? {
        guard token.count == 1, let c = token.first, c.isASCII, let v = c.wholeNumberValue else { return nil }
        return v
    }

    func parse(_ tokens: [String]) -> VimParse {
        var i = 0
        var register: Character?
        var count: Int?
        while i < tokens.count {
            let k = tokens[i]
            if k == "\"" {
                guard i + 1 < tokens.count else { return .need }
                guard tokens[i + 1].count == 1, let r = tokens[i + 1].first else { return .invalid }
                register = r
                i += 2
                continue
            }
            if let d = VimEngine.digitValue(k), d != 0 || count != nil {
                count = min((count ?? 0) * 10 + d, 99999)
                i += 1
                continue
            }
            break
        }
        guard i < tokens.count else { return .need }
        return parseBody(Array(tokens[i...]), register: register, count: count)
    }

    private func parseBody(_ b: [String], register: Character?, count: Int?) -> VimParse {
        let k = b[0]
        func done(_ kind: VimCommand.Kind) -> VimParse {
            .done(VimCommand(register: register, count: count, keys: b, kind: kind))
        }

        if mode.isVisual {
            if k == "r" {
                guard b.count > 1 else { return .need }
                return done(.simple("r", arg: b[1]))
            }
            if k == "S" && surroundEnabled {
                switch parseSpec(b, from: 1) {
                case .need: return .need
                case .invalid: return .invalid
                case .spec(let spec, _): return done(.simple("S", arg: spec))
                }
            }
            if VimEngine.visualSimple.contains(k) { return done(.simple(k, arg: nil)) }
            if k == "i" || k == "a" {
                guard b.count > 1 else { return .need }
                guard b[1].count == 1, let target = b[1].first else { return .invalid }
                return done(.object(kind: Character(k), target: target))
            }
            if k == "g", b.count > 1, ["J", "v", "~", "u", "U"].contains(b[1]) {
                return done(.simple("g" + b[1], arg: nil))
            }
        }

        switch k {
        case "g":
            guard b.count > 1 else { return .need }
            let g = b[1]
            if g == "~" || g == "u" || g == "U" {
                if mode.isVisual {
                    return done(.simple("g" + g, arg: nil))
                } else {
                    return parseOperator(VimEngine.operatorFor("g" + g), opLength: 2, b: b, register: register, count: count)
                }
            }
            if VimEngine.gMotions.contains(g) { return done(.motion(VimMotion("g" + g))) }
            if ["J", "p", "P", "v", "i", "I", "&"].contains(g) { return done(.simple("g" + g, arg: nil)) }
            if g == "s" {
                guard b.count > 2 else { return .need }
                if b[2] == "f" || b[2] == "F" {
                    guard b.count > 3 else { return .need }
                    return done(.simple("gs", arg: b[2] + b[3]))
                }
                if ["w", "b", "e", "j", "k"].contains(b[2]) { return done(.simple("gs", arg: b[2])) }
                return .invalid
            }
            return .invalid
        case "z":
            guard b.count > 1 else { return .need }
            if ["z", "t", "b", "<CR>", ".", "-"].contains(b[1]) { return done(.simple("z" + b[1], arg: nil)) }
            return .invalid
        case "Z":
            guard b.count > 1 else { return .need }
            if b[1] == "Z" || b[1] == "Q" { return done(.simple("Z" + b[1], arg: nil)) }
            return .invalid
        case "m", "@":
            guard b.count > 1 else { return .need }
            return done(.simple(k, arg: b[1]))
        case "q":
            if recordingRegister != nil { return done(.simple("q", arg: nil)) }
            guard b.count > 1 else { return .need }
            guard b[1].count == 1, let r = b[1].first, r.isLetter || r.isNumber else { return .invalid }
            return done(.simple("q", arg: b[1]))
        case "r":
            guard b.count > 1 else { return .need }
            return done(.simple("r", arg: b[1]))
        case "'", "`", "f", "t", "F", "T":
            guard b.count > 1 else { return .need }
            guard b[1].count == 1, let c = b[1].first else { return .invalid }
            return done(.motion(VimMotion(k, char: c)))
        case "Y" where mode.isVisual:
            return done(.simple("Y", arg: nil))
        default:
            break
        }

        if k == "d" || k == "c", surroundEnabled, b.count > 1, b[1] == "s", !mode.isVisual {
            guard b.count > 2 else { return .need }
            guard b[2].count == 1, let old = b[2].first else { return .invalid }
            if k == "d" { return done(.simple("ds", arg: String(old))) }
            switch parseSpec(b, from: 3) {
            case .need: return .need
            case .invalid: return .invalid
            case .spec(let spec, _): return done(.simple("cs", arg: String(old) + spec))
            }
        }
        if k == "y", surroundEnabled, b.count > 1, b[1] == "s", !mode.isVisual {
            return parseOperator(.surround, opLength: 2, b: b, register: register, count: count)
        }
        if !mode.isVisual, let op = VimEngine.simpleOperator(k) {
            return parseOperator(op, opLength: 1, b: b, register: register, count: count)
        }
        if VimEngine.plainMotions.contains(k) { return done(.motion(VimMotion(k))) }
        if !mode.isVisual, VimEngine.normalSimple.contains(k) { return done(.simple(k, arg: nil)) }
        if !mode.isVisual, k == "i" || k == "a" { return done(.simple(k, arg: nil)) }
        return .invalid
    }

    private static func simpleOperator(_ key: String) -> VimOperator? {
        switch key {
        case "d": return .delete
        case "c": return .change
        case "y": return .yank
        case ">": return .indentRight
        case "<": return .indentLeft
        case "=": return .reindent
        default: return nil
        }
    }

    private static func operatorFor(_ key: String) -> VimOperator {
        switch key {
        case "g~": return .toggleCase
        case "gu": return .lowercase
        default: return .uppercase
        }
    }

    private func parseOperator(_ op: VimOperator, opLength: Int, b: [String], register: Character?, count: Int?) -> VimParse {
        func done(_ target: VimTarget, count2: Int?, surround: String?) -> VimParse {
            .done(VimCommand(register: register, count: count, keys: b,
                             kind: .op(op, target, count2: count2, surround: surround)))
        }
        var j = opLength
        var count2: Int?
        while j < b.count, let d = VimEngine.digitValue(b[j]), d != 0 || count2 != nil {
            count2 = min((count2 ?? 0) * 10 + d, 99999)
            j += 1
        }
        guard j < b.count else { return .need }
        let doubled: String
        switch op {
        case .delete: doubled = "d"
        case .change: doubled = "c"
        case .yank: doubled = "y"
        case .indentRight: doubled = ">"
        case .indentLeft: doubled = "<"
        case .reindent: doubled = "="
        case .toggleCase: doubled = "~"
        case .lowercase: doubled = "u"
        case .uppercase: doubled = "U"
        case .surround: doubled = "s"
        }
        func finish(_ target: VimTarget, next: Int) -> VimParse {
            if op != .surround { return done(target, count2: count2, surround: nil) }
            switch parseSpec(b, from: next) {
            case .need: return .need
            case .invalid: return .invalid
            case .spec(let spec, _): return done(target, count2: count2, surround: spec)
            }
        }
        if b[j] == doubled { return finish(.line, next: j + 1) }
        if b[j] == "g", op == .toggleCase || op == .lowercase || op == .uppercase {
            guard j + 1 < b.count else { return .need }
            if b[j + 1] == doubled { return finish(.line, next: j + 2) }
        }
        switch parseTarget(b, from: j) {
        case .need: return .need
        case .invalid: return .invalid
        case .target(let target, let next): return finish(target, next: next)
        }
    }

    private func parseTarget(_ b: [String], from j: Int) -> VimTargetParse {
        let k = b[j]
        if k == "i" || k == "a" {
            guard j + 1 < b.count else { return .need }
            guard b[j + 1].count == 1, let target = b[j + 1].first else { return .invalid }
            return .target(.object(kind: Character(k), target: target), next: j + 2)
        }
        if k == "g" {
            guard j + 1 < b.count else { return .need }
            guard VimEngine.gMotions.contains(b[j + 1]) else { return .invalid }
            return .target(.motion(VimMotion("g" + b[j + 1])), next: j + 2)
        }
        if ["f", "t", "F", "T", "'", "`"].contains(k) {
            guard j + 1 < b.count else { return .need }
            guard b[j + 1].count == 1, let c = b[j + 1].first else { return .invalid }
            return .target(.motion(VimMotion(k, char: c)), next: j + 2)
        }
        if VimEngine.plainMotions.contains(k) { return .target(.motion(VimMotion(k)), next: j + 1) }
        return .invalid
    }

    /// The delimiter typed after `ys{motion}`, `cs{old}`, `S`: a punctuation character, one of `b B r a`, or a tag
    /// (`<` or `t`, the tag, `>`).
    private func parseSpec(_ b: [String], from j: Int) -> VimSpecParse {
        guard j < b.count else { return .need }
        let k = b[j]
        if k == "<" || k == "t" {
            var tag = ""
            var m = j + 1
            while m < b.count {
                if b[m] == ">" {
                    return tag.isEmpty ? .invalid : .spec("<" + tag + ">", next: m + 1)
                }
                if b[m] == "<Esc>" || b[m] == "<CR>" { return .invalid }
                tag += b[m]
                m += 1
            }
            return .need
        }
        guard k.count == 1, let ch = k.first else { return .invalid }
        if "bBra".contains(ch) || !(ch.isLetter || ch.isNumber) { return .spec(k, next: j + 1) }
        return .invalid
    }
}
