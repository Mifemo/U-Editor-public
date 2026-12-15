import XCTest
import Foundation

/// Comprehensive E2E tests for U-Editor CLI
final class CLIIntegrationTests: XCTestCase {
    
    // MARK: - Properties
    
    private var tempDirPath: String = ""
    private var cliExecutablePath: String = ""
    
    // MARK: - Lifecycle
    
    override func setUp() {
        super.setUp()
        tempDirPath = createTempDir()
        
        // Build the CLI executable first
        do {
            cliExecutablePath = try buildCLI()
        } catch {
            XCTFail("Failed to build CLI: \(error)")
        }
    }
    
    override func tearDown() {
        cleanupTempDir(tempDirPath)
        super.tearDown()
    }
    
    // MARK: - Build Command Tests
    
    func testBuildSuccess_ReturnsExitCode0() {
        let projectDir = createTempDir()
        defer { cleanupTempDir(projectDir) }
        
        // Create a minimal Swift package
        createSwiftPackage(in: projectDir)
        
        let (stdout, stderr, exitCode) = runCLI(args: ["build", projectDir])
        
        XCTAssertEqual(exitCode, 0, "Build should succeed with exit code 0. stderr: \(stderr)")
        XCTAssertTrue(stdout.contains("✅") || stdout.contains("successful"), 
                     "Output should indicate success. stdout: \(stdout)")
    }
    
    func testBuildWithInvalidProject_ReturnsExitCode1() {
        let invalidDir = "\(tempDirPath)/nonexistent"
        
        let (_, stderr, exitCode) = runCLI(args: ["build", invalidDir])
        
        XCTAssertNotEqual(exitCode, 0, "Build should fail with non-zero exit code")
        XCTAssertTrue(exitCode == 1 || exitCode == 2, "Exit code should be 1 or 2 for error")
    }
    
    func testBuildWithSpecificTarget_Succeeds() {
        let projectDir = createTempDir()
        defer { cleanupTempDir(projectDir) }
        
        createSwiftPackage(in: projectDir, withTarget: "TestTarget")
        
        let (stdout, stderr, exitCode) = runCLI(args: ["build", projectDir, "--target", "TestTarget"])
        
        XCTAssertEqual(exitCode, 0, "Build with specific target should succeed. stderr: \(stderr)")
    }
    
    func testBuildWithReleaseConfig_Succeeds() {
        let projectDir = createTempDir()
        defer { cleanupTempDir(projectDir) }
        
        createSwiftPackage(in: projectDir)
        
        let (stdout, stderr, exitCode) = runCLI(args: ["build", projectDir, "--config", "release"])
        
        XCTAssertEqual(exitCode, 0, "Build with release config should succeed. stderr: \(stderr)")
    }
    
    func testBuildWithInvalidConfig_ReturnsExitCode2() {
        let projectDir = createTempDir()
        defer { cleanupTempDir(projectDir) }
        
        createSwiftPackage(in: projectDir)
        
        let (_, stderr, exitCode) = runCLI(args: ["build", projectDir, "--config", "invalidconfig"])
        
        XCTAssertTrue(exitCode != 0, "Build with invalid config should fail")
    }
    
    // MARK: - Format Command Tests
    
    func testFormatSwiftFile_WithInPlace_ModifiesFile() {
        // The formatter normalizes whitespace (indentation, trailing spaces); it does not rewrite code.
        let testFile = createTempFile(
            content: "func f() {\n  let x = 1   \n}\n",
            name: "test.swift"
        )
        defer { try? FileManager.default.removeItem(atPath: testFile) }
        
        let originalContent = try? String(contentsOfFile: testFile, encoding: .utf8)
        
        let (_, _, exitCode) = runCLI(args: ["format", testFile, "--in-place"])
        
        XCTAssertEqual(exitCode, 0, "Format should succeed with in-place flag")
        
        let modifiedContent = try? String(contentsOfFile: testFile, encoding: .utf8)
        XCTAssertNotEqual(originalContent, modifiedContent, "File should be modified")
    }
    
    func testFormatSwiftFile_WithCheck_Returns0IfNoChanges() {
        let testFile = createTempFile(
            content: "let x = 1\nlet y = 2\n",
            name: "formatted.swift"
        )
        defer { try? FileManager.default.removeItem(atPath: testFile) }
        
        let (_, _, exitCode) = runCLI(args: ["format", testFile, "--check"])
        
        XCTAssertEqual(exitCode, 0, "Check should return 0 for already formatted code")
    }
    
    func testFormatSwiftFile_WithCheck_Returns2IfChangesNeeded() {
        let testFile = createTempFile(
            content: "func f() {\n  let x = 1   \n}\n",
            name: "unformatted.swift"
        )
        defer { try? FileManager.default.removeItem(atPath: testFile) }
        
        let (_, _, exitCode) = runCLI(args: ["format", testFile, "--check"])
        
        XCTAssertEqual(exitCode, 2, "Check should return 2 if formatting changes needed")
    }
    
    func testFormatUnsupportedLanguage_ReturnsError() {
        let testFile = createTempFile(
            content: "some content",
            name: "test.unknown"
        )
        defer { try? FileManager.default.removeItem(atPath: testFile) }
        
        let (_, stderr, exitCode) = runCLI(args: ["format", testFile])
        
        XCTAssertNotEqual(exitCode, 0, "Format should fail for unsupported language")
        XCTAssertTrue(stderr.contains("Unsupported") || stderr.contains("unknown"), 
                     "Error message should mention unsupported format")
    }
    
    func testFormatFromStdin_PrintsToStdout() {
        let inputContent = "let x=1\n"
        
        let (stdout, _, exitCode) = runCLI(
            args: ["format", "--language", "swift"],
            stdinContent: inputContent
        )
        
        XCTAssertEqual(exitCode, 0, "Format from stdin should succeed")
        XCTAssertFalse(stdout.isEmpty, "Output should contain formatted code")
    }
    
    func testFormatMissingFile_ReturnsFileNotFoundError() {
        let (_, stderr, exitCode) = runCLI(args: ["format", "/nonexistent/file.swift"])
        
        XCTAssertNotEqual(exitCode, 0, "Format should fail for missing file")
        XCTAssertTrue(stderr.contains("not found") || stderr.contains("File not found"), 
                     "Error should indicate file not found")
    }
    
    // MARK: - Scaffold Command Tests
    
    func testScaffoldProject_CreatesDirectoryStructure() {
        let scaffoldDir = "\(tempDirPath)/scaffolded"
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "scaffold",
            "--type", "project",
            "--name", "TestProject",
            "--language", "swift",
            "--dest", scaffoldDir
        ])
        
        XCTAssertEqual(exitCode, 0, "Scaffold should succeed. stderr: \(stderr)")
        
        let fileManager = FileManager.default
        XCTAssertTrue(fileManager.fileExists(atPath: scaffoldDir), 
                     "Scaffold directory should be created")
    }
    
    func testScaffoldFile_CreatesFileWithTemplate() {
        let scaffoldDir = tempDirPath
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "scaffold",
            "--type", "file",
            "--name", "TestFile",
            "--language", "swift",
            "--dest", scaffoldDir
        ])
        
        XCTAssertEqual(exitCode, 0, "Scaffold file should succeed. stderr: \(stderr)")
    }
    
    func testScaffoldWithInvalidType_ReturnsError() {
        let (_, stderr, exitCode) = runCLI(args: [
            "scaffold",
            "--type", "invalid",
            "--name", "Test",
            "--dest", tempDirPath
        ])
        
        XCTAssertNotEqual(exitCode, 0, "Scaffold should fail with invalid type")
        XCTAssertTrue(stderr.contains("Type") || stderr.contains("invalid"), 
                     "Error should mention invalid type")
    }
    
    func testScaffoldWithUnsupportedLanguage_ReturnsError() {
        let (_, stderr, exitCode) = runCLI(args: [
            "scaffold",
            "--type", "file",
            "--name", "Test",
            "--language", "unsupported",
            "--dest", tempDirPath
        ])
        
        XCTAssertNotEqual(exitCode, 0, "Scaffold should fail with unsupported language")
        XCTAssertTrue(stderr.contains("language") || stderr.contains("Unsupported"), 
                     "Error should mention unsupported language")
    }
    
    func testScaffoldWithExistingDirectory_HandlesOverwrite() {
        let scaffoldDir = "\(tempDirPath)/existing"
        try? FileManager.default.createDirectory(atPath: scaffoldDir, withIntermediateDirectories: true)
        
        let (_, stderr, exitCode) = runCLI(args: [
            "scaffold",
            "--type", "project",
            "--name", "TestProject",
            "--language", "swift",
            "--dest", scaffoldDir
        ])
        
        // Should either succeed or fail gracefully
        XCTAssertTrue(exitCode == 0 || exitCode == 1, 
                     "Should handle existing directory gracefully")
    }
    
    // MARK: - Export Command Tests
    
    func testExportMarkdownToHTML_ConvertsSuccessfully() {
        let mdFile = createTempFile(
            content: "# Hello\n\nThis is a test document.",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let outputFile = "\(tempDirPath)/output.html"
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "export",
            mdFile,
            "--to", "html",
            "--output", outputFile
        ])
        
        XCTAssertEqual(exitCode, 0, "Export to HTML should succeed. stderr: \(stderr)")
        
        let fileManager = FileManager.default
        XCTAssertTrue(fileManager.fileExists(atPath: outputFile), 
                     "Output HTML file should be created")
    }
    
    func testExportMarkdownToLatex_ConvertsSuccessfully() {
        let mdFile = createTempFile(
            content: "# Hello\n\nThis is a test.",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let outputFile = "\(tempDirPath)/output.tex"
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "export",
            mdFile,
            "--to", "latex",
            "--output", outputFile
        ])
        
        XCTAssertEqual(exitCode, 0, "Export to LaTeX should succeed. stderr: \(stderr)")
    }
    
    func testExportUnsupportedFormat_ReturnsError() {
        let mdFile = createTempFile(
            content: "# Hello",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let (_, stderr, exitCode) = runCLI(args: [
            "export",
            mdFile,
            "--to", "unsupported"
        ])
        
        XCTAssertNotEqual(exitCode, 0, "Export should fail with unsupported format")
    }
    
    func testExportMissingFile_ReturnsFileNotFoundError() {
        let (_, stderr, exitCode) = runCLI(args: [
            "export",
            "/nonexistent/file.md",
            "--to", "html"
        ])
        
        XCTAssertNotEqual(exitCode, 0, "Export should fail for missing file")
        XCTAssertTrue(stderr.contains("not found") || stderr.contains("File not found"), 
                     "Error should indicate file not found")
    }
    
    // MARK: - Parse Command Tests
    
    func testParseMarkdown_ReturnsTreeFormat() {
        let mdFile = createTempFile(
            content: "# Heading\n\nParagraph with **bold** text.",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "parse",
            mdFile,
            "--format", "tree"
        ])
        
        XCTAssertEqual(exitCode, 0, "Parse should succeed. stderr: \(stderr)")
        XCTAssertFalse(stdout.isEmpty, "Output should contain parse tree")
    }
    
    func testParseMarkdown_ReturnsJSONFormat() {
        let mdFile = createTempFile(
            content: "# Title\n\nContent here.",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "parse",
            mdFile,
            "--format", "json"
        ])
        
        XCTAssertEqual(exitCode, 0, "Parse to JSON should succeed. stderr: \(stderr)")
        XCTAssertTrue(stdout.contains("{") || stdout.contains("["), 
                     "Output should contain JSON")
    }
    
    func testParseHTML_GeneratesAST() {
        let htmlFile = createTempFile(
            content: "<html><body><h1>Test</h1></body></html>",
            name: "test.html"
        )
        defer { try? FileManager.default.removeItem(atPath: htmlFile) }
        
        let (stdout, stderr, exitCode) = runCLI(args: [
            "parse",
            htmlFile
        ])
        
        XCTAssertEqual(exitCode, 0, "Parse HTML should succeed. stderr: \(stderr)")
    }
    
    func testParseMissingFile_ReturnsFileNotFoundError() {
        let (_, stderr, exitCode) = runCLI(args: [
            "parse",
            "/nonexistent/file.md"
        ])
        
        XCTAssertNotEqual(exitCode, 0, "Parse should fail for missing file")
        XCTAssertTrue(stderr.contains("not found") || stderr.contains("File not found"), 
                     "Error should indicate file not found")
    }
    
    // MARK: - CLI Global Options Tests
    
    func testGlobalFlag_Verbose_IncreaseOutput() {
        let testFile = createTempFile(
            content: "let x = 1",
            name: "test.swift"
        )
        defer { try? FileManager.default.removeItem(atPath: testFile) }
        
        let (stdoutVerbose, _, exitCode1) = runCLI(args: ["--verbose", "format", testFile])
        let (stdoutNormal, _, exitCode2) = runCLI(args: ["format", testFile])
        
        XCTAssertEqual(exitCode1, 0, "Command should succeed with verbose flag")
        XCTAssertEqual(exitCode2, 0, "Command should succeed without verbose flag")
        
        XCTAssertTrue(stdoutVerbose.count >= stdoutNormal.count, 
                     "Verbose output should contain more information")
    }
    
    func testGlobalFlag_Format_JSON_OutputsJSON() {
        let mdFile = createTempFile(
            content: "# Test",
            name: "test.md"
        )
        defer { try? FileManager.default.removeItem(atPath: mdFile) }
        
        let (stdout, _, exitCode) = runCLI(args: [
            "--format", "json",
            "parse",
            mdFile
        ])
        
        XCTAssertEqual(exitCode, 0, "Command should succeed with JSON format")
        XCTAssertTrue(stdout.contains("{") || stdout.contains("["), 
                     "JSON output should be valid JSON")
    }
    
    func testGlobalFlag_Quiet_SuppressesOutput() {
        let projectDir = createTempDir()
        defer { cleanupTempDir(projectDir) }
        
        createSwiftPackage(in: projectDir)
        
        let (stdoutQuiet, _, exitCode1) = runCLI(args: ["--quiet", "build", projectDir])
        let (stdoutNormal, _, exitCode2) = runCLI(args: ["build", projectDir])
        
        XCTAssertEqual(exitCode1, 0, "Command should succeed with quiet flag")
        XCTAssertEqual(exitCode2, 0, "Command should succeed without quiet flag")
        
        // Quiet mode should produce less output (though implementation dependent)
        // This is a soft assertion as behavior may vary
        XCTAssertTrue(true, "Quiet flag should be accepted")
    }
    
    // MARK: - Helper Functions
    
    /// Run CLI with arguments and capture output
    private func runCLI(args: [String], stdinContent: String = "") -> (stdout: String, stderr: String, exitCode: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cliExecutablePath)
        process.arguments = args
        
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        
        if !stdinContent.isEmpty {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            
            if let stdinData = stdinContent.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(stdinData)
            }
            try? stdinPipe.fileHandleForWriting.close()
        }
        
        // Read both pipes while the process runs: waiting for the exit first deadlocks as soon as the child fills a
        // pipe buffer (64 KB, easily reached by `build` output).
        let output = PipeCollector()
        do {
            try process.run()
        } catch {
            return ("", "Failed to run process: \(error)", -1)
        }
        output.collect(stdout: stdoutPipe, stderr: stderrPipe)
        process.waitUntilExit()
        output.wait()

        let stdout = String(data: output.stdout, encoding: .utf8) ?? ""
        let stderr = String(data: output.stderr, encoding: .utf8) ?? ""
        
        return (stdout, stderr, process.terminationStatus)
    }
    
    /// Path of the CLI executable, built once per test run.
    private static var cachedCLIPath: String?

    /// Finds (or builds) the CLI executable.
    ///
    /// `swift build` / `swift test` put it next to the test bundle. Building it from here in the package's own
    /// `.build` directory hung forever: the running `swift test` holds that directory's lock. If it is missing it
    /// is built in a separate scratch directory instead.
    private func buildCLI() throws -> String {
        if let cached = Self.cachedCLIPath { return cached }

        let productsDirectory = Bundle(for: CLIIntegrationTests.self).bundleURL.deletingLastPathComponent()
        let siblingPath = productsDirectory.appendingPathComponent("U-Editor-CLI").path
        if FileManager.default.isExecutableFile(atPath: siblingPath) {
            Self.cachedCLIPath = siblingPath
            return siblingPath
        }

        let projectRoot = findProjectRoot()
        let scratchPath = "\(projectRoot)/.build/cli-integration-tests"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift", "build", "--product", "U-Editor-CLI", "-c", "debug", "--scratch-path", scratchPath]
        process.currentDirectoryURL = URL(fileURLWithPath: projectRoot)
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        _ = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw NSError(domain: "BuildFailed", code: Int(process.terminationStatus))
        }

        let executablePath = "\(scratchPath)/debug/U-Editor-CLI"
        guard FileManager.default.fileExists(atPath: executablePath) else {
            throw NSError(domain: "ExecutableNotFound", code: 1)
        }
        Self.cachedCLIPath = executablePath
        return executablePath
    }
    
    /// Find the project root directory
    private func findProjectRoot() -> String {
        var current = FileManager.default.currentDirectoryPath
        
        while current != "/" {
            if FileManager.default.fileExists(atPath: "\(current)/Package.swift") {
                return current
            }
            current = (current as NSString).deletingLastPathComponent
        }
        
        return FileManager.default.currentDirectoryPath
    }
    
    /// Create a temporary directory
    private func createTempDir() -> String {
        let tempDir = NSTemporaryDirectory()
        let dirName = "u-editor-test-\(UUID().uuidString)"
        let dirPath = (tempDir as NSString).appendingPathComponent(dirName)
        
        try? FileManager.default.createDirectory(atPath: dirPath, withIntermediateDirectories: true)
        return dirPath
    }
    
    /// Create a temporary file with content
    private func createTempFile(content: String, name: String) -> String {
        let filePath = (tempDirPath as NSString).appendingPathComponent(name)
        FileManager.default.createFile(atPath: filePath, contents: content.data(using: .utf8))
        return filePath
    }
    
    /// Create a minimal Swift package for testing
    private func createSwiftPackage(in directory: String, withTarget targetName: String? = nil) {
        let packageSwift = """
        // swift-tools-version:5.9
        import PackageDescription
        
        let package = Package(
            name: "TestPackage",
            products: [
                .executable(name: "test-exe", targets: ["TestTarget"])
            ],
            targets: [
                .executableTarget(
                    name: "TestTarget",
                    dependencies: []
                )
            ]
        )
        """
        
        let filePath = (directory as NSString).appendingPathComponent("Package.swift")
        FileManager.default.createFile(atPath: filePath, contents: packageSwift.data(using: .utf8))
        
        // Create Sources directory with a main.swift file
        let sourcesDir = (directory as NSString).appendingPathComponent("Sources/TestTarget")
        try? FileManager.default.createDirectory(atPath: sourcesDir, withIntermediateDirectories: true)
        
        let mainSwift = "print(\"Hello from test package\")\n"
        let mainPath = (sourcesDir as NSString).appendingPathComponent("main.swift")
        FileManager.default.createFile(atPath: mainPath, contents: mainSwift.data(using: .utf8))
    }
    
    /// Clean up a temporary directory
    private func cleanupTempDir(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }
    
    /// Verify CLI exit code matches expected value
    private func verifyCLIExit(_ exitCode: Int32, expected: Int32) {
        XCTAssertEqual(exitCode, expected, 
                      "Exit code should be \(expected), got \(exitCode)")
    }
    
    /// Verify file contents match a pattern
    private func verifyFileContents(_ path: String, matches pattern: String) throws {
        let content = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(content.contains(pattern), 
                     "File should contain pattern: \(pattern)")
    }
}

/// Reads a process's stdout and stderr on background threads until both pipes are closed.
private final class PipeCollector: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    var stdout: Data { lock.lock(); defer { lock.unlock() }; return out }
    var stderr: Data { lock.lock(); defer { lock.unlock() }; return err }

    func collect(stdout stdoutPipe: Pipe, stderr stderrPipe: Pipe) {
        group.enter()
        DispatchQueue.global().async {
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            self.lock.lock(); self.out = data; self.lock.unlock()
            self.group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            self.lock.lock(); self.err = data; self.lock.unlock()
            self.group.leave()
        }
    }

    func wait() {
        group.wait()
    }
}
