import Foundation

/// A small calculator for the editor's calculation features (inline `expr =` results, `calc` blocks, table formulas).
///
/// Grammar (recursive descent, usual precedence):
/// ```
/// expression := term (("+" | "-") term)*          a + 10% means a * 1.10, a - 10% means a * 0.90
/// term       := unary (("*" | "×" | "/" | "÷" | "mod") unary)*
/// unary      := ("-" | "+") unary | power         so -2^2 = -4
/// power      := postfix ("^" | "**") unary)?      right associative
/// postfix    := primary ("%" | "!")*
/// primary    := number | name | name "(" arguments ")" | "(" expression ")"
/// ```
/// Numbers accept `1234.5`, `1,234.5` (grouping commas), `.5`, `1e3` and `1_000`.
struct CalcEngine {
    enum CalcError: Error, Equatable, LocalizedError {
        case syntax(String)
        case unknownName(String)
        case unknownFunction(String)
        case wrongArgumentCount(String)
        case notANumber

        var errorDescription: String? {
            switch self {
            case .syntax(let message): return message
            case .unknownName(let name): return "Unknown name “\(name)”"
            case .unknownFunction(let name): return "Unknown function “\(name)”"
            case .wrongArgumentCount(let name): return "Wrong number of arguments for \(name)"
            case .notANumber: return "Not a number"
            }
        }
    }

    /// Variables available to expressions (case-sensitive), e.g. `price`.
    var variables: [String: Double] = [:]
    /// The previous result, available as `ans`.
    var ans: Double?

    static let constants: [String: Double] = ["pi": .pi, "π": .pi, "e": M_E, "tau": 2 * .pi, "τ": 2 * .pi]

    static let functionNames: Set<String> = [
        "sqrt", "cbrt", "abs", "round", "floor", "ceil", "trunc", "sign",
        "sin", "cos", "tan", "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh",
        "log", "log10", "log2", "ln", "exp", "pow", "mod", "hypot",
        "min", "max", "sum", "avg", "average", "mean", "median", "count",
        "deg", "rad", "fact"
    ]

    /// Evaluates `expression`; on success the result also becomes `ans`.
    mutating func evaluate(_ expression: String) throws -> Double {
        var parser = Parser(tokens: try Self.tokenize(expression), engine: self)
        let value = try parser.parseExpression()
        guard parser.isAtEnd else {
            throw CalcError.syntax("Unexpected “\(parser.currentDescription)”")
        }
        guard value.isFinite else { throw CalcError.notANumber }
        ans = value
        return value
    }

    /// Evaluates without changing `ans` (used to test whether text is a calculation).
    func value(of expression: String) throws -> Double {
        var copy = self
        return try copy.evaluate(expression)
    }

    /// True if `expression` contains an operator, a function call or a variable, i.e. it is more than a bare
    /// number. Inline results are only offered for real calculations.
    static func isCalculation(_ expression: String) -> Bool {
        guard let tokens = try? tokenize(expression) else { return false }
        return tokens.contains { token in
            switch token {
            case .op, .name: return true
            default: return false
            }
        }
    }

    /// Formats a result: up to `fractionDigits` decimals, no trailing zeros, no "-0"; very large or very small
    /// magnitudes use scientific notation.
    static func format(_ value: Double, fractionDigits: Int = 6) -> String {
        guard value.isFinite else { return value.isNaN ? "NaN" : (value > 0 ? "∞" : "-∞") }
        let magnitude = abs(value)
        if magnitude != 0 && (magnitude >= 1e15 || (fractionDigits > 0 && magnitude < pow(10, -Double(fractionDigits)))) {
            var text = String(format: "%.\(max(1, min(fractionDigits, 10)))e", value)
            // 1.500000e+20 -> 1.5e+20
            if let eIndex = text.firstIndex(of: "e") {
                var mantissa = String(text[..<eIndex])
                let exponent = String(text[eIndex...])
                if mantissa.contains(".") {
                    while mantissa.hasSuffix("0") { mantissa.removeLast() }
                    if mantissa.hasSuffix(".") { mantissa.removeLast() }
                }
                text = mantissa + exponent
            }
            return text
        }
        let digits = max(0, min(fractionDigits, 12))
        // Halves round up (2.5 → 3, 0.125 → 0.13); printf would round them to even.
        let scale = pow(10, Double(digits))
        let rounded = (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        var text = String(format: "%.\(digits)f", rounded.isFinite ? rounded : value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        if text == "-0" { text = "0" }
        return text
    }

    // MARK: - Tokens

    enum Token: Equatable {
        case number(Double)
        case name(String)
        case op(String)
        case leftParen
        case rightParen
        case comma
    }

    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        /// Open parentheses, true for function calls: inside a call "1,234" are two arguments; elsewhere it is one
        /// number with a thousands separator.
        var parens: [Bool] = []
        var callDepth = 0
        let chars = Array(text)
        var i = 0
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }

            if isDigit(c) || (c == "." && i + 1 < chars.count && isDigit(chars[i + 1])) {
                var literal = ""
                var seenDot = false
                while i < chars.count {
                    let d = chars[i]
                    if isDigit(d) {
                        literal.append(d)
                    } else if d == "." && !seenDot && i + 1 < chars.count && isDigit(chars[i + 1]) {
                        seenDot = true
                        literal.append(d)
                    } else if d == "_" && i + 1 < chars.count && isDigit(chars[i + 1]) {
                        // 1_000
                    } else if d == "," && callDepth == 0 && !seenDot && i + 3 < chars.count
                                && isDigit(chars[i + 1]) && isDigit(chars[i + 2]) && isDigit(chars[i + 3])
                                && (i + 4 >= chars.count || !isDigit(chars[i + 4])) {
                        // Grouping comma: exactly three digits follow ("1,234"); "max(1,2)" is not grouping.
                    } else {
                        break
                    }
                    i += 1
                }
                // Exponent: 1e3, 2.5E-4
                if i < chars.count, chars[i] == "e" || chars[i] == "E" {
                    var j = i + 1
                    var exponent = "e"
                    if j < chars.count, chars[j] == "+" || chars[j] == "-" {
                        exponent.append(chars[j]); j += 1
                    }
                    if j < chars.count, isDigit(chars[j]) {
                        while j < chars.count, isDigit(chars[j]) { exponent.append(chars[j]); j += 1 }
                        literal += exponent
                        i = j
                    }
                }
                guard let value = Double(literal) else { throw CalcError.syntax("Bad number “\(literal)”") }
                tokens.append(.number(value))
                continue
            }

            if c.isLetter || c == "_" || c == "π" || c == "τ" {
                var name = ""
                while i < chars.count, chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "π" || chars[i] == "τ" {
                    name.append(chars[i]); i += 1
                }
                // "7 mod 3" is the operator, "mod(7, 3)" the function.
                var next = i
                while next < chars.count, chars[next] == " " { next += 1 }
                if name.lowercased() == "mod", !(next < chars.count && chars[next] == "(") {
                    tokens.append(.op("mod"))
                } else {
                    tokens.append(.name(name))
                }
                continue
            }

            switch c {
            case "(":
                var isCall = false
                if let last = tokens.last, case .name = last { isCall = true }
                parens.append(isCall)
                if isCall { callDepth += 1 }
                tokens.append(.leftParen)
            case ")":
                if let wasCall = parens.popLast(), wasCall { callDepth -= 1 }
                tokens.append(.rightParen)
            case ",", ";": tokens.append(.comma)
            case "+", "-", "−", "/", "÷", "^", "%", "!", "×", "·":
                let normalized: String
                switch c {
                case "−": normalized = "-"
                case "÷": normalized = "/"
                case "×", "·": normalized = "*"
                default: normalized = String(c)
                }
                tokens.append(.op(normalized))
            case "*":
                if i + 1 < chars.count, chars[i + 1] == "*" {
                    tokens.append(.op("^")); i += 1
                } else {
                    tokens.append(.op("*"))
                }
            case "$", "€", "£", "¥":
                break // currency symbols are ignored: "$12 * 3"
            default:
                throw CalcError.syntax("Unexpected “\(c)”")
            }
            i += 1
        }
        return tokens
    }

    // MARK: - Parser

    private struct Parser {
        let tokens: [Token]
        let engine: CalcEngine
        var index = 0

        init(tokens: [Token], engine: CalcEngine) {
            self.tokens = tokens
            self.engine = engine
        }

        var isAtEnd: Bool { index >= tokens.count }
        var current: Token? { index < tokens.count ? tokens[index] : nil }

        var currentDescription: String {
            switch current {
            case .number(let v): return CalcEngine.format(v)
            case .name(let n): return n
            case .op(let o): return o
            case .leftParen: return "("
            case .rightParen: return ")"
            case .comma: return ","
            case nil: return "end"
            }
        }

        mutating func expectOp(_ op: String) -> Bool {
            if case .op(let o) = current, o == op { index += 1; return true }
            return false
        }

        /// A value plus whether it was written as a percentage (for `a + 10%`).
        struct Value {
            var number: Double
            var isPercent = false
        }

        mutating func parseExpression() throws -> Double {
            try parseAdditive().number
        }

        mutating func parseAdditive() throws -> Value {
            var left = try parseTerm()
            while case .op(let o) = current, o == "+" || o == "-" {
                index += 1
                let right = try parseTerm()
                if right.isPercent && !left.isPercent {
                    // 200 + 10% = 220 (percentage of the left side)
                    left = Value(number: left.number * (o == "+" ? 1 + right.number : 1 - right.number))
                } else {
                    left = Value(number: o == "+" ? left.number + right.number : left.number - right.number)
                }
            }
            return left
        }

        mutating func parseTerm() throws -> Value {
            var left = try parseUnary()
            while case .op(let o) = current, o == "*" || o == "/" || o == "mod" {
                index += 1
                let right = try parseUnary()
                switch o {
                case "*": left = Value(number: left.number * right.number)
                case "/": left = Value(number: left.number / right.number)
                default:
                    let r = right.number
                    left = Value(number: left.number - r * (left.number / r).rounded(.down))
                }
            }
            return left
        }

        mutating func parseUnary() throws -> Value {
            if expectOp("-") {
                var value = try parseUnary()
                value.number = -value.number
                return value
            }
            if expectOp("+") { return try parseUnary() }
            return try parsePower()
        }

        mutating func parsePower() throws -> Value {
            let base = try parsePostfix()
            if expectOp("^") {
                let exponent = try parseUnary()
                return Value(number: pow(base.number, exponent.number))
            }
            return base
        }

        mutating func parsePostfix() throws -> Value {
            var value = try parsePrimary()
            while case .op(let o) = current, o == "%" || o == "!" {
                index += 1
                if o == "%" {
                    value = Value(number: value.number / 100, isPercent: true)
                } else {
                    value = Value(number: try CalcEngine.factorial(value.number))
                }
            }
            return value
        }

        mutating func parsePrimary() throws -> Value {
            guard let token = current else { throw CalcError.syntax("Expression is incomplete") }
            switch token {
            case .number(let v):
                index += 1
                return Value(number: v)
            case .leftParen:
                index += 1
                let inner = try parseExpression()
                guard current == .rightParen else { throw CalcError.syntax("Missing “)”") }
                index += 1
                return Value(number: inner)
            case .name(let name):
                index += 1
                if current == .leftParen {
                    index += 1
                    var arguments: [Double] = []
                    if current != .rightParen {
                        arguments.append(try parseExpression())
                        while current == .comma {
                            index += 1
                            arguments.append(try parseExpression())
                        }
                    }
                    guard current == .rightParen else { throw CalcError.syntax("Missing “)”") }
                    index += 1
                    return Value(number: try CalcEngine.call(name, arguments))
                }
                if let v = engine.variables[name] { return Value(number: v) }
                if name.lowercased() == "ans", let ans = engine.ans { return Value(number: ans) }
                if let v = CalcEngine.constants[name] ?? CalcEngine.constants[name.lowercased()] { return Value(number: v) }
                throw CalcError.unknownName(name)
            default:
                throw CalcError.syntax("Unexpected “\(currentDescription)”")
            }
        }
    }

    // MARK: - Functions

    static func factorial(_ n: Double) throws -> Double {
        guard n >= 0, n == n.rounded(), n <= 170 else { throw CalcError.notANumber }
        return n < 2 ? 1 : (2...Int(n)).reduce(1.0) { $0 * Double($1) }
    }

    static func call(_ rawName: String, _ args: [Double]) throws -> Double {
        let name = rawName.lowercased()
        func one(_ f: (Double) -> Double) throws -> Double {
            guard args.count == 1 else { throw CalcError.wrongArgumentCount(rawName) }
            return f(args[0])
        }
        func two(_ f: (Double, Double) -> Double) throws -> Double {
            guard args.count == 2 else { throw CalcError.wrongArgumentCount(rawName) }
            return f(args[0], args[1])
        }
        func many(_ f: ([Double]) -> Double) throws -> Double {
            guard !args.isEmpty else { throw CalcError.wrongArgumentCount(rawName) }
            return f(args)
        }
        switch name {
        case "sqrt": return try one(sqrt)
        case "cbrt": return try one(cbrt)
        case "abs": return try one(abs)
        case "floor": return try one { $0.rounded(.down) }
        case "ceil": return try one { $0.rounded(.up) }
        case "trunc": return try one { $0.rounded(.towardZero) }
        case "sign": return try one { $0 > 0 ? 1 : ($0 < 0 ? -1 : 0) }
        case "round":
            if args.count == 2 {
                let factor = pow(10, args[1].rounded())
                return (args[0] * factor).rounded() / factor
            }
            return try one { $0.rounded() }
        case "sin": return try one(sin)
        case "cos": return try one(cos)
        case "tan": return try one(tan)
        case "asin": return try one(asin)
        case "acos": return try one(acos)
        case "atan": return try one(atan)
        case "atan2": return try two(atan2)
        case "sinh": return try one(sinh)
        case "cosh": return try one(cosh)
        case "tanh": return try one(tanh)
        case "ln": return try one(log)
        case "log":
            if args.count == 2 { return log(args[0]) / log(args[1]) }
            return try one(log10)
        case "log10": return try one(log10)
        case "log2": return try one(log2)
        case "exp": return try one(exp)
        case "pow": return try two(pow)
        case "mod": return try two { a, b in a - b * (a / b).rounded(.down) }
        case "hypot": return try two { sqrt($0 * $0 + $1 * $1) }
        case "deg": return try one { $0 * 180 / .pi }
        case "rad": return try one { $0 * .pi / 180 }
        case "fact": guard args.count == 1 else { throw CalcError.wrongArgumentCount(rawName) }; return try factorial(args[0])
        case "min": return try many { $0.min() ?? 0 }
        case "max": return try many { $0.max() ?? 0 }
        case "sum": return args.reduce(0, +)
        case "count": return Double(args.count)
        case "avg", "average", "mean": return try many { $0.reduce(0, +) / Double($0.count) }
        case "median":
            return try many { values in
                let sorted = values.sorted()
                let mid = sorted.count / 2
                return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
            }
        default:
            throw CalcError.unknownFunction(rawName)
        }
    }
}
