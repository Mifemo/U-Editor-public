import Foundation

/// A variable value to show at the end of a source line while the program is paused (`count = 3, name = "a"`).
struct InlineValue: Equatable, Sendable {
    /// 0-based source line.
    let line: Int
    let text: String
}

/// Model of "inline values": which variables of the paused frame appear on which lines. The editor does not draw
/// them yet; it asks `DebuggerController.inlineValues(frameId:sourceLines:lines:)` or calls `compute` itself.
enum InlineValues {
    /// One `InlineValue` for every line of `range` (0-based, within `lines`) that mentions a variable, listing each
    /// variable once in the order it appears. Values longer than `maxValueLength` are cut with "…". Only whole
    /// identifiers match (`count` does not match `counter` or `0xcount`); comments and strings are not skipped.
    static func compute(
        lines: [String],
        range: Range<Int>,
        variables: [(name: String, value: String)],
        maxValueLength: Int = 60
    ) -> [InlineValue] {
        var values: [String: String] = [:]
        for variable in variables where values[variable.name] == nil {
            values[variable.name] = variable.value
        }
        guard !values.isEmpty else { return [] }

        var result: [InlineValue] = []
        for index in range where lines.indices.contains(index) {
            var seen = Set<String>()
            var parts: [String] = []
            for name in identifiers(in: lines[index]) {
                guard seen.insert(name).inserted, let value = values[name] else { continue }
                parts.append(name + " = " + shortened(value, to: maxValueLength))
            }
            if !parts.isEmpty {
                result.append(InlineValue(line: index, text: parts.joined(separator: ", ")))
            }
        }
        return result
    }

    /// The identifiers of `line` in order: letters, digits and underscores, not starting with a digit (so the
    /// pieces of numbers like `0x1f` or `1e5` are not identifiers).
    static func identifiers(in line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var startsWithDigit = false
        for character in line {
            if character == "_" || character.isLetter || character.isNumber {
                if current.isEmpty { startsWithDigit = character.isNumber }
                current.append(character)
            } else {
                if !current.isEmpty && !startsWithDigit { result.append(current) }
                current = ""
            }
        }
        if !current.isEmpty && !startsWithDigit { result.append(current) }
        return result
    }

    private static func shortened(_ value: String, to limit: Int) -> String {
        let single = value.replacingOccurrences(of: "\n", with: " ")
        guard limit > 0, single.count > limit else { return single }
        return String(single.prefix(limit)) + "…"
    }
}
