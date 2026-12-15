import Foundation

// MARK: - DAP Client

/// Debug Adapter Protocol client: spawns the adapter process and exchanges `Content-Length` framed JSON messages over its stdin/stdout, like `LSPClient` does for language servers.
actor DAPClient: Sendable {
    private let process: Process
    private let inputPipe = Pipe()
    private let outputPipe = Pipe()
    /// Where requests are written: the adapter's stdin, or the socket of a TCP adapter.
    private var writeHandle: FileHandle?
    private var messageId: Int = 1
    private var responseWaiters: [Int: CheckedContinuation<AnyCodable, Error>] = [:]
    private var eventHandlers: [String: @Sendable (AnyCodable) -> Void] = [:]
    private var isRunning = false
    private var reader: Task<Void, Never>?
    /// Names of events the adapter has sent (e.g. `initialized`).
    private var seenEvents: Set<String> = []
    /// Commands of the requests that were written to the adapter (their responses may still be pending).
    private var sentCommands: Set<String> = []
    /// Commands the adapter answered with `success: false`.
    private var failedCommands: Set<String> = []

    let debuggerName: String
    let language: String

    /// Creates a client for the named adapter and language.
    init(debuggerName: String, language: String) {
        self.debuggerName = debuggerName
        self.language = language
        self.process = Process()
    }

    // MARK: - Connection Management

    /// Starts the adapter and sends `initialize`; returns the adapter capabilities.
    ///
    /// Adapters talk over stdin/stdout, or, when `port` is given, over a TCP connection to 127.0.0.1:`port` (the
    /// caller has put that port into the adapter's arguments, e.g. `dlv dap --listen=127.0.0.1:<port>`).
    /// `workingDirectory` is the adapter's own working directory.
    func initialize(
        debuggerPath: String,
        arguments: [String],
        port: Int? = nil,
        workingDirectory: String? = nil
    ) async throws -> DAPCapabilities {
        try await startDebugger(debuggerPath: debuggerPath, arguments: arguments, port: port,
                                workingDirectory: workingDirectory)

        let response: DAPCapabilities = try await request(
            command: "initialize",
            arguments: InitializeRequest(
                clientID: "u-editor",
                clientName: "U-Editor",
                adapterID: debuggerName,
                pathFormat: "path",
                linesStartAt1: true,
                columnsStartAt1: true,
                supportsVariableType: true,
                supportsVariablePaging: true,
                supportsRunInTerminalRequest: false,
                supportsMemoryReferences: false,
                supportsProgressReporting: false,
                supportsInvalidatedEvent: false
            )
        )

        return response
    }

    /// Sends a DAP request and waits for its response.
    ///
    /// Responses are matched through `request_seq`; a response with `success: false` throws
    /// `DAPError.requestFailed`. Fails with `DAPError.timeout` after `timeout` seconds and with
    /// `DAPError.debuggerCrashed` if the adapter exits while the request is pending.
    func request<T: Decodable>(
        command: String,
        arguments: Codable? = nil,
        timeout: UInt64 = 30
    ) async throws -> T {
        let id = nextMessageId()
        let message = buildRequestMessage(id: id, command: command, arguments: arguments)

        let result = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AnyCodable, Error>) in
            responseWaiters[id] = continuation

            do {
                try sendMessage(message)
                sentCommands.insert(command)
            } catch {
                responseWaiters.removeValue(forKey: id)
                continuation.resume(throwing: DAPError.communicationError(error))
                return
            }

            Task { [weak self] in
                try? await Task.sleep(nanoseconds: timeout * 1_000_000_000)
                await self?.expireRequest(id: id)
            }
        }

        let data = try JSONEncoder().encode(result)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Subscribe to a DAP event
    func subscribe(to event: String, handler: @escaping @Sendable (AnyCodable) -> Void) {
        eventHandlers[event] = handler
    }

    /// Waits until the adapter has sent `event` (returns immediately if it already did). Returns false on timeout,
    /// when the adapter exits, or when the request `command` (if given) was answered with an error.
    /// Used to wait for `initialized` before sending `configurationDone`.
    func waitForEvent(_ event: String, timeout: TimeInterval, abortWhenFailed command: String? = nil) async -> Bool {
        if seenEvents.contains(event) { return true }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if seenEvents.contains(event) { return true }
            if !isRunning { return false }
            if let command, failedCommands.contains(command) { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return seenEvents.contains(event)
    }

    /// True if the adapter answered a request with this command with an error.
    func hasFailed(_ command: String) -> Bool {
        failedCommands.contains(command)
    }

    /// Waits until a request with this command was written to the adapter, whether or not it was answered yet.
    /// Returns false on timeout. Used to send `launch` before the configuration requests.
    func waitUntilSent(_ command: String, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if sentCommands.contains(command) { return true }
            if !isRunning { return false }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return sentCommands.contains(command)
    }

    /// Close DAP connection: polite `disconnect`, then stop the adapter process.
    func shutdown() async throws {
        if isRunning {
            _ = try? await request(command: "disconnect", timeout: 3) as AnyCodable
        }
        isRunning = false
        reader?.cancel()
        failAllWaiters(with: DAPError.debuggerCrashed)
        if process.isRunning { process.terminate() }
    }

    // MARK: - Private

    /// Launches the adapter process and starts reading its output (or, for a TCP adapter, connects to its port).
    private func startDebugger(debuggerPath: String, arguments: [String], port: Int?,
                               workingDirectory: String?) async throws {
        process.executableURL = URL(fileURLWithPath: debuggerPath)
        process.arguments = arguments
        if let workingDirectory, FileManager.default.fileExists(atPath: workingDirectory) {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }

        let handle: FileHandle
        if let port {
            // The protocol runs over the socket; the adapter's own streams carry nothing we read.
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            isRunning = true
            handle = try await connectWhenListening(port: port)
            writeHandle = handle
        } else {
            process.standardInput = inputPipe
            process.standardOutput = outputPipe
            process.standardError = Pipe()
            try process.run()
            isRunning = true
            handle = outputPipe.fileHandleForReading
            writeHandle = inputPipe.fileHandleForWriting
        }

        // Blocking reads must not run on the actor: detached task, results delivered back to the actor.
        reader = Task.detached { [weak self] in
            await Self.readMessageStream(handle: handle) { message in
                await self?.deliver(message)
            }
            await self?.readerFinished()
        }
    }

    /// Connects to the TCP port of the adapter that was just started, retrying while it comes up. Stops the adapter
    /// and throws when it exits meanwhile or does not listen within 20 seconds.
    private func connectWhenListening(port: Int) async throws -> FileHandle {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if let handle = Self.connectToLoopback(port: port) { return handle }
            if !process.isRunning { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let exited = !process.isRunning
        isRunning = false
        if !exited { process.terminate() }
        throw exited ? DAPError.debuggerCrashed : DAPError.timeout
    }

    /// A free TCP port on 127.0.0.1 (it can be taken again before the adapter binds it, which is unlikely).
    static func freePort() -> Int? {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var address = loopbackAddress(port: 0)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else { return nil }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard named == 0 else { return nil }
        return Int(UInt16(bigEndian: address.sin_port))
    }

    /// A socket connected to 127.0.0.1:`port`, or nil while nothing listens there yet.
    private static func connectToLoopback(port: Int) -> FileHandle? {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var address = loopbackAddress(port: UInt16(truncatingIfNeeded: port))
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else {
            close(descriptor)
            return nil
        }
        // A write to a closed connection must fail with an error, not end the app with SIGPIPE.
        var enabled: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    private static func loopbackAddress(port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return address
    }

    /// Frames (`Content-Length` header + JSON body, as the DAP specifies) and writes one message.
    private func sendMessage(_ message: DAPProtocolMessage) throws {
        guard isRunning, let handle = writeHandle else {
            throw DAPError.debuggerNotRunning
        }

        let body = try JSONEncoder().encode(message)
        guard let header = "Content-Length: \(body.count)\r\n\r\n".data(using: .utf8) else {
            throw DAPError.encodingError
        }
        try handle.write(contentsOf: header)
        try handle.write(contentsOf: body)
    }

    /// Routes one incoming message: responses wake their waiter, events call their handler, and requests from
    /// the adapter (e.g. `runInTerminal`) are answered with "not supported" so the adapter does not wait forever.
    private func deliver(_ message: DAPProtocolMessage) {
        switch message.type {
        case "response":
            if message.success == false, let command = message.command { failedCommands.insert(command) }
            guard let id = message.request_seq, let waiter = responseWaiters.removeValue(forKey: id) else { return }
            if message.success == false {
                waiter.resume(throwing: DAPError.requestFailed(message.message ?? "request failed"))
            } else {
                waiter.resume(returning: message.body ?? AnyCodable.object([:]))
            }
        case "event":
            guard let event = message.event else { return }
            seenEvents.insert(event)
            eventHandlers[event]?(message.body ?? AnyCodable.object([:]))
        case "request":
            let reply = DAPProtocolMessage(
                seq: nextMessageId(), type: "response", event: nil, command: message.command, arguments: nil,
                body: nil, success: false, message: "Not supported by U-Editor", request_seq: message.seq
            )
            try? sendMessage(reply)
        default:
            break
        }
    }

    /// Fails a request that has waited too long (no-op if it already completed).
    private func expireRequest(id: Int) {
        if let waiter = responseWaiters.removeValue(forKey: id) {
            waiter.resume(throwing: DAPError.timeout)
        }
    }

    private func failAllWaiters(with error: Error) {
        let waiters = responseWaiters
        responseWaiters.removeAll()
        for (_, waiter) in waiters { waiter.resume(throwing: error) }
    }

    /// Called when the adapter's stdout closes.
    private func readerFinished() {
        isRunning = false
        failAllWaiters(with: DAPError.debuggerCrashed)
    }

    /// Off-actor read loop for `Content-Length` framed messages (same framing as LSP).
    private static func readMessageStream(
        handle: FileHandle,
        deliver: @escaping @Sendable (DAPProtocolMessage) async -> Void
    ) async {
        var pending = Data()
        let delimiter = Data("\r\n\r\n".utf8)

        while !Task.isCancelled {
            while pending.range(of: delimiter) == nil {
                let chunk = handle.availableData
                if chunk.isEmpty { return } // EOF
                pending.append(chunk)
            }
            guard let range = pending.range(of: delimiter) else { return }
            let header = String(decoding: pending[pending.startIndex..<range.lowerBound], as: UTF8.self)
            pending.removeSubrange(pending.startIndex..<range.upperBound)

            var length = 0
            for line in header.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("content-length:") {
                length = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
            }
            guard length > 0 else { continue }

            while pending.count < length {
                let chunk = handle.availableData
                if chunk.isEmpty { return }
                pending.append(chunk)
            }
            let body = Data(pending.prefix(length))
            pending.removeFirst(length)

            if let message = try? JSONDecoder().decode(DAPProtocolMessage.self, from: body) {
                await deliver(message)
            }
        }
    }

    /// Builds a request envelope for `command`; `arguments` are converted via JSON into the generic value type.
    private func buildRequestMessage(
        id: Int,
        command: String,
        arguments: Codable?
    ) -> DAPProtocolMessage {
        let encoder = JSONEncoder()
        let argData = arguments.flatMap { try? encoder.encode($0) }
        let argsCodeable = argData.flatMap { try? JSONDecoder().decode(AnyCodable.self, from: $0) }

        return DAPProtocolMessage(
            seq: id,
            type: "request",
            event: nil,
            command: command,
            arguments: argsCodeable,
            body: nil,
            success: nil,
            message: nil,
            request_seq: nil
        )
    }

    /// Next DAP sequence number.
    private func nextMessageId() -> Int {
        defer { messageId += 1 }
        return messageId
    }
}

// MARK: - Supporting Types

/// Arguments of the DAP `initialize` request (client id, adapter id, locale, ...).
struct InitializeRequest: Codable {
    let clientID: String
    let clientName: String
    let adapterID: String
    let pathFormat: String
    let linesStartAt1: Bool
    let columnsStartAt1: Bool
    let supportsVariableType: Bool
    let supportsVariablePaging: Bool
    let supportsRunInTerminalRequest: Bool
    let supportsMemoryReferences: Bool
    let supportsProgressReporting: Bool
    let supportsInvalidatedEvent: Bool

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case clientID = "clientID"
        case clientName = "clientName"
        case adapterID = "adapterID"
        case pathFormat, linesStartAt1, columnsStartAt1
        case supportsVariableType, supportsVariablePaging
        case supportsRunInTerminalRequest, supportsMemoryReferences
        case supportsProgressReporting, supportsInvalidatedEvent
    }
}

// MARK: - DAP Errors

/// Errors raised by the DAP client.
enum DAPError: LocalizedError, Sendable {
    var errorDescription: String? { localizedDescription }

    case debuggerNotRunning
    case encodingError
    case communicationError(Error)
    case invalidResponse
    case debuggerCrashed
    case requestFailed(String)
    case timeout
    case adapterNotFound(String)
    /// The adapter's executable is missing or exited while starting; the second value is the install hint.
    case adapterUnavailable(String, String?)

    var localizedDescription: String {
        switch self {
        case .debuggerNotRunning:
            return "Debugger is not running"
        case .encodingError:
            return "Failed to encode message"
        case .communicationError(let error):
            return "Communication error: \(error.localizedDescription)"
        case .invalidResponse:
            return "Invalid response from debugger"
        case .debuggerCrashed:
            return "Debugger crashed"
        case .requestFailed(let message):
            return "Debugger request failed: \(message)"
        case .timeout:
            return "Debugger request timed out"
        case .adapterNotFound(let name):
            return "No debug adapter found for \(name)"
        case .adapterUnavailable(let name, let hint):
            let base = "The debug adapter “\(name)” is not installed or did not start."
            if let hint, !hint.isEmpty { return base + " Install: " + hint }
            return base
        }
    }
}
