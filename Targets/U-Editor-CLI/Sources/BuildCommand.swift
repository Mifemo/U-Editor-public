import ArgumentParser
import Foundation

/// Build command for compiling Swift projects
struct BuildCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "build",
        abstract: "Build a Swift project",
        discussion: "Compiles a Swift project with the specified target and configuration. Supports real-time output streaming and post-build execution."
    )
    
    @Argument(help: "Path to project directory (default: current directory)")
    var project: String?
    
    @Option(name: .shortAndLong, help: "Specific target to build")
    var target: String?
    
    @Option(name: .shortAndLong, help: "Build configuration (debug or release)")
    var config: String = "debug"
    
    @Flag(name: .shortAndLong, help: "Run the executable after building")
    var runAfterBuild: Bool = false
    
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false
    
    mutating func run() throws {
        let projectPath = project ?? FileManager.default.currentDirectoryPath
        let buildTarget = target
        let buildConfig = config
        let isVerbose = CLIRuntime.isVerbose(local: verbose)
        let service = BuildService(verbose: isVerbose)
        
        do {
            if isVerbose {
                print("🔨 Starting build...")
                print("   Project: \(projectPath)")
                if let buildTarget = buildTarget {
                    print("   Target: \(buildTarget)")
                }
                print("   Config: \(buildConfig)")
                print()
            }
            
            let result = try runSynchronously {
                try await service.build(projectPath: projectPath, target: buildTarget, config: buildConfig)
            }
            
            if isVerbose {
                print("\nBuild output:")
                print(result.output)
            }
            
            if !result.success {
                if !result.errors.isEmpty {
                    print("\n❌ Build failed with \(result.errors.count) error(s):")
                    for error in result.errors {
                        let location = "\(error.file):\(error.line):\(error.column)"
                        print("  \(location): \(error.severity): \(error.message)")
                    }
                }
                if !result.warnings.isEmpty {
                    print("\n⚠️  \(result.warnings.count) warning(s):")
                    for warning in result.warnings {
                        let location = "\(warning.file):\(warning.line)"
                        print("  \(location): \(warning.message)")
                    }
                }
                throw CLIError.buildFailed(message: "Build exited with code \(result.exitCode)")
            }
            
            if CLIRuntime.context.format == .json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(result), let text = String(data: data, encoding: .utf8) {
                    print(text)
                }
            } else if !CLIRuntime.context.quiet {
                if !result.warnings.isEmpty {
                    print("\n⚠️  Build completed with \(result.warnings.count) warning(s)")
                    for warning in result.warnings {
                        let location = "\(warning.file):\(warning.line)"
                        print("  \(location): \(warning.message)")
                    }
                }
                
                let durationStr = String(format: "%.2f", result.duration)
                print("\n✅ Build successful in \(durationStr)s")
            }
            
            if runAfterBuild {
                if isVerbose {
                    print("\n🚀 Running executable...")
                }
                try executeBuiltProduct(at: projectPath, target: buildTarget, config: buildConfig)
            }
            
        } catch let error as CLIError {
            printErr("❌ \(error.errorDescription ?? "Unknown error")")
            if let suggestion = error.recoverySuggestion {
                printErr("   \(suggestion)")
            }
            Darwin.exit(error.exitCode())
        } catch {
            printErr("❌ Unexpected error: \(error.localizedDescription)")
            Darwin.exit(1)
        }
    }
    
    /// Bridges async code into the synchronous `run()` by blocking on a semaphore.
    /// Safe here because `run()` is not on the cooperative pool; simpler would be `AsyncParsableCommand`
    /// (as `ExportCommand` already uses), which would make this helper unnecessary.
    private func runSynchronously<T>(_ operation: @escaping () async throws -> T) throws -> T {
        var result: Result<T, Error>?
        let semaphore = DispatchSemaphore(value: 0)
        
        Task {
            do {
                result = .success(try await operation())
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        
        semaphore.wait()
        
        if let result = result {
            return try result.get()
        } else {
            throw CLIError.internalError(message: "Async operation did not complete")
        }
    }
    
    /// Launches `<project>/.build/<config>/<target>` after a successful build.
    /// The built program is started without arguments (the CLI's own flags are not forwarded).
    /// `.build/<config>` is the SwiftPM symlink for host-platform builds.
    private func executeBuiltProduct(at projectPath: String, target: String?, config: String) throws {
        let buildPath = "\(projectPath)/.build/\(config)"
        let executableName = target ?? FileManager.default.displayName(atPath: projectPath)
        let executablePath = "\(buildPath)/\(executableName)"
        
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: executablePath) else {
            throw CLIError.fileNotFound(path: executablePath)
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = []
        
        try process.run()
        process.waitUntilExit()
        
        let exitCode = process.terminationStatus
        if exitCode != 0 {
            Darwin.exit(exitCode)
        }
    }
}
