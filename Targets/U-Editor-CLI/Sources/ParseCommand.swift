import ArgumentParser
import Foundation

/// Parse command for analyzing document structure
struct ParseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "parse",
        abstract: "Parse and analyze document structure",
        discussion: "Parses documents (Markdown, LaTeX, HTML) and generates AST in various formats: tree, json, or debug."
    )
    
    @Argument(help: "File to parse")
    var file: String
    
    @Option(name: .shortAndLong, help: "Output format: tree, json, or debug")
    var format: String?
    
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false
    
    mutating func run() throws {
        let service = DocumentService()
        let inputFile = file
        let globalFormat = CLIRuntime.context.formatName
        let outputFormat = format
            ?? (["tree", "json", "debug"].contains(globalFormat) ? globalFormat : (CLIRuntime.context.format == .json ? "json" : "tree"))
        let isVerbose = CLIRuntime.isVerbose(local: verbose)
        
        if isVerbose {
            print("📖 Parsing document...")
            print("   File: \(inputFile)")
            print("   Format: \(outputFormat)")
        }
        
        do {
            let result = try runSynchronously {
                try await service.parse(file: inputFile, outputFormat: outputFormat)
            }
            
            if isVerbose {
                print()
                print("✅ Parse successful")
                print("   Lines: \(result.stats.lines)")
                print("   Words: \(result.stats.words)")
                print("   Headings: \(result.stats.headings)")
                print("   Code blocks: \(result.stats.codeBlocks)")
                print()
            }
            
            let output = formatOutput(result, format: outputFormat)
            print(output)
            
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
    
    private func formatOutput(_ result: ParseResult, format: String) -> String {
        switch format.lowercased() {
        case "json":
            return formatJson(result)
        case "debug":
            return formatDebug(result)
        case "tree":
            return formatTree(result)
        default:
            return formatTree(result)
        }
    }
    
    private func formatJson(_ result: ParseResult) -> String {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(result.ast)
            if let json = String(data: data, encoding: .utf8) {
                return json
            }
        } catch {
            return "Error encoding JSON: \(error)"
        }
        return ""
    }
    
    private func formatTree(_ result: ParseResult) -> String {
        var output = ""
        output += "Document: \(result.format)\n"
        output += "Lines: \(result.stats.lines), Words: \(result.stats.words), Chars: \(result.stats.characters)\n"
        output += "\nAST:\n"
        output += formatNode(result.ast.root, indent: 0)
        return output
    }
    
    private func formatNode(_ node: ASTNode, indent: Int) -> String {
        let indentStr = String(repeating: "  ", count: indent)
        var output = "\(indentStr)- \(node.kind)"
        
        if let content = node.content {
            let preview = content.count > 50 ? String(content.prefix(50)) + "..." : content
            output += ": \"\(preview)\""
        }
        
        if let metadata = node.metadata, !metadata.isEmpty {
            let metaStr = metadata.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
            output += " [\(metaStr)]"
        }
        
        output += "\n"
        
        if let children = node.children {
            for child in children {
                output += formatNode(child, indent: indent + 1)
            }
        }
        
        return output
    }
    
    private func formatDebug(_ result: ParseResult) -> String {
        var output = ""
        output += "=== Debug Information ===\n"
        output += "File: \(result.filePath)\n"
        output += "Format: \(result.format)\n"
        output += "\n=== Statistics ===\n"
        output += "Lines: \(result.stats.lines)\n"
        output += "Words: \(result.stats.words)\n"
        output += "Characters: \(result.stats.characters)\n"
        output += "Headings: \(result.stats.headings)\n"
        output += "Code blocks: \(result.stats.codeBlocks)\n"
        output += "\n=== AST Structure ===\n"
        output += formatNodeDebug(result.ast.root, indent: 0)
        return output
    }
    
    private func formatNodeDebug(_ node: ASTNode, indent: Int) -> String {
        let indentStr = String(repeating: "  ", count: indent)
        var output = "\(indentStr)Node {\n"
        output += "\(indentStr)  kind: \(node.kind)\n"
        
        if let content = node.content {
            output += "\(indentStr)  content: \(content.count) chars\n"
        }
        
        if let metadata = node.metadata {
            output += "\(indentStr)  metadata: \(metadata.count) items\n"
            for (key, value) in metadata.sorted(by: { $0.key < $1.key }) {
                output += "\(indentStr)    \(key): \(value)\n"
            }
        }
        
        if let children = node.children {
            output += "\(indentStr)  children: \(children.count)\n"
            for child in children {
                output += formatNodeDebug(child, indent: indent + 2)
            }
        }
        
        output += "\(indentStr)}\n"
        return output
    }
    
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
}
