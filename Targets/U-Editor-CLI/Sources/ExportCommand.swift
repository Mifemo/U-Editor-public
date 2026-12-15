import ArgumentParser
import Foundation

/// Export command for document conversion
struct ExportCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "export",
        abstract: "Export documents to other formats",
        discussion: "Converts documents between supported formats (Markdown, HTML, LaTeX, RTF, TXT, PDF)."
    )
    
    @Argument(help: "Source file(s) to export")
    var sources: [String] = []

    @Option(name: .long, help: "Source file(s) to export. Repeat for multiple files.")
    var input: [String] = []
    
    @Option(name: .shortAndLong, help: "Output file path (default: stdout for single file, auto-named for batch)")
    var output: String?
    
    @Option(name: .shortAndLong, help: "Target format: html, pdf, latex, markdown, rtf, txt")
    var to: String
    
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
        let service = DocumentService()
        let isVerbose = CLIRuntime.isVerbose(local: verbose)
        let targetFormat = to
        
        if !sources.isEmpty && !input.isEmpty {
            throw CLIError.invalidArgument(
                message: "Use either positional sources or --input, not both in the same command."
            )
        }
        
        let allSources = sources.isEmpty ? input : sources
        
        if enableBatch || CLIRuntime.context.enableBatch || allSources.count > 1 {
            guard allSources.count > 1 else {
                throw CLIError.invalidArgument(
                    message: "Batch mode requires at least two source files."
                )
            }
            try await runBatchExport(
                sources: allSources,
                targetFormat: targetFormat,
                verbose: isVerbose
            )
            return
        }
        
        // Single file mode
        guard let inputSource = allSources.first else {
            throw CLIError.invalidArgument(message: "At least one source file must be provided")
        }
        
        let outputDest = output
        
        if isVerbose {
            print("📤 Exporting document...")
            print("   Input: \(inputSource)")
            if let output = outputDest {
                print("   Output: \(output)")
            } else {
                print("   Output: stdout")
            }
            print("   Format: \(targetFormat)")
        }
        
        do {
            let result = try await service.export(inputPath: inputSource, outputPath: outputDest, toFormat: targetFormat)
            
            if isVerbose {
                let durationStr = String(format: "%.3f", result.duration)
                let inputMB = Double(result.bytesRead) / (1024 * 1024)
                let outputMB = Double(result.bytesWritten) / (1024 * 1024)
                
                print()
                print("✅ Export successful")
                print("   From: \(result.inputFormat) (\(String(format: "%.2f", inputMB))MB)")
                print("   To: \(result.outputFormat) (\(String(format: "%.2f", outputMB))MB)")
                print("   Duration: \(durationStr)s")
            } else if outputDest != nil && !CLIRuntime.context.quiet {
                print("✅ Exported to \(outputDest!)")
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
    
    /// Exports several files concurrently via `BatchOperationsService`; prints per-file results to stderr
    /// and exits with status 1 if any file failed.
    private mutating func runBatchExport(
        sources: [String],
        targetFormat: String,
        verbose: Bool
    ) async throws {
        let batchService = BatchOperationsService()
        let concurrency = max(1, min(16, batchConcurrency == 4 ? CLIRuntime.context.batchConcurrency : batchConcurrency))
        
        // Convert file paths to URLs
        let sourceURLs = sources.map { URL(fileURLWithPath: $0) }
        
        if verbose {
            printErr("📦 Batch exporting \(sourceURLs.count) files with concurrency: \(concurrency)")
        }
        
        // Process batch
        let results = await batchService.processBatch(
            files: sourceURLs,
            operation: .export(sourceFormat: "auto", targetFormat: targetFormat),
            maxConcurrency: concurrency
        )
        
        // Print results
        var successCount = 0
        var failureCount = 0
        
        for result in results {
            if result.success {
                successCount += 1
                if verbose {
                    printErr("✅ \(result.filePath) → \(result.outputPath ?? "output")")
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
