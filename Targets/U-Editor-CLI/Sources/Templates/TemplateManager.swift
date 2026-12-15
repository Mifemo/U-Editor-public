import Foundation

/// Manages loading and validating custom and built-in templates
struct TemplateManager {
    private let fileManager = FileManager.default
    private let decoder = JSONDecoder()
    
    /// Default template directory path
    private static let defaultTemplatesDir = "~/.u-editor/templates"
    
    /// Load project templates from the templates directory
    /// - Parameter templatesDir: Override templates directory path
    /// - Returns: Array of validated project templates
    func loadProjectTemplates(from templatesDir: String? = nil) -> [ProjectTemplate] {
        let basePath = (templatesDir ?? Self.defaultTemplatesDir).expandingTildeInPath
        let projectsPath = basePath + "/projects"
        
        guard fileManager.fileExists(atPath: projectsPath) else {
            return []
        }
        
        var templates: [ProjectTemplate] = []
        
        do {
            let files = try fileManager.contentsOfDirectory(atPath: projectsPath)
            for file in files where file.hasSuffix(".json") {
                let filePath = projectsPath + "/" + file
                if let template = loadProjectTemplate(from: filePath) {
                    templates.append(template)
                }
            }
        } catch {
            fputs("⚠️  Warning: Could not read project templates directory: \(error.localizedDescription)\n", stderr)
        }
        
        return templates
    }
    
    /// Load file templates from the templates directory
    /// - Parameter templatesDir: Override templates directory path
    /// - Returns: Array of validated file templates
    func loadFileTemplates(from templatesDir: String? = nil) -> [FileTemplate] {
        let basePath = (templatesDir ?? Self.defaultTemplatesDir).expandingTildeInPath
        let filesPath = basePath + "/files"
        
        guard fileManager.fileExists(atPath: filesPath) else {
            return []
        }
        
        var templates: [FileTemplate] = []
        
        do {
            let files = try fileManager.contentsOfDirectory(atPath: filesPath)
            for file in files where file.hasSuffix(".template") {
                let filePath = filesPath + "/" + file
                if let template = loadFileTemplate(from: filePath, fileName: file) {
                    templates.append(template)
                }
            }
        } catch {
            fputs("⚠️  Warning: Could not read file templates directory: \(error.localizedDescription)\n", stderr)
        }
        
        return templates
    }
    
    /// Load and validate a project template from a JSON file
    private func loadProjectTemplate(from path: String) -> ProjectTemplate? {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let template = try decoder.decode(ProjectTemplate.self, from: data)
            return template
        } catch {
            fputs("⚠️  Warning: Invalid project template at \(path): \(error.localizedDescription)\n", stderr)
            return nil
        }
    }
    
    /// Load and validate a file template from a text file
    private func loadFileTemplate(from path: String, fileName: String) -> FileTemplate? {
        do {
            let content = try String(contentsOfFile: path, encoding: .utf8)
            
            // Extract extension and language from filename
            // Format: name-language.extension.template
            // Example: swift-class.swift.template
            let components = fileName.replacingOccurrences(of: ".template", with: "").split(separator: ".")
            guard components.count >= 2 else {
                fputs("⚠️  Warning: Invalid file template name format: \(fileName)\n", stderr)
                return nil
            }
            
            let fileExtension = String(components.last ?? "")
            let language = String(components.dropLast().last ?? "")
            let name = String(components.dropLast(2).joined(separator: "-"))
            
            return FileTemplate(
                name: name,
                language: language,
                fileExtension: fileExtension,
                content: content
            )
        } catch {
            fputs("⚠️  Warning: Could not read file template at \(path): \(error.localizedDescription)\n", stderr)
            return nil
        }
    }
    
    /// Validate if a template file exists and is readable
    /// - Parameter path: Path to the template file
    /// - Returns: True if template is valid
    func validateTemplate(path: URL) -> Bool {
        let fileManager = FileManager.default
        
        guard fileManager.fileExists(atPath: path.path) else {
            return false
        }
        
        guard fileManager.isReadableFile(atPath: path.path) else {
            return false
        }
        
        if path.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: path)
                _ = try JSONSerialization.jsonObject(with: data)
                return true
            } catch {
                return false
            }
        } else if path.pathExtension == "template" || path.pathExtension == "swift" || path.pathExtension == "md" {
            return true
        }
        
        return false
    }
}

// MARK: - String Extension

/// Tilde expansion helper for template directory paths.
extension String {
    /// Expand tilde (~) in file paths to home directory
    var expandingTildeInPath: String {
        if self.hasPrefix("~") {
            return NSString(string: self).expandingTildeInPath
        }
        return self
    }
}
