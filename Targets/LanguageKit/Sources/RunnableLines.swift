import Foundation

/// A line the run gutter offers a ▶ on: a program entry point or a single test.
public struct RunnableLine: Sendable, Equatable {
    public enum Kind: String, Sendable { case main, test }

    /// 0-based line number.
    public var line: Int
    public var kind: Kind
    /// The test function's name; "main" for an entry point.
    public var name: String

    public init(line: Int, kind: Kind, name: String) {
        self.line = line
        self.kind = kind
        self.name = name
    }
}

/// Finds entry points and tests in source text with plain line scanning (no parser), for the run gutter.
public enum RunnableLines {
    /// The runnable lines of `text` for the language pack `languageID`; empty for languages without support.
    public static func find(in text: String, languageID: String) -> [RunnableLine] {
        guard supports(languageID) else { return [] }
        var result: [RunnableLine] = []
        // Set by a line like `#[test]` or `@Test`: the next `fn`/`func` is a test.
        var testAttributePending = false
        let lines = text.components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("//") { continue }
            func add(_ kind: RunnableLine.Kind, _ name: String) {
                result.append(RunnableLine(line: index, kind: kind, name: name))
            }
            switch languageID {
            case "python":
                if line == "if __name__ == \"__main__\":" || line == "if __name__ == '__main__':" {
                    add(.main, "main")
                } else if let name = identifier(after: "def ", in: line) ?? identifier(after: "async def ", in: line),
                          name.hasPrefix("test") {
                    add(.test, name)
                }
            case "swift":
                if line == "@main" || line.hasPrefix("@main ") {
                    add(.main, "main")
                } else if line.hasPrefix("@Test") {
                    testAttributePending = true
                } else if let name = swiftFunction(in: line) {
                    let indented = raw.hasPrefix(" ") || raw.hasPrefix("\t")
                    if testAttributePending || (name.hasPrefix("test") && indented) {
                        add(.test, name)
                    }
                    testAttributePending = false
                }
            case "rust":
                if line.hasPrefix("#[test]") || line.hasPrefix("#[tokio::test") {
                    testAttributePending = true
                } else if let name = identifier(after: "fn ", in: line) ?? identifier(after: "pub fn ", in: line)
                            ?? identifier(after: "async fn ", in: line) {
                    if testAttributePending { add(.test, name) } else if name == "main" { add(.main, "main") }
                    testAttributePending = false
                }
            case "go":
                if let name = identifier(after: "func ", in: line) {
                    if name == "main" {
                        add(.main, "main")
                    } else if name.hasPrefix("Test"), name.dropFirst(4).first.map({ !$0.isLowercase }) ?? false,
                              line.hasPrefix("func \(name)(") {
                        add(.test, name)
                    }
                }
            case "c", "cpp":
                if line.hasPrefix("int main(") { add(.main, "main") }
            case "java":
                if line.contains("public static void main(") { add(.main, "main") }
            case "kotlin":
                if line.hasPrefix("fun main(") { add(.main, "main") }
            default:
                break
            }
        }
        return result
    }

    /// Whether `find` knows the language.
    public static func supports(_ languageID: String) -> Bool {
        ["python", "swift", "rust", "go", "c", "cpp", "java", "kotlin"].contains(languageID)
    }

    /// The shell command that runs the single test `name` of `languageID`, run in the project folder; nil when the
    /// language has no known test runner. `relativeFile` is the file's path relative to that folder.
    public static func testCommand(languageID: String, name: String, relativeFile: String) -> String? {
        guard !name.isEmpty, name.allSatisfy(isIdentifierCharacter) else { return nil }
        switch languageID {
        case "python": return "python3 -m pytest -rA \(shellQuote(relativeFile)) -k \(name)"
        case "swift": return "swift test --filter \(name)"
        case "rust": return "cargo test \(name) -- --nocapture"
        case "go": return "go test -v -run '^\(name)$' ./..."
        default: return nil
        }
    }

    // MARK: Scanning helpers

    private static func isIdentifierCharacter(_ c: Character) -> Bool {
        c == "_" || c.isLetter || c.isNumber
    }

    /// The identifier right after `prefix` when `line` starts with it.
    private static func identifier(after prefix: String, in line: String) -> String? {
        guard line.hasPrefix(prefix) else { return nil }
        let name = String(line.dropFirst(prefix.count).prefix(while: isIdentifierCharacter))
        return name.isEmpty ? nil : name
    }

    /// The name in a Swift `func name(` declaration, after modifiers such as `public` or `override`.
    private static func swiftFunction(in line: String) -> String? {
        guard let range = line.range(of: "func ") else { return nil }
        let before = line[line.startIndex..<range.lowerBound]
        if before.contains("(") || before.contains("=") { return nil }
        let name = String(line[range.upperBound...].prefix(while: isIdentifierCharacter))
        return name.isEmpty ? nil : name
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
