import Foundation

/// One regex match in a line; columns are character indexes.
struct VimMatch {
    var start: Int
    var end: Int
    /// Group 0 is the whole match; nil for groups that did not take part.
    var groups: [String?]
}

/// Vim patterns (the "magic" syntax) on top of NSRegularExpression.
enum VimRegex {
    /// Translates a Vim pattern into ICU syntax. `\(`, `\)`, `\|`, `\+`, `\?`, `\{` are the operators; the bare
    /// characters are literal. `\<` and `\>` are word boundaries.
    static func translate(_ pattern: String) -> String {
        var out = ""
        let chars = Array(pattern)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count {
                let n = chars[i + 1]
                switch n {
                case "(", ")", "|", "+", "?", "{", "}": out.append(n)
                case "=": out += "?"
                case "<": out += "\\b(?=\\w)"
                case ">": out += "\\b(?<=\\w)"
                case "/": out += "/"
                case "n": out += "\\n"
                case "a": out += "[A-Za-z]"
                case "l": out += "[a-z]"
                case "u": out += "[A-Z]"
                case "h": out += "[A-Za-z_]"
                case "c", "C", "v", "V", "m", "M": break
                default:
                    out.append("\\")
                    out.append(n)
                }
                i += 2
                continue
            }
            switch c {
            case "(", ")", "|", "+", "?", "{", "}":
                out.append("\\")
                out.append(c)
            default:
                out.append(c)
            }
            i += 1
        }
        return out
    }

    /// Compiles a pattern; `\c` / `\C` and the ignorecase / smartcase options decide the case handling.
    static func compile(_ pattern: String, ignoreCase: Bool, smartCase: Bool) -> NSRegularExpression? {
        var ignore = ignoreCase
        if ignore, smartCase, pattern.contains(where: { $0.isUppercase }) { ignore = false }
        if pattern.contains("\\c") { ignore = true }
        if pattern.contains("\\C") { ignore = false }
        let translated = translate(pattern)
        var flags: NSRegularExpression.Options = []
        if ignore { flags.insert(.caseInsensitive) }
        return try? NSRegularExpression(pattern: translated, options: flags)
    }

    /// All matches in a line (empty matches are kept; callers decide).
    static func matches(in chars: [Character], regex: NSRegularExpression) -> [VimMatch] {
        let text = String(chars)
        let ns = NSString(string: text)
        var offsets: [Int] = []
        offsets.reserveCapacity(chars.count + 1)
        var total = 0
        for ch in chars {
            offsets.append(total)
            total += String(ch).utf16.count
        }
        offsets.append(total)
        func column(_ offset: Int) -> Int {
            var lo = 0
            var hi = offsets.count - 1
            while lo < hi {
                let mid = (lo + hi) / 2
                if offsets[mid] >= offset { hi = mid } else { lo = mid + 1 }
            }
            return lo
        }
        var result: [VimMatch] = []
        let found = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        for m in found {
            var groups: [String?] = []
            for g in 0..<m.numberOfRanges {
                let r = m.range(at: g)
                groups.append(r.location == NSNotFound ? nil : ns.substring(with: r))
            }
            result.append(VimMatch(start: column(m.range.location), end: column(m.range.location + m.range.length), groups: groups))
        }
        return result
    }

    /// The replacement text of `:s`: `&`, `\0`-`\9`, `\n` / `\r` (new line), `\t`, `\\`, `\&`, `\u \l \U \L \e \E`.
    static func expand(_ template: String, match: VimMatch) -> String {
        var out = ""
        var oneShot: Character?
        var mode: Character?
        func emit(_ piece: String) {
            for ch in piece {
                var text = String(ch)
                if let o = oneShot {
                    text = o == "u" ? text.uppercased() : text.lowercased()
                    oneShot = nil
                } else if let m = mode {
                    text = m == "U" ? text.uppercased() : text.lowercased()
                }
                out += text
            }
        }
        func group(_ index: Int) -> String {
            index < match.groups.count ? (match.groups[index] ?? "") : ""
        }
        let chars = Array(template)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "&" {
                emit(group(0))
            } else if c == "\\", i + 1 < chars.count {
                i += 1
                let n = chars[i]
                if let digit = n.wholeNumberValue, n.isASCII {
                    emit(group(digit))
                } else {
                    switch n {
                    case "n", "r": out += "\n"
                    case "t": out += "\t"
                    case "u", "l": oneShot = n
                    case "U", "L": mode = n
                    case "e", "E":
                        mode = nil
                        oneShot = nil
                    default: emit(String(n))
                    }
                }
            } else {
                emit(String(c))
            }
            i += 1
        }
        return out
    }
}
