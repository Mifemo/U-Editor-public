import Foundation
import LanguageKit

// MARK: - Debugger State

/// Lifecycle of a debug session as observed by the UI: idle, initializing, initialized, running, paused (with reason and thread), stopped (with optional exit code) or error.
enum DebuggerState: Sendable {
    case idle
    case initializing
    case initialized
    case running
    case paused(reason: String, threadId: Int)
    case stopped(exitCode: Int?)
    case error(String)
}

// MARK: - Debugger Controller

/// High level debugger façade: starts a Debug Adapter Protocol server, manages breakpoints, execution control and inspection (stack, scopes, variables) and publishes `DebuggerState` changes.
actor DebuggerController {
    private var dapClient: DAPClient?
    private var currentState: DebuggerState = .idle
    private var breakpoints: [String: [Breakpoint]] = [:]
    private var threads: [Int: Thread] = [:]
    private var currentThreadId: Int?
    /// The adapter of the running session and what it reported after `initialize`.
    private var adapter: DebuggerInfo?
    private var capabilities: DAPCapabilities?
    private var stateChangeObservers: [@Sendable (DebuggerState) -> Void] = []
    private weak var serverManager: LSPServerManager?

    /// Creates a controller; `serverManager` is optional and only used for language server cooperation.
    init(serverManager: LSPServerManager? = nil) {
        self.serverManager = serverManager
    }

    // MARK: - Lifecycle

    /// Starts the first installed debug adapter for `language` (language pack first, then the registered ones) and
    /// performs the DAP `initialize` handshake. A launch.json configuration in `configurations` can name the adapter
    /// it wants by its type (`codelldb`, `cppdbg`). Adapter arguments may use task variables from `variables` and
    /// `${port}` for adapters that listen on a TCP port. Throws `DAPError.adapterUnavailable` with the install hint
    /// when no adapter can be started.
    func initialize(
        language: String,
        configurations: [LaunchConfiguration] = [],
        configurationName: String? = nil,
        variables: TaskVariables = TaskVariables()
    ) async throws {
        updateState(.initializing)

        let registered = await DebuggerRegistry.shared.candidates(for: language)
        let candidates = DebugLaunchPlanner.ordered(registered, configurations: configurations,
                                                    configurationName: configurationName)
        guard let preferred = candidates.first else {
            let error = "No debugger found for language: \(language)"
            updateState(.error(error))
            throw DAPError.adapterNotFound(language)
        }
        guard let (debuggerInfo, debuggerPath) = firstInstalled(in: candidates) else {
            let error = DAPError.adapterUnavailable(preferred.executable, preferred.install)
            updateState(.error(error.localizedDescription))
            throw error
        }

        let port: Int? = debuggerInfo.usesTCP ? DAPClient.freePort() : nil
        if debuggerInfo.usesTCP && port == nil {
            let error = DAPError.requestFailed("No free local network port for the debug adapter")
            updateState(.error(error.localizedDescription))
            throw error
        }
        let arguments = DebugLaunchPlanner.adapterArguments(debuggerInfo, variables: variables, port: port)
        let client = DAPClient(debuggerName: debuggerInfo.name, language: language)

        do {
            let capabilities = try await client.initialize(
                debuggerPath: debuggerPath,
                arguments: arguments,
                port: port,
                workingDirectory: variables.workspace
            )

            self.dapClient = client
            self.adapter = debuggerInfo
            self.capabilities = capabilities
            setupEventHandlers(client)
            updateState(.initialized)
        } catch {
            try? await client.shutdown()
            let failure = DebugLaunchPlanner.startFailure(error, adapter: debuggerInfo)
            updateState(.error(failure.localizedDescription))
            throw failure
        }
    }

    /// The first of `candidates` whose executable can be found, with its path.
    private func firstInstalled(in candidates: [DebuggerInfo]) -> (DebuggerInfo, String)? {
        for info in candidates {
            if let path = try? discoverDebugger(info) { return (info, path) }
        }
        return nil
    }

    /// Disconnects from the adapter and terminates its process.
    func shutdown() async throws {
        try await dapClient?.shutdown()
        dapClient = nil
        adapter = nil
        capabilities = nil
        updateState(.idle)
        breakpoints.removeAll()
        threads.removeAll()
    }

    // MARK: - Breakpoints

    /// Replaces all breakpoints of a source file (DAP `setBreakpoints`) and remembers the adapter-verified result.
    func setBreakpoints(
        fileURI: String,
        breakpoints: [SourceBreakpoint]
    ) async throws -> [Breakpoint] {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        let params = SetBreakpointsRequest(
            source: DAPSource(name: nil, path: fileURI, sourceReference: nil, presentationHint: nil, origin: nil, sources: nil, adapterData: nil, checksums: nil),
            breakpoints: breakpoints,
            lines: breakpoints.map { $0.line },
            sourceModified: false
        )

        let response: SetBreakpointsResponse = try await client.request(
            command: "setBreakpoints",
            arguments: params
        )

        self.breakpoints[fileURI] = response.breakpoints
        return response.breakpoints
    }

    /// Breakpoints currently known for a file uri.
    func getBreakpoints(for fileURI: String) -> [Breakpoint] {
        breakpoints[fileURI] ?? []
    }

    // MARK: - Execution

    /// Starts the debuggee from a resolved launch configuration: a DAP `launch` or `attach` request carrying the
    /// configuration's arguments as they are (adapter specific options included). See `begin` for the order of events.
    func start(_ resolved: ResolvedLaunch, configure: (@Sendable () async throws -> Void)? = nil) async throws {
        let command = resolved.request == "attach" ? "attach" : "launch"
        try await begin(command: command, arguments: JSONValue.object(resolved.arguments), configure: configure)
    }

    /// Starts the debuggee with the basic launch arguments.
    func launch(args: LaunchRequestArguments, configure: (@Sendable () async throws -> Void)? = nil) async throws {
        try await begin(command: "launch", arguments: args, configure: configure)
    }

    /// Attaches to an already running process (DAP `attach`).
    func attach(args: AttachRequestArguments, configure: (@Sendable () async throws -> Void)? = nil) async throws {
        try await begin(command: "attach", arguments: args, configure: configure)
    }

    /// Follows the order the DAP prescribes: send `launch` / `attach` (its response may only arrive after
    /// configuration), wait for the adapter's `initialized` event, run `configure` (breakpoints and exception
    /// breakpoints go here: the adapter is ready for them now), send `configurationDone`, then await the response.
    private func begin<Arguments: Codable & Sendable>(
        command: String,
        arguments: Arguments,
        configure: (@Sendable () async throws -> Void)?
    ) async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        updateState(.running)

        let startTask = Task { () throws -> AnyCodable in
            try await client.request(command: command, arguments: arguments, timeout: 120)
        }
        do {
            // `initialized` can arrive right after `initialize`: the request must be on its way before configuring.
            _ = await client.waitUntilSent(command, timeout: 10)
            // A slow start (Delve compiles first) is fine; a rejected request (program not found) ends the wait.
            let ready = await client.waitForEvent("initialized", timeout: 30, abortWhenFailed: command)
            if !ready, await client.hasFailed(command) { _ = try await startTask.value }
            try await configure?()
            _ = try await client.request(command: "configurationDone", arguments: ConfigurationDoneArguments()) as AnyCodable
            _ = try await startTask.value
        } catch {
            startTask.cancel()
            updateState(.error(error.localizedDescription))
            throw error
        }
    }

    /// Resumes execution of all threads.
    func `continue`() async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        guard let threadId = currentThreadId else {
            throw DAPError.invalidResponse
        }

        let args = ContinueArguments(threadID: threadId)
        let _: ContinueResponse = try await client.request(command: "continue", arguments: args)
        updateState(.running)
    }

    /// Pauses the given thread.
    func pause(threadId: Int) async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        _ = try await client.request(command: "pause", arguments: PauseArguments(threadID: threadId)) as AnyCodable
    }

    /// Steps over the current line.
    func next(threadId: Int) async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        _ = try await client.request(command: "next", arguments: NextArguments(threadID: threadId)) as AnyCodable
        // The adapter reports the end of the step with a new `stopped` event.
        updateState(.running)
    }

    /// Steps into the call on the current line.
    func stepIn(threadId: Int) async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        _ = try await client.request(command: "stepIn", arguments: StepInArguments(threadID: threadId)) as AnyCodable
        updateState(.running)
    }

    /// Runs until the current function returns.
    func stepOut(threadId: Int) async throws {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        _ = try await client.request(command: "stepOut", arguments: StepOutArguments(threadID: threadId)) as AnyCodable
        updateState(.running)
    }

    // MARK: - Stack

    /// Fetches the call stack of a thread.
    func stackTrace(threadId: Int) async throws -> StackTrace {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        let args = StackTraceArguments(threadID: threadId)
        return try await client.request(command: "stackTrace", arguments: args)
    }

    /// Fetches the variable scopes (locals, globals, ...) of a stack frame.
    func scopes(frameId: Int) async throws -> [Scope] {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        let args = ScopesArguments(frameID: frameId)
        // The response body is `{"scopes": [...]}`.
        let response: ScopesResponse = try await client.request(command: "scopes", arguments: args)
        return response.scopes
    }

    /// Fetches the variables behind a `variablesReference`.
    func variables(variablesReference: Int) async throws -> [Variable] {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        let args = VariablesArguments(variablesReference: variablesReference)
        // The response body is `{"variables": [...]}`.
        let response: VariablesResponse = try await client.request(command: "variables", arguments: args)
        return response.variables
    }

    // MARK: - Threads

    /// The running adapter's client.
    func client() throws -> DAPClient {
        guard let dapClient else { throw DAPError.debuggerNotRunning }
        return dapClient
    }

    /// Lists the debuggee threads.
    func threads() async throws -> [Thread] {
        guard let client = dapClient else {
            throw DAPError.debuggerNotRunning
        }

        let response: ThreadsResponse = try await client.request(command: "threads", arguments: nil) as ThreadsResponse
        self.threads = Dictionary(uniqueKeysWithValues: response.threads.map { ($0.id, $0) })
        return response.threads
    }

    /// The thread that last stopped, if any.
    func getThreadId() -> Int? {
        currentThreadId
    }

    /// The adapter of the running session, nil before `initialize` succeeded.
    func adapterInfo() -> DebuggerInfo? {
        adapter
    }

    // MARK: - State Management

    /// Registers an observer called on every `DebuggerState` change.
    func subscribeToStateChanges(_ observer: @escaping @Sendable (DebuggerState) -> Void) {
        stateChangeObservers.append(observer)
    }

    /// Current debugger state.
    func getState() -> DebuggerState {
        currentState
    }

    // MARK: - Private

    /// Stores the new state and notifies observers.
    private func updateState(_ state: DebuggerState) {
        currentState = state
        for observer in stateChangeObservers {
            observer(state)
        }
    }

    /// Subscribes to DAP events (`stopped`, `continued`, `thread`, `terminated`) on the client.
    private func setupEventHandlers(_ client: DAPClient) {
        Task {
            await client.subscribe(to: "stopped") { [weak self] params in
                Task { [weak self] in
                    await self?.handleStoppedEvent(params)
                }
            }

            await client.subscribe(to: "continued") { [weak self] _ in
                Task { [weak self] in
                    await self?.handleContinuedEvent()
                }
            }

            await client.subscribe(to: "thread") { [weak self] params in
                Task { [weak self] in
                    await self?.handleThreadEvent(params)
                }
            }

            await client.subscribe(to: "terminated") { [weak self] params in
                Task { [weak self] in
                    await self?.handleTerminatedEvent(params)
                }
            }
        }
    }

    /// Handles the DAP `stopped` event: remembers the thread and moves to `.paused(reason:threadId:)`.
    private func handleStoppedEvent(_ params: AnyCodable) {
        guard let dict = params.value as? [String: Any] else { return }
        guard let reason = dict["reason"] as? String,
              let threadId = dict["threadId"] as? Int else { return } // DAP spells it `threadId`

        currentThreadId = threadId
        updateState(.paused(reason: reason, threadId: threadId))
    }

    /// Handles the DAP `continued` event (the program resumed on its own, e.g. after a pause elsewhere).
    private func handleContinuedEvent() {
        if case .paused = currentState { updateState(.running) }
    }

    /// Handles thread start/exit events: forgets exited threads (and the current thread if it exited).
    private func handleThreadEvent(_ params: AnyCodable) {
        guard let dict = params.value as? [String: Any], let reason = dict["reason"] as? String,
              let threadId = dict["threadId"] as? Int, reason == "exited" else { return }
        threads.removeValue(forKey: threadId)
        if currentThreadId == threadId { currentThreadId = nil }
    }

    /// Handles the DAP `terminated` event: moves to `.stopped(exitCode:)` (the code is nil if the adapter gave none).
    private func handleTerminatedEvent(_ params: AnyCodable) {
        guard let dict = params.value as? [String: Any] else {
            updateState(.stopped(exitCode: nil))
            return
        }

        let exitCode = dict["exitCode"] as? Int
        updateState(.stopped(exitCode: exitCode))
    }

    /// Resolves the debug adapter executable: absolute paths are used as is; otherwise every `PATH` entry and the
    /// usual install folders are searched, and `lldb-dap` is also looked up with `xcrun -f` (Xcode toolchain).
    private func discoverDebugger(_ info: DebuggerInfo) throws -> String {
        let fileManager = FileManager.default
        if info.executable.hasPrefix("/") {
            if fileManager.isExecutableFile(atPath: info.executable) { return info.executable }
            throw DAPError.adapterNotFound(info.executable)
        }

        var directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        directories += ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin",
                        ("~/go/bin" as NSString).expandingTildeInPath, ("~/.local/bin" as NSString).expandingTildeInPath]
        for directory in directories {
            let candidate = (directory as NSString).appendingPathComponent(info.executable)
            if fileManager.isExecutableFile(atPath: candidate) { return candidate }
        }

        if info.executable == "lldb-dap" {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            process.arguments = ["-f", "lldb-dap"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            if (try? process.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if process.terminationStatus == 0, fileManager.isExecutableFile(atPath: path) { return path }
            }
        }

        throw DAPError.adapterNotFound(info.executable)
    }
}

// MARK: - Supporting Types

/// DAP `setBreakpoints` arguments.
struct SetBreakpointsRequest: Codable {
    let source: DAPSource
    let breakpoints: [SourceBreakpoint]
    let lines: [Int]
    let sourceModified: Bool

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case source, breakpoints, lines, sourceModified
    }
}

/// DAP `setBreakpoints` result with verification state per breakpoint.
struct SetBreakpointsResponse: Codable {
    let breakpoints: [Breakpoint]
}

/// DAP `launch` arguments (program, args, cwd, stopOnEntry, ...).
struct LaunchRequestArguments: Codable, Sendable {
    let program: String?
    let args: [String]?
    let cwd: String?
    let environment: [String: String]?
    let stopOnEntry: Bool?
    let console: String?
}

/// DAP `attach` arguments (process id or port).
struct AttachRequestArguments: Codable, Sendable {
    let processId: Int?
    let program: String?
}

/// Empty arguments of DAP `configurationDone`.
struct ConfigurationDoneArguments: Codable {}

/// DAP `continue` arguments.
struct ContinueArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `continue` result.
struct ContinueResponse: Codable {
    let allThreadsContinued: Bool?

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case allThreadsContinued = "allThreadsContinued"
    }
}

/// DAP `pause` arguments.
struct PauseArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `next` arguments.
struct NextArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `stepIn` arguments.
struct StepInArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `stepOut` arguments.
struct StepOutArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `stackTrace` arguments.
struct StackTraceArguments: Codable {
    let threadID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case threadID = "threadId"
    }
}

/// DAP `scopes` arguments.
struct ScopesArguments: Codable {
    let frameID: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case frameID = "frameId"
    }
}

/// DAP `variables` arguments.
struct VariablesArguments: Codable {
    let variablesReference: Int
}

/// A named group of variables (e.g. "Locals") with a reference to fetch them.
struct Scope: Codable, Sendable, Identifiable {
    let id: String = UUID().uuidString
    let name: String
    let presentationHint: String?
    let variablesReference: Int
    let namedVariables: Int?
    let indexedVariables: Int?
    let expensive: Bool
    let source: DAPSource?
    let line: Int?
    let column: Int?
    let endLine: Int?
    let endColumn: Int?
}

/// DAP `scopes` result.
struct ScopesResponse: Codable {
    let scopes: [Scope]
}

/// DAP `variables` result.
struct VariablesResponse: Codable {
    let variables: [Variable]
}

/// DAP `threads` result.
struct ThreadsResponse: Codable {
    let threads: [Thread]
}

// MARK: - Evaluate

/// DAP `evaluate` arguments (`context`: "watch", "repl" or "hover").
struct EvaluateArguments: Codable {
    let expression: String
    let frameId: Int?
    let context: String
}

/// DAP `evaluate` result.
struct EvaluateResponse: Codable, Sendable {
    let result: String
    let type: String?
    let variablesReference: Int?
}

extension DebuggerController {
    /// Evaluates `expression` in the stack frame (watch expressions, the Evaluate field).
    func evaluate(_ expression: String, frameId: Int?, context: String = "watch") async throws -> EvaluateResponse {
        try await client().request(command: "evaluate",
                                   arguments: EvaluateArguments(expression: expression, frameId: frameId, context: context))
    }
}

// MARK: - Exception breakpoints

/// DAP `setExceptionBreakpoints` arguments (the ids of the enabled filters).
struct SetExceptionBreakpointsArguments: Codable, Sendable {
    let filters: [String]
}

extension DebuggerController {
    /// The exception filters the adapter offers ("All Exceptions", "Uncaught Exceptions", ...); empty until the
    /// adapter has initialized and for adapters without any.
    func exceptionFilters() -> [DAPExceptionBreakpointFilter] {
        capabilities?.exceptionBreakpointFilters ?? []
    }

    /// Name of the running adapter, empty when there is none.
    func adapterName() -> String {
        adapter?.name ?? ""
    }

    /// Replaces the enabled exception filters (DAP `setExceptionBreakpoints`). An empty list turns them all off.
    func setExceptionBreakpoints(filterIDs: [String]) async throws {
        _ = try await client().request(command: "setExceptionBreakpoints",
                                       arguments: SetExceptionBreakpointsArguments(filters: filterIDs)) as AnyCodable
    }
}

// MARK: - Inline values

extension DebuggerController {
    /// Values of the local variables of a stack frame that are used in `lines` of the source (0-based, in `sourceLines`),
    /// one entry per line, for an editor to show at the end of those lines. The editor does not draw them yet.
    func inlineValues(frameId: Int, sourceLines: [String], lines: Range<Int>) async throws -> [InlineValue] {
        let frameScopes = try await scopes(frameId: frameId)
        // Locals and arguments only: globals and registers would match far too many names.
        var chosen = frameScopes.filter { scope in
            let name = scope.name.lowercased()
            return scope.presentationHint == "locals" || scope.presentationHint == "arguments"
                || name.contains("local") || name.contains("argument")
        }
        if chosen.isEmpty, let first = frameScopes.first { chosen = [first] }
        var collected: [(name: String, value: String)] = []
        for scope in chosen where scope.variablesReference > 0 {
            let scopeVariables = try await variables(variablesReference: scope.variablesReference)
            for variable in scopeVariables {
                collected.append((name: variable.name, value: variable.value))
            }
        }
        return InlineValues.compute(lines: sourceLines, range: lines, variables: collected)
    }
}
