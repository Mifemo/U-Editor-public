import Foundation

/// Manages lifecycle and registry of LSP servers
actor LSPServerManager {
    private var servers: [String: LSPClient] = [:]
    private var initTasks: [String: Task<LSPClient, Error>] = [:]
    private let serverConfig: ServerConfig
    private let rootPath: String

    /// Creates a manager for one project root.
    init(rootPath: String = FileManager.default.currentDirectoryPath) {
        self.rootPath = rootPath
        self.serverConfig = ServerConfig()
    }

    /// Get or initialize LSP server for a language
    func serverForLanguage(_ language: String) async throws -> LSPClient {
        // Check if already initialized
        if let server = servers[language] {
            return server
        }

        // Check if initialization is in progress
        if let initTask = initTasks[language] {
            return try await initTask.value
        }

        // Start initialization
        let initTask = Task {
            try await initializeServer(for: language)
        }
        initTasks[language] = initTask

        do {
            let server = try await initTask.value
            initTasks.removeValue(forKey: language)
            return server
        } catch {
            initTasks.removeValue(forKey: language)
            throw error
        }
    }

    /// Get server if already initialized
    func serverForLanguageIfInitialized(_ language: String) -> LSPClient? {
        servers[language]
    }

    /// Shutdown all servers
    func shutdownAll() async {
        for (_, server) in servers {
            try? await server.shutdown()
        }
        servers.removeAll()
        initTasks.removeAll()
    }

    /// Shutdown specific language server
    func shutdownServer(for language: String) async {
        if let server = servers.removeValue(forKey: language) {
            try? await server.shutdown()
        }
        initTasks.removeValue(forKey: language)
    }

    /// Check if server is running for language
    func isServerRunning(for language: String) -> Bool {
        servers[language] != nil
    }

    // MARK: - Private

    /// Finds the language entry and server executable, starts the server, runs the `initialize` handshake and caches the client.
    private func initializeServer(for language: String) async throws -> LSPClient {
        // Get language info
        guard let langInfo = LanguageRegistry.findLanguage(language) else {
            throw LSPServerError.unknownLanguage(language)
        }

        guard langInfo.isSupported else {
            throw LSPServerError.languageNotSupported(language)
        }

        // Discover server executable
        guard let serverPath = await serverConfig.discoverServerExecutable(for: langInfo) else {
            throw LSPServerError.serverNotFound(langInfo.serverName ?? "unknown")
        }

        // Create client
        let client = LSPClient(serverName: langInfo.serverName ?? "unknown", language: language)

        // Get launch configuration
        guard let launchConfig = await serverConfig.launchConfiguration(for: langInfo, serverPath: serverPath) else {
            throw LSPServerError.invalidConfiguration
        }

        // Initialize
        let initParams = LSPInitializeRequest(
            processId: Int(ProcessInfo.processInfo.processIdentifier),
            rootPath: rootPath,
            rootUri: URL(fileURLWithPath: rootPath).absoluteString,
            initializationOptions: nil,
            capabilities: launchConfig.capabilities,
            trace: "off",
            workspaceFolders: [
                LSPWorkspaceFolder(
                    uri: URL(fileURLWithPath: rootPath).absoluteString,
                    name: (rootPath as NSString).lastPathComponent
                )
            ]
        )

        try await client.initialize(
            serverPath: serverPath,
            arguments: launchConfig.arguments,
            initParams: initParams
        )

        // Cache and return
        servers[language] = client
        return client
    }
}

// MARK: - LSPServerError

/// Reasons why a language server could not be started.
enum LSPServerError: LocalizedError, Sendable {
    case unknownLanguage(String)
    case languageNotSupported(String)
    case serverNotFound(String)
    case invalidConfiguration
    case initializationFailed(String)

    var errorDescription: String? {
        switch self {
        case let .unknownLanguage(lang):
            return "Unknown language: \(lang)"
        case let .languageNotSupported(lang):
            return "Language not supported: \(lang)"
        case let .serverNotFound(server):
            return "LSP server not found: \(server)"
        case .invalidConfiguration:
            return "Invalid server configuration"
        case let .initializationFailed(msg):
            return "Server initialization failed: \(msg)"
        }
    }
}

// MARK: - Server Event Subscription

/// An event reported for one language server (initialized, diagnostics, error, shutdown).
struct ServerEvent {
    let server: LSPClient
    let language: String
    let event: LSPEventType
}

/// Kinds of `ServerEvent`.
enum LSPEventType {
    case initialized
    case diagnostics([LSPDiagnostic])
    case error(String)
    case shutdown
}

/// Convenience helpers for the manager.
extension LSPServerManager {
    /// Request diagnostic update for a file
    func requestDiagnostics(for file: String, language: String) async throws {
        let server = try await serverForLanguage(language)
        
        // Send document open if not already sent (would be handled by editor integration)
        // This is a placeholder for the actual implementation
    }

    /// Get all active language servers
    func activeLanguages() -> [String] {
        Array(servers.keys)
    }
}
