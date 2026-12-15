import Foundation

/// Actor-based service for thread-safe concurrent batch operations
actor BatchOperationsService {
    private let documentService = DocumentService()
    
    /// Progress callback for batch operations
    var onProgress: ((BatchProgress) -> Void)?
    
    /// Process a batch of files with concurrent operations
    /// - Parameters:
    ///   - files: Array of file URLs to process
    ///   - operation: The batch operation to perform
    ///   - maxConcurrency: Maximum number of concurrent operations (default: 4, range: 1-16)
    /// - Returns: Array of ProcessResult objects, one per file
    func processBatch(
        files: [URL],
        operation: BatchOperation,
        maxConcurrency: Int = 4
    ) async -> [ProcessResult] {
        let concurrency = max(1, min(16, maxConcurrency))
        let totalCount = files.count
        guard !files.isEmpty else { return [] }

        return await withTaskGroup(of: (Int, ProcessResult).self) { group in
            var nextIndex = 0
            var completed = 0
            var orderedResults = Array<ProcessResult?>(repeating: nil, count: files.count)

            let initialTasks = min(concurrency, files.count)
            for _ in 0..<initialTasks {
                let index = nextIndex
                let file = files[index]
                group.addTask {
                    let result = await self.processFile(file, operation: operation)
                    return (index, result)
                }
                nextIndex += 1
            }

            while let (index, result) = await group.next() {
                orderedResults[index] = result
                completed += 1

                await self.updateProgress(
                    filesProcessed: completed,
                    totalFiles: totalCount,
                    currentFile: files[index].lastPathComponent
                )

                if nextIndex < files.count {
                    let newIndex = nextIndex
                    let file = files[newIndex]
                    group.addTask {
                        let result = await self.processFile(file, operation: operation)
                        return (newIndex, result)
                    }
                    nextIndex += 1
                }
            }

            return orderedResults.compactMap { $0 }
        }
    }
    
    /// Process a single file with the specified operation
    ///
    /// `nonisolated` on purpose: if the per-file work were actor-isolated, all tasks of the task group would
    /// queue up on this actor and the "concurrent" batch would effectively run one file at a time.
    private nonisolated func processFile(_ file: URL, operation: BatchOperation) async -> ProcessResult {
        do {
            let content = try String(contentsOf: file, encoding: .utf8)
            
            switch operation {
            case .format(let language, let inPlace):
                return await processFormatOperation(
                    file: file,
                    content: content,
                    language: language,
                    inPlace: inPlace
                )
            case .export(let sourceFormat, let targetFormat):
                return await processExportOperation(
                    file: file,
                    sourceFormat: sourceFormat,
                    targetFormat: targetFormat
                )
            }
        } catch {
            return ProcessResult(
                filePath: file.path,
                success: false,
                error: error.localizedDescription,
                outputPath: nil
            )
        }
    }
    
    /// Process format operation on a single file
    private nonisolated func processFormatOperation(
        file: URL,
        content: String,
        language: String,
        inPlace: Bool
    ) async -> ProcessResult {
        do {
            let result = try await FormatterService.configured(forFile: file.path).format(
                content: content,
                language: language,
                check: false
            )
            
            if inPlace {
                try result.formatted.write(to: file, atomically: true, encoding: .utf8)
            }
            
            return ProcessResult(
                filePath: file.path,
                success: true,
                error: nil,
                outputPath: inPlace ? file.path : nil
            )
        } catch {
            return ProcessResult(
                filePath: file.path,
                success: false,
                error: error.localizedDescription,
                outputPath: nil
            )
        }
    }
    
    /// Process export operation on a single file
    private nonisolated func processExportOperation(
        file: URL,
        sourceFormat: String,
        targetFormat: String
    ) async -> ProcessResult {
        do {
            // File extension for the target format (`latex` -> `.tex`, `markdown` -> `.md`, ...).
            let extensions = ["latex": "tex", "markdown": "md", "htm": "html", "text": "txt"]
            let fileExtension = extensions[targetFormat.lowercased()] ?? targetFormat.lowercased()
            let outputPath = file.deletingPathExtension().appendingPathExtension(fileExtension).path
            guard outputPath != file.path else {
                throw CLIError.invalidArgument(message: "Output would overwrite the input file \(file.lastPathComponent)")
            }
            
            let result = try await documentService.export(
                inputPath: file.path,
                outputPath: outputPath,
                toFormat: targetFormat
            )
            
            return ProcessResult(
                filePath: file.path,
                success: true,
                error: nil,
                outputPath: result.outputPath
            )
        } catch {
            return ProcessResult(
                filePath: file.path,
                success: false,
                error: error.localizedDescription,
                outputPath: nil
            )
        }
    }
    
    /// Update progress with thread-safe callback
    private func updateProgress(
        filesProcessed: Int,
        totalFiles: Int,
        currentFile: String
    ) async {
        let percentage = totalFiles > 0 ? Double(filesProcessed) / Double(totalFiles) * 100 : 0
        let progress = BatchProgress(
            filesProcessed: filesProcessed,
            totalFiles: totalFiles,
            currentFile: currentFile,
            percentage: percentage
        )
        
        let callback = onProgress
        await MainActor.run {
            callback?(progress)
        }
    }
}
