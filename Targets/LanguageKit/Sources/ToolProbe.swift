import Foundation

/// Finds external tools (language servers, formatters, debuggers…) on PATH and in the folders where package
/// managers install them. Apps started from the Finder or a desktop launcher get a minimal PATH, so the common
/// extra folders are searched too. Found paths are cached; a missing tool is looked up again each time, so a tool
/// installed while the app runs is noticed.
public final class ToolProbe: @unchecked Sendable {
    /// Folders searched after PATH.
    public static var defaultExtraDirectories: [String] {
        let home = NSHomeDirectory()
        return [
            "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/opt/local/bin",
            home + "/.cargo/bin", home + "/go/bin", home + "/.local/bin", home + "/.npm-global/bin",
        ]
    }

    /// A shared probe with the default folders.
    public static let shared = ToolProbe()

    private let extraDirectories: [String]
    private let pathOverride: String?
    private let lock = NSLock()
    private var found: [String: String] = [:]

    /// `pathOverride` replaces the PATH of the environment (for tests).
    public init(extraDirectories: [String] = ToolProbe.defaultExtraDirectories, pathOverride: String? = nil) {
        self.extraDirectories = extraDirectories
        self.pathOverride = pathOverride
    }

    /// The absolute path of the executable `name`, or nil when it is not installed. A name with a `/` is checked as
    /// a path (`~` allowed).
    public func find(_ name: String) -> String? {
        guard !name.isEmpty else { return nil }
        lock.lock()
        let cached = found[name]
        lock.unlock()
        if let cached, ToolProbe.isExecutableFile(cached) { return cached }

        let result = search(name)
        lock.lock()
        found[name] = result
        lock.unlock()
        return result
    }

    /// True when `name` is installed.
    public func isInstalled(_ name: String) -> Bool {
        find(name) != nil
    }

    /// The first of `names` that is installed, with its path.
    public func firstInstalled(of names: [String]) -> (name: String, path: String)? {
        for name in names {
            if let path = find(name) { return (name, path) }
        }
        return nil
    }

    /// Forgets all found paths.
    public func clearCache() {
        lock.lock()
        found.removeAll()
        lock.unlock()
    }

    /// The directories searched, in order and without duplicates.
    public var searchDirectories: [String] {
        let path = pathOverride ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
        var seen = Set<String>()
        var result: [String] = []
        for directory in path.split(separator: ":").map(String.init) + extraDirectories where !directory.isEmpty {
            if seen.insert(directory).inserted { result.append(directory) }
        }
        return result
    }

    private func search(_ name: String) -> String? {
        if name.contains("/") {
            let expanded = name.hasPrefix("~") ? NSHomeDirectory() + String(name.dropFirst()) : name
            return ToolProbe.isExecutableFile(expanded) ? expanded : nil
        }
        for directory in searchDirectories {
            let candidate = directory.hasSuffix("/") ? directory + name : directory + "/" + name
            if ToolProbe.isExecutableFile(candidate) { return candidate }
        }
        return nil
    }

    private static func isExecutableFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    /// The text to show when a tool is missing: its install command for this platform, or a generic hint.
    public static func installHint(tool: String, install: LanguagePack.Install?) -> String {
        if let command = install?.current, !command.isEmpty {
            return "\(tool) is not installed. Install it with: \(command)"
        }
        return "\(tool) is not installed."
    }
}
