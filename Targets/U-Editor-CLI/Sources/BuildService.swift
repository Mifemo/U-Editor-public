import Foundation

// MARK: - Build Service

/// Thread-safe holder to move `Data` out of a pipe-reading thread.
private final class PipeDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ newValue: Data) { lock.lock(); data = newValue; lock.unlock() }
    func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}

/// Service for building Swift projects
struct BuildService: Sendable {
    private let verbose: Bool
    
    init(verbose: Bool = false) {
        self.verbose = verbose
    }
    
    /// Builds a Swift project
    /// - Parameters:
    ///   - projectPath: Path to the project directory (or nil for current directory)
    ///   - target: Specific target to build (or nil for all targets)
    ///   - config: Build configuration ("debug" or "release")
    /// - Returns: BuildResult with compilation details
    /// - Throws: CLIError if build fails
    func build(
        projectPath: String?,
        target: String?,
        config: String
    ) async throws -> BuildResult {
        let path = projectPath ?? FileManager.default.currentDirectoryPath
        
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CLIError.fileNotFound(path: path)
        }
        
        let startTime = Date()
        let args = buildCompilerArgs(target: target, config: config)
        
        let (output, exitCode) = try await runCompiler(args: args, workingDirectory: path)
        let duration = Date().timeIntervalSince(startTime)
        
        let (errors, warnings) = parseCompilerOutput(output)
        
        let success = exitCode == 0
        
        return BuildResult(
            success: success,
            output: output,
            errors: errors,
            warnings: warnings,
            duration: duration,
            exitCode: exitCode
        )
    }
    
    /// Gets project information
    /// - Parameters:
    ///   - path: Path to the project directory
    /// - Returns: ProjectInfo with metadata
    /// - Throws: CLIError if project info cannot be determined
    func getProjectInfo(path: String) async throws -> ProjectInfo {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CLIError.fileNotFound(path: path)
        }
        
        let projectName = fileManager.displayName(atPath: path)
        
        var targets: [String] = []
        do {
            let contents = try fileManager.contentsOfDirectory(atPath: path)
            for item in contents {
                let itemPath = "\(path)/\(item)"
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: itemPath, isDirectory: &isDir), isDir.boolValue {
                    if item.hasSuffix(".xcodeproj") || item.hasSuffix(".package") {
                        targets.append((item as NSString).deletingPathExtension)
                    }
                }
            }
        } catch {
            throw CLIError.internalError(message: "Failed to read project directory: \(error.localizedDescription)")
        }
        
        let swiftVersion = try await getSwiftVersion()
        
        return ProjectInfo(
            name: projectName,
            path: path,
            targets: targets.isEmpty ? [projectName] : targets,
            swiftVersion: swiftVersion
        )
    }
    
    // MARK: - Private Methods
    
    private func buildCompilerArgs(target: String?, config: String) -> [String] {
        var args = ["build", "-c", config]
        
        if let target = target {
            // `--target` builds a target by name (what the option promises); `--product` failed for every target
            // whose name differs from a product name.
            args.append("--target")
            args.append(target)
        }
        
        return args
    }
    
    /// Runs `swift <args>` in `workingDirectory` and returns stdout+stderr combined with the exit status.
    /// Both pipes are drained concurrently so a noisy build cannot fill a pipe buffer and deadlock.
    private func runCompiler(
        args: [String],
        workingDirectory: String
    ) async throws -> (output: String, exitCode: Int32) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                process.arguments = ["swift"] + args
                process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

                let outputPipe = Pipe()
                let errorPipe = Pipe()
                process.standardOutput = outputPipe
                process.standardError = errorPipe

                do {
                    try process.run()
                } catch {
                    // The process never launched, so terminationStatus must not be read.
                    continuation.resume(throwing: CLIError.processError(code: -1, stderr: error.localizedDescription))
                    return
                }

                let outBox = PipeDataBox()
                let errBox = PipeDataBox()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outBox.set(outputPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errBox.set(errorPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                group.wait()
                process.waitUntilExit()

                let combinedOutput = [String(decoding: outBox.get(), as: UTF8.self),
                                      String(decoding: errBox.get(), as: UTF8.self)]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                continuation.resume(returning: (combinedOutput, process.terminationStatus))
            }
        }
    }

    private func parseCompilerOutput(_ output: String) -> (errors: [CompilerError], warnings: [CompilerWarning]) {
        var errors: [CompilerError] = []
        var warnings: [CompilerWarning] = []
        
        let lines = output.components(separatedBy: .newlines)
        
        for line in lines {
            if let error = parseErrorLine(line) {
                errors.append(error)
            } else if let warning = parseWarningLine(line) {
                warnings.append(warning)
            }
        }
        
        return (errors, warnings)
    }
    
    private func parseErrorLine(_ line: String) -> CompilerError? {
        let pattern = #"^(.*?):(\d+):(\d+): error: (.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, options: [], range: nsRange) else {
            return nil
        }
        
        guard match.numberOfRanges == 5 else {
            return nil
        }
        
        let filePath = extractedString(at: 1, in: line, match: match)
        let lineNum = Int(extractedString(at: 2, in: line, match: match)) ?? 0
        let column = Int(extractedString(at: 3, in: line, match: match)) ?? 0
        let message = extractedString(at: 4, in: line, match: match)
        
        return CompilerError(
            file: filePath,
            line: lineNum,
            column: column,
            message: message,
            severity: "error"
        )
    }
    
    private func parseWarningLine(_ line: String) -> CompilerWarning? {
        let pattern = #"^(.*?):(\d+): warning: (.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, options: [], range: nsRange) else {
            return nil
        }
        
        guard match.numberOfRanges == 4 else {
            return nil
        }
        
        let filePath = extractedString(at: 1, in: line, match: match)
        let lineNum = Int(extractedString(at: 2, in: line, match: match)) ?? 0
        let message = extractedString(at: 3, in: line, match: match)
        
        return CompilerWarning(
            file: filePath,
            line: lineNum,
            message: message
        )
    }
    
    private func extractedString(at index: Int, in string: String, match: NSTextCheckingResult) -> String {
        guard let range = Range(match.range(at: index), in: string) else {
            return ""
        }
        return String(string[range])
    }
    
    private func getSwiftVersion() async throws -> String? {
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                process.arguments = ["swift", "--version"]
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = Pipe()
                
                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
