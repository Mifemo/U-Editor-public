import Foundation

/// One discovered test.
struct TestItem: Identifiable, Hashable, Sendable {
    /// What the framework's filter takes (`Module.Class/test`, `path::name`, `module::test`, `TestName`).
    let id: String
    /// Shown in the list.
    let name: String
    /// Suite, class or file the test belongs to.
    let group: String
}

enum TestStatus: Equatable, Sendable {
    case passed, failed, skipped
}

/// Test discovery and result parsing for SwiftPM, pytest, Cargo and Go (Test Explorer).
enum TestFramework: String, CaseIterable, Sendable {
    case swiftPM = "Swift"
    case pytest = "pytest"
    case cargo = "Cargo"
    case go = "Go"

    /// The framework of the project at `root`, by its manifest files.
    static func detect(in root: String) -> TestFramework? {
        let fm = FileManager.default
        func exists(_ name: String) -> Bool { fm.fileExists(atPath: (root as NSString).appendingPathComponent(name)) }
        if exists("Package.swift") { return .swiftPM }
        if exists("Cargo.toml") { return .cargo }
        if exists("go.mod") { return .go }
        if exists("pytest.ini") || exists("pyproject.toml") || exists("setup.cfg") || exists("tox.ini")
            || exists("conftest.py") || exists("tests") { return .pytest }
        return nil
    }

    var listCommand: String {
        switch self {
        case .swiftPM: return "swift test list"
        case .pytest: return "python3 -m pytest --collect-only -q"
        case .cargo: return "cargo test -- --list --format=terse"
        case .go: return "go test -list . ./..."
        }
    }

    var runAllCommand: String {
        switch self {
        case .swiftPM: return "swift test"
        case .pytest: return "python3 -m pytest -rA"
        case .cargo: return "cargo test"
        case .go: return "go test -v ./..."
        }
    }

    func runCommand(for test: TestItem) -> String {
        let quoted = "'" + test.id.replacingOccurrences(of: "'", with: "'\\''") + "'"
        switch self {
        case .swiftPM: return "swift test --filter \(quoted)"
        case .pytest: return "python3 -m pytest -rA \(quoted)"
        case .cargo: return "cargo test \(quoted) -- --exact"
        case .go: return "go test -v -run '^\(test.id)$' ./..."
        }
    }

    // MARK: Parsing

    /// The tests in the output of `listCommand`.
    func parseList(_ output: String) -> [TestItem] {
        var items: [TestItem] = []
        var seen = Set<String>()
        for raw in output.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var item: TestItem?
            switch self {
            case .swiftPM:
                // "Module.Class/testName" (XCTest) or "Module.Suite/test()" (Swift Testing).
                if let slash = line.lastIndex(of: "/"), !line.contains(" "), line.contains(".") {
                    item = TestItem(id: line, name: String(line[line.index(after: slash)...]),
                                    group: String(line[..<slash]))
                }
            case .pytest:
                // "tests/test_x.py::test_name" or "tests/test_x.py::TestClass::test_name"
                if line.contains("::"), !line.hasPrefix("=") {
                    let parts = line.components(separatedBy: "::")
                    item = TestItem(id: line, name: parts.dropFirst().joined(separator: "."), group: parts[0])
                }
            case .cargo:
                // "module::tests::name: test"
                if line.hasSuffix(": test") {
                    let path = String(line.dropLast(": test".count))
                    let parts = path.components(separatedBy: "::")
                    item = TestItem(id: path, name: parts.last ?? path,
                                    group: parts.count > 1 ? parts.dropLast().joined(separator: "::") : "tests")
                }
            case .go:
                if line.hasPrefix("Test") || line.hasPrefix("Example") || line.hasPrefix("Benchmark"),
                   !line.contains(" ") {
                    item = TestItem(id: line, name: line, group: "package")
                }
            }
            if let item, seen.insert(item.id).inserted { items.append(item) }
        }
        return items
    }

    /// Pass/fail per test id from the output of a test run.
    func parseResults(_ output: String) -> [String: TestStatus] {
        var results: [String: TestStatus] = [:]
        for raw in output.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            switch self {
            case .swiftPM:
                // Test Case '-[Module.Class testName]' passed (0.001 seconds).
                if line.hasPrefix("Test Case '-["), let close = line.range(of: "]'") {
                    let inner = line[line.index(line.startIndex, offsetBy: "Test Case '-[".count)..<close.lowerBound]
                    let parts = inner.split(separator: " ")
                    guard parts.count == 2 else { continue }
                    let id = "\(parts[0])/\(parts[1])"
                    if line.contains("' passed") { results[id] = .passed }
                    else if line.contains("' failed") { results[id] = .failed }
                    else if line.contains("' skipped") { results[id] = .skipped }
                }
            case .pytest:
                // PASSED tests/test_x.py::test_name   /   FAILED tests/test_x.py::test_name - AssertionError
                for (prefix, status) in [("PASSED ", TestStatus.passed), ("FAILED ", .failed), ("SKIPPED ", .skipped),
                                         ("ERROR ", .failed)] where line.hasPrefix(prefix) {
                    let rest = line.dropFirst(prefix.count)
                    let id = rest.components(separatedBy: " - ")[0].trimmingCharacters(in: .whitespaces)
                    results[id] = status
                }
            case .cargo:
                // test module::name ... ok / FAILED / ignored
                if line.hasPrefix("test "), let dots = line.range(of: " ... ") {
                    let id = String(line[line.index(line.startIndex, offsetBy: 5)..<dots.lowerBound])
                    let verdict = line[dots.upperBound...]
                    results[id] = verdict.hasPrefix("ok") ? .passed : verdict.hasPrefix("ignored") ? .skipped : .failed
                }
            case .go:
                // --- PASS: TestName (0.00s)
                for (prefix, status) in [("--- PASS: ", TestStatus.passed), ("--- FAIL: ", .failed),
                                         ("--- SKIP: ", .skipped)] where line.hasPrefix(prefix) {
                    let name = line.dropFirst(prefix.count).split(separator: " ").first.map(String.init) ?? ""
                    results[name] = status
                }
            }
        }
        return results
    }
}
