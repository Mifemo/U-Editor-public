import Foundation

/// Finds and runs external command-line tools (zip, unzip, soffice…). A missing tool gives an install hint.
public enum ExternalTool {
    /// Folders searched after PATH (GUI apps get a minimal PATH).
    public static let extraDirectories = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/opt/local/bin"]

    /// Absolute path of `name`, or nil.
    public static func find(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let dirs = path.split(separator: ":").map(String.init) + extraDirectories
        for dir in dirs where !dir.isEmpty {
            let candidate = dir.hasSuffix("/") ? dir + name : dir + "/" + name
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory), !isDirectory.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Short install hint for a tool.
    public static func installHint(_ name: String) -> String {
        #if os(macOS)
        return "Install it with: brew install \(name)"
        #else
        return "Install it with your package manager, for example: sudo apt install \(name)"
        #endif
    }

    /// Runs `name` and returns its standard output. Throws `toolMissing` / `toolFailed`.
    public static func run(_ name: String, arguments: [String], currentDirectory: URL? = nil) throws -> Data {
        guard let path = find(name) else {
            throw FormatError.toolMissing(tool: name, hint: installHint(name))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            throw FormatError.toolFailed(tool: name, status: -1)
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw FormatError.toolFailed(tool: name, status: process.terminationStatus)
        }
        return output
    }
}
