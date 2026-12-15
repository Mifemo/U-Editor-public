import Foundation
import LanguageKit

/// Handles LSP server discovery and configuration
actor ServerConfig {
    private let fileManager = FileManager.default
    private var serverCache: [String: String] = [:]
    
    /// Standard search paths for LSP servers
    private let searchPaths: [String] = [
        // User override directory
        "~/.ureditor/languageServers",
        // Homebrew paths
        "/usr/local/bin",
        "/opt/homebrew/bin",
        // System paths
        "/usr/bin",
        "/usr/local/opt/*/bin",
        // User local paths
        "~/.local/bin",
        "~/.npm/bin",
        "~/.cargo/bin",
        "~/.gem/ruby/*/bin",
        "~/.pyenv/shims",
        "~/.rbenv/shims",
    ]

    /// Alternative server commands for fallback
    private let serverAliases: [String: [String]] = [
        "typescript-language-server": ["typescript-language-server", "tsserver"],
        "pyright": ["pyright", "pylsp", "python-lsp-server"],
        "gopls": ["gopls", "go-langserver"],
        "rust-analyzer": ["rust-analyzer"],
        "clangd": ["clangd", "clang"],
        "sourcekit-lsp": ["sourcekit-lsp", "swift"],
        "java": ["java"],
        "OmniSharp": ["OmniSharp", "omnisharp"],
        "solargraph": ["solargraph"],
        "intelephense": ["intelephense"],
        "bash-language-server": ["bash-language-server"],
    ]

    /// Discover LSP server executable path
    func discoverServerExecutable(for language: LanguageInfo) -> String? {
        guard let serverCommand = language.serverCommand else {
            return nil
        }

        // Check cache first
        if let cached = serverCache[serverCommand] {
            return cached
        }

        // Check user override
        if let override = checkUserOverride(for: language) {
            serverCache[serverCommand] = override
            return override
        }

        // Try primary server command
        if let path = findExecutable(serverCommand) {
            serverCache[serverCommand] = path
            return path
        }

        // Try aliases
        if let aliases = serverAliases[serverCommand] {
            for alias in aliases {
                if let path = findExecutable(alias) {
                    serverCache[serverCommand] = path
                    return path
                }
            }
        }

        // Other executables the language's pack lists for the same server
        if let alternatives = LanguagePackStore.shared.pack(id: language.language)?.lsp?.alternatives {
            for alternative in alternatives {
                if let path = findExecutable(alternative) {
                    serverCache[serverCommand] = path
                    return path
                }
            }
        }

        // No server found
        return nil
    }

    /// Get launch configuration for a server
    func launchConfiguration(for language: LanguageInfo, serverPath: String) -> ServerLaunchConfig? {
        guard let serverCommand = language.serverCommand else {
            return nil
        }

        var args = language.serverArguments

        // Handle special cases with full paths
        if serverCommand.contains("java") && !args.isEmpty && args[0] == "/path/to/eclipse-jdt-ls.jar" {
            // Try to find eclipse-jdt-ls installation
            if let jdtPath = findExecutable("eclipse-jdt-ls") {
                args = ["-jar", jdtPath]
            }
        }

        return ServerLaunchConfig(
            command: serverPath,
            arguments: args,
            language: language.language,
            capabilities: defaultCapabilities(for: language)
        )
    }

    // MARK: - Private

    /// Expands `~` and shell wildcards (`*`) of a search path into existing directories, e.g.
    /// `/usr/local/opt/*/bin`. Patterns without wildcards are returned as they are.
    private static func expand(_ pattern: String) -> [String] {
        let expanded = (pattern as NSString).expandingTildeInPath
        guard expanded.contains("*") else { return [expanded] }
        var results = glob_t()
        defer { globfree(&results) }
        guard glob(expanded, 0, nil, &results) == 0 else { return [] }
        return (0..<Int(results.gl_pathc)).compactMap { index in
            results.gl_pathv[index].map { String(cString: $0) }
        }
    }

    /// Looks up a user supplied server path for `language` in `~/.u-editor/languageServers.json` (or the legacy
    /// `~/.ureditor/languageServers.json`): a JSON object mapping language id to executable path.
    private func checkUserOverride(for language: LanguageInfo) -> String? {
        let candidates = ["~/.u-editor/languageServers.json", "~/.ureditor/languageServers.json"]
            .map { ($0 as NSString).expandingTildeInPath }
        guard let expandedPath = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            return nil
        }

        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: expandedPath))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: String]
            if let overridePath = json?[language.language] {
                let expandedOverride = (overridePath as NSString).expandingTildeInPath
                if FileManager.default.fileExists(atPath: expandedOverride) {
                    return expandedOverride
                }
            }
        } catch {
            // Ignore config errors
        }

        return nil
    }

    /// Searches PATH and common install locations (Homebrew, Xcode toolchain) for `name`.
    private func findExecutable(_ name: String) -> String? {
        // Try direct path
        if FileManager.default.fileExists(atPath: name) && isExecutable(name) {
            return name
        }

        // Try in search paths
        for searchPath in searchPaths.flatMap(Self.expand) {
            let expandedPath = searchPath
            let fullPath = (expandedPath as NSString).appendingPathComponent(name)

            if FileManager.default.fileExists(atPath: fullPath) && isExecutable(fullPath) {
                return fullPath
            }
        }

        // Try using `which` command
        if let path = runProbe(executable: "/usr/bin/which", arguments: [name]) {
            return path
        }

        // sourcekit-lsp ships with Xcode but isn't on PATH by default —
        // `xcrun -f` resolves it.
        if name == "sourcekit-lsp",
           let path = runProbe(executable: "/usr/bin/xcrun", arguments: ["-f", "sourcekit-lsp"]),
           !path.isEmpty {
            return path
        }

        return nil
    }

    /// Runs a tiny discovery command such as `xcrun --find` and returns the trimmed path if it exists.
    private func runProbe(executable: String, arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let path = raw, !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
            return path
        } catch {
            return nil
        }
    }

    /// True if `path` is an existing regular file with the executable bit set.
    private func isExecutable(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    /// Client capabilities sent for this language.
    private func defaultCapabilities(for language: LanguageInfo) -> LSPClientCapabilities {
        LSPClientCapabilities()
    }
}

// MARK: - ServerLaunchConfig

/// Executable arguments and client capabilities needed to launch a server.
struct ServerLaunchConfig {
    let command: String
    let arguments: [String]
    let language: String
    let capabilities: LSPClientCapabilities
}
