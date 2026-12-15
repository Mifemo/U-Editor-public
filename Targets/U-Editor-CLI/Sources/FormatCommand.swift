import ArgumentParser
import Foundation

/// Format command for code formatting
struct FormatCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "format",
        abstract: "Format source files",
        discussion: "Applies formatting rules to source files. Supports multiple languages (.swift, .py, .json, .md, .yaml, .xml, .ts, .js, .cpp, .c, .go, .rs) and reads from stdin if no file provided."
    )
    
    @Argument(help: "File(s) to format (reads from stdin if not provided)")
    var files: [String] = []
    
    @Option(name: .shortAndLong, help: "Language hint: swift, python, json, markdown, yaml, xml, typescript, javascript, cpp, c, go, rust")
    var language: String?
    
    @Flag(name: .shortAndLong, help: "Write formatted result back to file")
    var inPlace: Bool = false
    
    @Flag(name: .shortAndLong, help: "Check if formatting is needed (exit with 2 if changes needed)")
    var check: Bool = false
    
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false
    
    @Flag(name: .long, help: "Enable batch operations mode for processing multiple files concurrently")
    var enableBatch: Bool = false
    
    @Option(
        name: .long,
        help: "Maximum concurrent batch operations (1-16, default: 4)"
    )
    var batchConcurrency: Int = 4
    
    mutating func run() async throws {
        do {
            try await runFormat()
        } catch let error as CLIError {
            // Errors go to stderr (stdout carries the formatted text) with the documented exit code.
            printErr("❌ \(error.errorDescription ?? "Unknown error")")
            if let suggestion = error.recoverySuggestion {
                printErr("   \(suggestion)")
            }
            throw ExitCode(error.exitCode())
        }
    }

    private mutating func runFormat() async throws {
        // Indentation width and line endings come from the nearest .editorconfig (stdin has no path: defaults).
        let service = files.first.map { FormatterService.configured(forFile: $0) } ?? FormatterService()
        let isVerbose = CLIRuntime.isVerbose(local: verbose)
        let shouldCheck = check
        let shouldInPlace = inPlace
        let fileList = files
        // Several files always go through the batch path; the single-file path below only handles the first file
        // and would silently ignore the rest.
        let isBatchMode = fileList.count > 1
        
        // Handle batch mode
        if isBatchMode {
            try await runBatchFormat(
                files: fileList,
                language: language,
                inPlace: shouldInPlace,
                verbose: isVerbose
            )
            return
        }
        
        // Single file mode
        let content: String
        if let filePath = fileList.first {
            let fileManager = FileManager.default
            guard fileManager.fileExists(atPath: filePath) else {
                throw CLIError.fileNotFound(path: filePath)
            }
            content = try String(contentsOfFile: filePath, encoding: .utf8)
        } else {
            // Read from stdin
            var input = ""
            while let line = readLine(strippingNewline: false) {
                input.append(line)
            }
            content = input
        }
        
        // Determine language
        let detectedLanguage: String
        if let lang = language {
            detectedLanguage = lang
        } else if let filePath = fileList.first {
            let ext = URL(fileURLWithPath: filePath).pathExtension
            if let detected = service.detectLanguage(from: ext) {
                detectedLanguage = detected
            } else {
                throw CLIError.unsupportedLanguage(language: ext.isEmpty ? "unknown" : ext)
            }
        } else {
            throw CLIError.invalidArgument(message: "Language must be specified with --language when reading from stdin")
        }
        
        if isVerbose {
            printErr("📝 Formatting with language: \(detectedLanguage)")
        }
        
        // Format content
        let result = try await service.format(content: content, language: detectedLanguage, check: shouldCheck)
        
        if isVerbose {
            let durationStr = String(format: "%.3f", result.duration)
            let status = result.changed ? "changed" : "unchanged"
            printErr("✅ Format complete (\(status)) in \(durationStr)s")
        }
        
        // Handle check mode
        if shouldCheck {
            if result.changed {
                if isVerbose {
                    printErr("ℹ️  Formatting changes detected")
                }
                throw ExitCode(2)
            }
            return
        }
        
        // Handle in-place mode
        if shouldInPlace, let filePath = fileList.first {
            try result.formatted.write(toFile: filePath, atomically: true, encoding: .utf8)
            if isVerbose {
                printErr("💾 Written to: \(filePath)")
            }
        } else {
            // Print to stdout
            print(result.formatted, terminator: "")
        }
    }
    
    /// Run batch formatting on multiple files
    private mutating func runBatchFormat(
        files: [String],
        language: String?,
        inPlace: Bool,
        verbose: Bool
    ) async throws {
        let batchService = BatchOperationsService()
        let concurrency = max(1, min(16, batchConcurrency))
        
        // Convert file paths to URLs
        let fileURLs = files.map { URL(fileURLWithPath: $0) }
        
        // Determine language (use explicit language or detect from first file)
        let lang: String
        if let specifiedLanguage = language {
            lang = specifiedLanguage
        } else if let firstFile = fileURLs.first {
            let service = FormatterService()
            let ext = firstFile.pathExtension
            if let detected = service.detectLanguage(from: ext) {
                lang = detected
            } else {
                throw CLIError.unsupportedLanguage(language: ext.isEmpty ? "unknown" : ext)
            }
        } else {
            throw CLIError.invalidArgument(message: "At least one file must be provided for batch mode")
        }
        
        if verbose {
            printErr("📦 Batch formatting \(fileURLs.count) files with concurrency: \(concurrency)")
        }
        
        // Process batch
        let results = await batchService.processBatch(
            files: fileURLs,
            operation: .format(language: lang, inPlace: inPlace),
            maxConcurrency: concurrency
        )
        
        // Print results
        var successCount = 0
        var failureCount = 0
        
        for result in results {
            if result.success {
                successCount += 1
                if verbose {
                    printErr("✅ \(result.filePath)")
                }
            } else {
                failureCount += 1
                printErr("❌ \(result.filePath): \(result.error ?? "Unknown error")")
            }
        }
        
        if verbose {
            printErr("\n📊 Results: \(successCount) succeeded, \(failureCount) failed")
        }
        
        if failureCount > 0 {
            throw ExitCode(1)
        }
    }
}
