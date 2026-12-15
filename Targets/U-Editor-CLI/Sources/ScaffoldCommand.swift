import ArgumentParser
import Foundation

/// Scaffold command for generating projects and files from templates
struct ScaffoldCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "scaffold",
        abstract: "Generate projects or files from templates",
        discussion: """
        Creates new projects or files from predefined templates. Supports multiple languages \
        and project types including Swift packages, iOS/macOS apps, and CLI tools. \
        Use 'project' type to create a full project structure or 'file' type for individual files.
        """
    )
    
    // MARK: - Options
    
    @Option(name: .shortAndLong, help: "Type of scaffold: 'project' or 'file'")
    var type: String
    
    @Option(name: .shortAndLong, help: "Name for the project or file")
    var name: String
    
    @Option(name: .shortAndLong, help: "Programming language (swift, python, js, json, yaml, markdown)")
    var language: String = "swift"
    
    @Option(name: .shortAndLong, help: "Destination directory (default: current directory)")
    var dest: String = "."
    
    @Option(name: .long, help: "Name of custom template to use")
    var customTemplate: String?
    
    @Option(name: .long, help: "Override templates directory path (default: ~/.u-editor/templates)")
    var templatesDir: String?
    
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false
    
    // MARK: - Command Implementation
    
    mutating func run() throws {
        do {
            try validateOptions()
            
            let service = ScaffoldService()
            let scaffoldType = type
            let scaffoldName = name
            let scaffoldLanguage = language
            let scaffoldDest = dest
            let isVerbose = CLIRuntime.isVerbose(local: verbose)
            let customTemplateName = customTemplate
            let templatesDirPath = templatesDir
            
            if isVerbose {
                print("🏗️  Starting scaffold operation...")
                print("   Type: \(scaffoldType)")
                print("   Name: \(scaffoldName)")
                print("   Language: \(scaffoldLanguage)")
                print("   Destination: \(scaffoldDest)")
                if let customTemplateName = customTemplateName {
                    print("   Custom Template: \(customTemplateName)")
                }
                if let templatesDirPath = templatesDirPath {
                    print("   Templates Directory: \(templatesDirPath)")
                }
                print()
            }
            
            // Load custom templates if specified
            if customTemplateName != nil || templatesDirPath != nil {
                let templateManager = TemplateManager()
                let templates = templateManager.loadProjectTemplates(from: templatesDirPath)
                
                if isVerbose {
                    print("📦 Loaded \(templates.count) custom project templates")
                }
            }
            
            let result = try runSynchronously {
                try await service.scaffold(
                    type: scaffoldType,
                    name: scaffoldName,
                    language: scaffoldLanguage,
                    dest: scaffoldDest
                )
            }
            
            printSuccessMessage(result, verbose: isVerbose)
            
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
    
    // MARK: - Private Methods
    
    private func validateOptions() throws {
        let validTypes = ["project", "file"]
        guard validTypes.contains(type.lowercased()) else {
            throw CLIError.invalidArgument(message: "Type must be 'project' or 'file', got '\(type)'")
        }
        
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw CLIError.invalidArgument(message: "Name cannot be empty")
        }
        
        let supportedLanguages = ["swift", "python", "js", "javascript", "json", "yaml", "yml", "markdown", "md"]
        let normalizedLanguage = language.lowercased()
        guard supportedLanguages.contains(normalizedLanguage) else {
            throw CLIError.unsupportedLanguage(language: language)
        }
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
    
    private func printSuccessMessage(_ result: ScaffoldResult, verbose: Bool) {
        print("\n✅ Scaffold completed successfully!")
        print("\n📂 Details:")
        print("   Type: \(result.type)")
        print("   Name: \(result.name)")
        print("   Language: \(result.language)")
        print("   Location: \(result.directory)")
        
        print("\n📄 Created files (\(result.filesCreated.count)):")
        for file in result.filesCreated {
            let fileName = (file as NSString).lastPathComponent
            print("   • \(fileName)")
        }
        
        if verbose {
            print("\nFull paths:")
            for file in result.filesCreated {
                print("   \(file)")
            }
        }
        
        print("\n🚀 Next steps:")
        if result.type == "project" {
            print("   cd \(result.directory)")
            if result.language.lowercased() == "swift" {
                print("   swift build")
                print("   swift run")
            }
        }
    }
}
