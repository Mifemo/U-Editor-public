import XCTest
import Foundation

/// End-to-end integration tests for terminal/build output capture and error parsing
final class TerminalIntegrationTests: XCTestCase {
    
    // MARK: - Setup & Teardown
    
    override func setUpWithError() throws {
        try super.setUpWithError()
        // Setup for integration tests
        continueAfterFailure = false
    }
    
    override func tearDownWithError() throws {
        try super.tearDownWithError()
        // Cleanup after tests
    }
    
    // MARK: - Swift Build Tests
    
    func testSwiftBuildSuccessOutput() throws {
        let testProject = createTestSwiftProject()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runSwiftBuild(in: testProject)
        
        XCTAssertEqual(exitCode, 0, "Swift build should succeed")
        XCTAssertTrue(output.contains("Building for production"), "Should contain build info")
    }
    
    func testSwiftCompilationError() throws {
        let testProject = createTestSwiftProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runSwiftBuild(in: testProject)
        
        XCTAssertNotEqual(exitCode, 0, "Swift build should fail")
        XCTAssertTrue(output.contains("error:"), "Should contain error message")
        
        let errors = parseSwiftErrors(from: output)
        XCTAssertGreaterThan(errors.count, 0, "Should parse compilation errors")
        
        if let firstError = errors.first {
            XCTAssertTrue(firstError.file.contains("main.swift"), "Error should reference main.swift")
            XCTAssertGreaterThan(firstError.line, 0, "Error should have line number")
        }
    }
    
    func testSwiftWarningParsing() throws {
        let testProject = createTestSwiftProjectWithWarning()
        defer { cleanupTestProject(testProject) }
        
        let (output, _) = runSwiftBuild(in: testProject)
        
        let warnings = parseSwiftWarnings(from: output)
        XCTAssertGreaterThan(warnings.count, 0, "Should parse warnings")
        
        if let firstWarning = warnings.first {
            XCTAssertTrue(firstWarning.message.contains("warning:"), "Should contain warning")
        }
    }
    
    // MARK: - C++ Build Tests
    
    func testCppBuildSuccess() throws {
        let testProject = createTestCppProject()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runCppBuild(in: testProject)
        
        XCTAssertEqual(exitCode, 0, "C++ build should succeed")
    }
    
    func testCppCompilationError() throws {
        let testProject = createTestCppProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runCppBuild(in: testProject)
        
        XCTAssertNotEqual(exitCode, 0, "C++ build should fail")
        
        let errors = parseCppErrors(from: output)
        XCTAssertGreaterThan(errors.count, 0, "Should parse C++ compilation errors")
    }
    
    // MARK: - Rust Build Tests
    
    func testRustBuildSuccess() throws {
        let testProject = createTestRustProject()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runCargoBuild(in: testProject)
        
        XCTAssertEqual(exitCode, 0, "Rust build should succeed")
        XCTAssertTrue(output.contains("Finished"), "Should contain completion message")
    }
    
    func testRustCompilationError() throws {
        let testProject = createTestRustProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runCargoBuild(in: testProject)
        
        XCTAssertNotEqual(exitCode, 0, "Rust build should fail")
        
        let errors = parseRustErrors(from: output)
        XCTAssertGreaterThan(errors.count, 0, "Should parse Rust errors")
    }
    
    // MARK: - Python Tests
    
    func testPythonSyntaxError() throws {
        let testProject = createTestPythonProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, exitCode) = runPythonLint(in: testProject)
        
        XCTAssertNotEqual(exitCode, 0, "Linting should fail on syntax error")
        
        let errors = parsePythonErrors(from: output)
        XCTAssertGreaterThan(errors.count, 0, "Should parse Python syntax errors")
    }
    
    // MARK: - Error Table Tests
    
    func testErrorTablePopulation() throws {
        let testProject = createTestSwiftProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, _) = runSwiftBuild(in: testProject)
        let errors = parseSwiftErrors(from: output)
        
        var errorTable: [CompilerError] = []
        for error in errors {
            errorTable.append(CompilerError(
                id: UUID(),
                file: error.file,
                line: error.line,
                column: error.column,
                message: error.message,
                severity: error.severity,
                language: .swift
            ))
        }
        
        XCTAssertEqual(errorTable.count, errors.count, "Error table should contain all parsed errors")
    }
    
    // MARK: - Error Navigation Tests
    
    func testErrorLineHighlighting() throws {
        let testProject = createTestSwiftProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, _) = runSwiftBuild(in: testProject)
        let errors = parseSwiftErrors(from: output)
        
        guard let firstError = errors.first else {
            XCTFail("Should have at least one error")
            return
        }
        
        // Verify error can be used to navigate to file
        let fileURL = URL(fileURLWithPath: testProject).appendingPathComponent(firstError.file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), 
                     "Error file should exist: \(fileURL.path)")
        
        // Verify line number is reasonable
        XCTAssertGreaterThan(firstError.line, 0, "Line number should be positive")
    }
    
    func testMultipleErrorsInSingleFile() throws {
        let testProject = createTestSwiftProjectWithMultipleErrors()
        defer { cleanupTestProject(testProject) }
        
        let (output, _) = runSwiftBuild(in: testProject)
        let errors = parseSwiftErrors(from: output)
        
        XCTAssertGreaterThan(errors.count, 1, "Should have multiple errors")
        
        let mainSwiftErrors = errors.filter { $0.file.contains("main.swift") }
        XCTAssertGreaterThan(mainSwiftErrors.count, 0, "Should have errors in main.swift")
    }
    
    // MARK: - macOS Compatibility Tests
    
    func testMacOSVersionCompatibility() throws {
        let processInfo = ProcessInfo.processInfo
        let osVersion = processInfo.operatingSystemVersion
        
        let requiredMajorVersion = 12
        XCTAssertGreaterThanOrEqual(osVersion.majorVersion, requiredMajorVersion,
                                   "Tests require macOS 12 or later")
    }
    
    func testTerminalOutputCapture() throws {
        let testProject = createTestSwiftProject()
        defer { cleanupTestProject(testProject) }
        
        let output = captureTerminalOutput {
            runSwiftBuild(in: testProject)
        }
        
        XCTAssertFalse(output.isEmpty, "Should capture terminal output")
    }
    
    // MARK: - Performance Tests
    
    func testBuildPerformance() throws {
        let testProject = createTestSwiftProject()
        defer { cleanupTestProject(testProject) }
        
        measure {
            _ = runSwiftBuild(in: testProject)
        }
    }
    
    // MARK: - Integration with Error Parser
    
    func testErrorParserIntegration() throws {
        let testProject = createTestSwiftProjectWithError()
        defer { cleanupTestProject(testProject) }
        
        let (output, _) = runSwiftBuild(in: testProject)
        
        // Test that errors can be parsed and used by UI
        let parser = CompilerErrorParser(language: .swift)
        let errors = parser.parse(output: output)
        
        XCTAssertGreaterThan(errors.count, 0, "Parser should extract errors")
        
        for error in errors {
            XCTAssertFalse(error.file.isEmpty, "Error should have file path")
            XCTAssertGreaterThan(error.line, 0, "Error should have line number")
            XCTAssertFalse(error.message.isEmpty, "Error should have message")
        }
    }
    
    // MARK: - Live Build Output Tests
    
    func testLiveBuildOutputStreaming() throws {
        let testProject = createTestSwiftProject()
        defer { cleanupTestProject(testProject) }
        
        var outputLines: [String] = []
        
        // Simulate streaming output
        let process = runSwiftBuildAsync(in: testProject) { line in
            outputLines.append(line)
        }
        
        // Wait for completion
        process.waitUntilExit()
        
        XCTAssertGreaterThan(outputLines.count, 0, "Should receive output lines")
    }
}

// MARK: - Helper Functions

private func createTestSwiftProject() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainSwiftPath = tempDir + "/main.swift"
    let source = """
    print("Hello, World!")
    """
    
    try! source.write(toFile: mainSwiftPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestSwiftProjectWithError() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainSwiftPath = tempDir + "/main.swift"
    let source = """
    print("Hello, World!"
    """
    
    try! source.write(toFile: mainSwiftPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestSwiftProjectWithWarning() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainSwiftPath = tempDir + "/main.swift"
    let source = """
    let unusedVariable = 42
    print("Hello, World!")
    """
    
    try! source.write(toFile: mainSwiftPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestSwiftProjectWithMultipleErrors() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainSwiftPath = tempDir + "/main.swift"
    let source = """
    print("Hello
    let x = 
    func foo(
    """
    
    try! source.write(toFile: mainSwiftPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestCppProject() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainCppPath = tempDir + "/main.cpp"
    let source = """
    #include <iostream>
    int main() {
        std::cout << "Hello, World!" << std::endl;
        return 0;
    }
    """
    
    try! source.write(toFile: mainCppPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestCppProjectWithError() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainCppPath = tempDir + "/main.cpp"
    let source = """
    #include <iostream>
    int main() {
        std::cout << "Hello, World!" << std::endl
        return 0;
    }
    """
    
    try! source.write(toFile: mainCppPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestRustProject() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let cargoPath = tempDir + "/Cargo.toml"
    let cargoContent = """
    [package]
    name = "test-app"
    version = "0.1.0"
    edition = "2021"
    """
    
    try! cargoContent.write(toFile: cargoPath, atomically: true, encoding: .utf8)
    
    try! FileManager.default.createDirectory(atPath: tempDir + "/src", withIntermediateDirectories: true)
    
    let mainPath = tempDir + "/src/main.rs"
    let source = """
    fn main() {
        println!("Hello, world!");
    }
    """
    
    try! source.write(toFile: mainPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestRustProjectWithError() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let cargoPath = tempDir + "/Cargo.toml"
    let cargoContent = """
    [package]
    name = "test-app"
    version = "0.1.0"
    edition = "2021"
    """
    
    try! cargoContent.write(toFile: cargoPath, atomically: true, encoding: .utf8)
    
    try! FileManager.default.createDirectory(atPath: tempDir + "/src", withIntermediateDirectories: true)
    
    let mainPath = tempDir + "/src/main.rs"
    let source = """
    fn main() {
        let x: i32 = "not a number";
    }
    """
    
    try! source.write(toFile: mainPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func createTestPythonProjectWithError() -> String {
    let tempDir = NSTemporaryDirectory() + UUID().uuidString
    try! FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    
    let mainPath = tempDir + "/main.py"
    let source = """
    def main()
        print("Hello, World!")
    """
    
    try! source.write(toFile: mainPath, atomically: true, encoding: .utf8)
    
    return tempDir
}

private func runSwiftBuild(in projectPath: String) -> (output: String, exitCode: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
    process.arguments = ["build", "-C", projectPath]
    
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    
    do {
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        return (output, process.terminationStatus)
    } catch {
        return ("Error: \(error)", -1)
    }
}

private func runCppBuild(in projectPath: String) -> (output: String, exitCode: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/clang++")
    
    let mainCpp = projectPath + "/main.cpp"
    process.arguments = ["-o", projectPath + "/output", mainCpp]
    
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    
    do {
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        return (output, process.terminationStatus)
    } catch {
        return ("Error: \(error)", -1)
    }
}

private func runCargoBuild(in projectPath: String) -> (output: String, exitCode: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/cargo")
    process.arguments = ["build", "-C", projectPath]
    
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    
    do {
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        return (output, process.terminationStatus)
    } catch {
        return ("Error: \(error)", -1)
    }
}

private func runPythonLint(in projectPath: String) -> (output: String, exitCode: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    
    let mainPy = projectPath + "/main.py"
    process.arguments = ["-m", "py_compile", mainPy]
    
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    
    do {
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        return (output, process.terminationStatus)
    } catch {
        return ("Error: \(error)", -1)
    }
}

private func runSwiftBuildAsync(in projectPath: String, onOutput: @escaping (String) -> Void) -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
    process.arguments = ["build", "-C", projectPath, "-v"]
    
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    
    DispatchQueue.global().async {
        while process.isRunning {
            if let line = readLine(from: pipe) {
                onOutput(line)
            }
        }
    }
    
    try? process.run()
    return process
}

private func readLine(from pipe: Pipe) -> String? {
    let data = pipe.fileHandleForReading.availableData
    if data.isEmpty { return nil }
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func cleanupTestProject(_ path: String) {
    try? FileManager.default.removeItem(atPath: path)
}

private func captureTerminalOutput(block: () -> (String, Int32)) -> String {
    let (output, _) = block()
    return output
}

// MARK: - Error Parsing Functions

private func parseSwiftErrors(from output: String) -> [ParsedError] {
    var errors: [ParsedError] = []
    
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
        if line.contains("error:") {
            if let error = parseSwiftErrorLine(String(line)) {
                errors.append(error)
            }
        }
    }
    
    return errors
}

private func parseSwiftWarnings(from output: String) -> [ParsedError] {
    var warnings: [ParsedError] = []
    
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
        if line.contains("warning:") {
            let message = String(line)
            warnings.append(ParsedError(
                file: "unknown",
                line: 0,
                column: 0,
                message: message,
                severity: .warning
            ))
        }
    }
    
    return warnings
}

private func parseSwiftErrorLine(_ line: String) -> ParsedError? {
    // Example: /path/to/file.swift:10:5: error: unexpected EOF
    let components = line.split(separator: ":", maxSplits: 4)
    guard components.count >= 4 else { return nil }
    
    let file = String(components[0])
    let lineNum = Int(components[1]) ?? 0
    let column = Int(components[2]) ?? 0
    let message = components.dropFirst(3).joined(separator: ":")
    
    return ParsedError(
        file: file,
        line: lineNum,
        column: column,
        message: message.trimmingCharacters(in: .whitespaces),
        severity: .error
    )
}

private func parseCppErrors(from output: String) -> [ParsedError] {
    var errors: [ParsedError] = []
    
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
        if line.contains("error:") || line.contains("error:") {
            let components = line.split(separator: ":", maxSplits: 3)
            if components.count >= 3 {
                errors.append(ParsedError(
                    file: String(components[0]),
                    line: Int(components[1]) ?? 0,
                    column: Int(components[2]) ?? 0,
                    message: components.dropFirst(3).joined(separator: ":"),
                    severity: .error
                ))
            }
        }
    }
    
    return errors
}

private func parseRustErrors(from output: String) -> [ParsedError] {
    var errors: [ParsedError] = []
    
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
        if line.contains("error:") || line.contains("error[") {
            let message = String(line)
            errors.append(ParsedError(
                file: "unknown",
                line: 0,
                column: 0,
                message: message,
                severity: .error
            ))
        }
    }
    
    return errors
}

private func parsePythonErrors(from output: String) -> [ParsedError] {
    var errors: [ParsedError] = []
    
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
        if line.contains("SyntaxError") || line.contains("Error") {
            errors.append(ParsedError(
                file: "unknown",
                line: 0,
                column: 0,
                message: String(line),
                severity: .error
            ))
        }
    }
    
    return errors
}

// MARK: - Model Types

struct ParsedError {
    let file: String
    let line: Int
    let column: Int
    let message: String
    let severity: ErrorSeverity
}

enum ErrorSeverity {
    case error
    case warning
    case note
}

struct CompilerError: Identifiable {
    let id: UUID
    let file: String
    let line: Int
    let column: Int
    let message: String
    let severity: ErrorSeverity
    let language: ProgrammingLanguage
}

enum ProgrammingLanguage: String, Sendable {
    case swift
    case cpp
    case rust
    case python
    case javascript
    case typescript
}

class CompilerErrorParser {
    let language: ProgrammingLanguage
    
    init(language: ProgrammingLanguage) {
        self.language = language
    }
    
    func parse(output: String) -> [CompilerError] {
        switch language {
        case .swift:
            return parseSwiftErrors(from: output).map { error in
                CompilerError(
                    id: UUID(),
                    file: error.file,
                    line: error.line,
                    column: error.column,
                    message: error.message,
                    severity: error.severity,
                    language: .swift
                )
            }
        case .cpp:
            return parseCppErrors(from: output).map { error in
                CompilerError(
                    id: UUID(),
                    file: error.file,
                    line: error.line,
                    column: error.column,
                    message: error.message,
                    severity: error.severity,
                    language: .cpp
                )
            }
        case .rust:
            return parseRustErrors(from: output).map { error in
                CompilerError(
                    id: UUID(),
                    file: error.file,
                    line: error.line,
                    column: error.column,
                    message: error.message,
                    severity: error.severity,
                    language: .rust
                )
            }
        case .python:
            return parsePythonErrors(from: output).map { error in
                CompilerError(
                    id: UUID(),
                    file: error.file,
                    line: error.line,
                    column: error.column,
                    message: error.message,
                    severity: error.severity,
                    language: .python
                )
            }
        default:
            return []
        }
    }
}
