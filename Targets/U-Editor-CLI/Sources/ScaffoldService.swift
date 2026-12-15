import Foundation

// MARK: - Scaffold Service

/// Creates new projects and files from built-in templates (currently a Swift package project plus single files in Swift, Python, JS, JSON, YAML and Markdown). Names are validated so they cannot escape the destination directory; existing files are never overwritten.
struct ScaffoldService: Sendable {
    
    // MARK: - Public Methods
    
    func scaffold(
        type: String,
        name: String,
        language: String,
        dest: String
    ) async throws -> ScaffoldResult {
        // The name becomes a directory/file name and is interpolated into generated sources, so only plain
        // identifiers are accepted (no path separators, `..`, quotes or spaces).
        guard name.range(of: "^[A-Za-z0-9_][A-Za-z0-9_.-]*$", options: .regularExpression) != nil, !name.contains("..") else {
            throw CLIError.invalidArgument(
                message: "Invalid name '\(name)'. Use letters, digits, '_', '-' and '.', starting with a letter, digit or '_'."
            )
        }
        
        let resolvedDest = expandPath(dest)
        
        switch type.lowercased() {
        case "project":
            let filesCreated = try createProjectTemplate(name, language, resolvedDest)
            return ScaffoldResult(
                type: "project",
                name: name,
                language: language,
                filesCreated: filesCreated,
                directory: "\(resolvedDest)/\(name)"
            )
        case "file":
            let filePath = try createFileTemplate(name, language, resolvedDest)
            return ScaffoldResult(
                type: "file",
                name: name,
                language: language,
                filesCreated: [filePath],
                directory: resolvedDest
            )
        default:
            throw CLIError.invalidArgument(message: "Unknown scaffold type: '\(type)'. Use 'project' or 'file'.")
        }
    }
    
    // MARK: - Private Methods
    
    private func createProjectTemplate(
        _ name: String,
        _ language: String,
        _ dest: String
    ) throws -> [String] {
        try validateDestination(dest)
        
        let projectDir = "\(dest)/\(name)"
        let camelCaseName = toCamelCase(name)
        let author = try getGitAuthor()
        let date = ISO8601DateFormatter().string(from: Date())
        
        var filesCreated: [String] = []
        
        switch language.lowercased() {
        case "swift":
            filesCreated = try createSwiftProject(
                projectDir: projectDir,
                name: name,
                camelCaseName: camelCaseName,
                author: author,
                date: date
            )
        default:
            throw CLIError.unsupportedLanguage(language: language)
        }
        
        return filesCreated
    }
    
    private func createFileTemplate(
        _ name: String,
        _ language: String,
        _ dest: String
    ) throws -> String {
        try validateDestination(dest)
        
        let fileName = fileName(name, for: language)
        let filePath = "\(dest)/\(fileName)"
        
        if FileManager.default.fileExists(atPath: filePath) {
            throw CLIError.fileAccessDenied(path: filePath)
        }
        
        let camelCaseName = toCamelCase(name)
        let author = try getGitAuthor()
        let date = ISO8601DateFormatter().string(from: Date())
        
        let content = templateContent(
            for: language,
            name: camelCaseName,
            author: author,
            date: date
        )
        
        try writeFile(filePath, content)
        return filePath
    }
    
    private func createSwiftProject(
        projectDir: String,
        name: String,
        camelCaseName: String,
        author: String,
        date: String
    ) throws -> [String] {
        var filesCreated: [String] = []
        
        try createDirectories([
            projectDir,
            "\(projectDir)/Sources",
            "\(projectDir)/Tests"
        ])
        
        let packageSwiftPath = "\(projectDir)/Package.swift"
        let packageContent = swiftPackageTemplate(
            name: name,
            author: author,
            date: date
        )
        try writeFile(packageSwiftPath, packageContent)
        filesCreated.append(packageSwiftPath)
        
        let mainSwiftPath = "\(projectDir)/Sources/main.swift"
        let mainContent = swiftMainTemplate(
            name: camelCaseName,
            author: author,
            date: date
        )
        try writeFile(mainSwiftPath, mainContent)
        filesCreated.append(mainSwiftPath)
        
        let readmePath = "\(projectDir)/README.md"
        let readmeContent = readmeTemplate(
            name: name,
            author: author,
            date: date
        )
        try writeFile(readmePath, readmeContent)
        filesCreated.append(readmePath)
        
        let gitignorePath = "\(projectDir)/.gitignore"
        let gitignoreContent = gitignoreTemplate()
        try writeFile(gitignorePath, gitignoreContent)
        filesCreated.append(gitignorePath)
        
        return filesCreated
    }
    
    // MARK: - File Operations
    
    private func createDirectories(_ paths: [String]) throws {
        for path in paths {
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) {
                do {
                    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
                } catch {
                    throw CLIError.scaffoldError(message: "Failed to create directory '\(path)': \(error.localizedDescription)")
                }
            } else if !isDirectory.boolValue {
                throw CLIError.fileAccessDenied(path: path)
            }
        }
    }
    
    private func writeFile(_ path: String, _ content: String) throws {
        if FileManager.default.fileExists(atPath: path) {
            throw CLIError.fileAccessDenied(path: path)
        }
        
        do {
            try content.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            throw CLIError.scaffoldError(message: "Failed to write file '\(path)': \(error.localizedDescription)")
        }
    }
    
    private func validateDestination(_ dest: String) throws {
        let resolvedDest = expandPath(dest)
        
        var isDirectory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: resolvedDest, isDirectory: &isDirectory) {
            do {
                try FileManager.default.createDirectory(atPath: resolvedDest, withIntermediateDirectories: true)
            } catch {
                throw CLIError.fileAccessDenied(path: dest)
            }
        } else if !isDirectory.boolValue {
            throw CLIError.fileAccessDenied(path: dest)
        }
    }
    
    // MARK: - Utility Methods
    
    private func expandPath(_ path: String) -> String {
        if path.hasPrefix("~") {
            return NSHomeDirectory() + String(path.dropFirst())
        }
        if path.hasPrefix(".") {
            return FileManager.default.currentDirectoryPath + "/" + String(path.dropFirst())
        }
        return path
    }
    
    private func toCamelCase(_ string: String) -> String {
        let components = string.split(separator: "-").map(String.init)
        return components.enumerated().map { index, component in
            if index == 0 {
                return component.lowercased()
            }
            return component.prefix(1).uppercased() + component.dropFirst()
        }.joined()
    }
    
    private func toTitleCase(_ string: String) -> String {
        let components = string.split(separator: "-").map(String.init)
        return components.map { component in
            component.prefix(1).uppercased() + component.dropFirst()
        }.joined()
    }
    
    private func fileName(_ name: String, for language: String) -> String {
        let baseName = name.contains(".") ? name : name + languageExtension(language)
        return baseName
    }
    
    private func languageExtension(_ language: String) -> String {
        switch language.lowercased() {
        case "swift":
            return ".swift"
        case "python":
            return ".py"
        case "js", "javascript":
            return ".js"
        case "json":
            return ".json"
        case "yaml", "yml":
            return ".yaml"
        case "markdown", "md":
            return ".md"
        default:
            return ""
        }
    }
    
    private func getGitAuthor() throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "config", "user.name"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return output.isEmpty ? "Unknown Author" : output
            }
            return "Unknown Author"
        } catch {
            return "Unknown Author"
        }
    }
    
    private func templateContent(
        for language: String,
        name: String,
        author: String,
        date: String
    ) -> String {
        switch language.lowercased() {
        case "swift":
            return swiftFileTemplate(name: name, author: author, date: date)
        case "python":
            return pythonFileTemplate(name: name, author: author, date: date)
        case "js", "javascript":
            return jsFileTemplate(name: name, author: author, date: date)
        case "json":
            return jsonFileTemplate(name: name, author: author, date: date)
        case "yaml", "yml":
            return yamlFileTemplate(name: name, author: author, date: date)
        case "markdown", "md":
            return markdownFileTemplate(name: name, author: author, date: date)
        default:
            return ""
        }
    }
    
    // MARK: - Template Definitions
    
    private func swiftPackageTemplate(name: String, author: String, date: String) -> String {
        """
        // swift-tools-version: 5.9
        import PackageDescription
        
        let package = Package(
            name: "\(name)",
            platforms: [
                .macOS(.v13),
                .iOS(.v13),
            ],
            targets: [
                .executableTarget(
                    name: "\(name)",
                    dependencies: [],
                    path: "Sources"
                ),
                .testTarget(
                    name: "\(name)Tests",
                    dependencies: [],
                    path: "Tests"
                ),
            ]
        )
        """
    }
    
    private func swiftMainTemplate(name: String, author: String, date: String) -> String {
        """
        /// Created by \(author) on \(date)
        
        import Foundation
        
        struct \(toTitleCase(name)) {
            static func main() {
                print("Hello from \(name)")
            }
        }
        
        \(toTitleCase(name)).main()
        """
    }
    
    private func swiftFileTemplate(name: String, author: String, date: String) -> String {
        """
        /// \(toTitleCase(name))
        /// Created by \(author) on \(date)
        
        import Foundation
        
        class \(toTitleCase(name)) {
            // TODO: Implement functionality
        }
        """
    }
    
    private func pythonFileTemplate(name: String, author: String, date: String) -> String {
        let title = toTitleCase(name)
        return """
        \"\"\"
        \(title)
        
        Created by \(author) on \(date)
        \"\"\"
        
        def main():
            \"\"\"Main entry point\"\"\"
            print(f"Hello from \(name)")
        
        
        if __name__ == "__main__":
            main()
        """
    }
    
    private func jsFileTemplate(name: String, author: String, date: String) -> String {
        """
        /**
         * \(toTitleCase(name))
         * Created by \(author) on \(date)
         */
        
        class \(toTitleCase(name)) {
            constructor() {
                // Initialize
            }
            
            main() {
                console.log('Hello from \(name)');
            }
        }
        
        export default \(toTitleCase(name));
        """
    }
    
    private func jsonFileTemplate(name: String, author: String, date: String) -> String {
        """
        {
          "name": "\(name)",
          "version": "1.0.0",
          "description": "Description for \(name)",
          "author": "\(author)",
          "created": "\(date)"
        }
        """
    }
    
    private func yamlFileTemplate(name: String, author: String, date: String) -> String {
        """
        name: \(name)
        version: 1.0.0
        description: Description for \(name)
        author: \(author)
        created: \(date)
        """
    }
    
    private func markdownFileTemplate(name: String, author: String, date: String) -> String {
        """
        # \(toTitleCase(name))
        
        Created by \(author) on \(date)
        
        ## Description
        
        Add description here.
        
        ## Usage
        
        ```
        // Usage example
        ```
        
        ## License
        
        All rights reserved.
        """
    }
    
    private func readmeTemplate(name: String, author: String, date: String) -> String {
        """
        # \(toTitleCase(name))
        
        > A Swift project generated with U-Editor CLI
        
        Created by \(author) on \(date)
        
        ## Overview
        
        Add project description here.
        
        ## Building
        
        ```bash
        swift build
        ```
        
        ## Running
        
        ```bash
        swift run
        ```
        
        ## Testing
        
        ```bash
        swift test
        ```
        
        ## License
        
        All rights reserved.
        """
    }
    
    private func gitignoreTemplate() -> String {
        """
        .build/
        .swiftpm/
        *.xcodeproj/
        .DS_Store
        *.swp
        *~
        .idea/
        .vscode/
        """
    }
}
