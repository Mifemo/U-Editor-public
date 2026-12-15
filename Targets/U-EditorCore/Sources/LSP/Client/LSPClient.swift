import Foundation

/// LSP Client actor that manages JSON-RPC communication with a language server
actor LSPClient: Sendable {
    private let process: Process
    private let inputPipe = Pipe()
    private let outputPipe = Pipe()
    private var messageId: Int = 1
    private var responseWaiters: [Int: CheckedContinuation<AnyCodable, Error>] = [:]
    private var notificationHandlers: [String: @Sendable (AnyCodable) -> Void] = [:]
    /// Handlers for requests the server sends to the client (`workspace/applyEdit`); other requests get an empty reply.
    private var requestHandlers: [String: @Sendable (AnyCodable) async -> AnyCodable] = [:]
    private var isRunning = false
    private var reader: Task<Void, Never>?

    let serverName: String
    let language: String

    /// What the server announced in the `initialize` response (empty until the handshake is done).
    private(set) var features = LSPServerFeatures()

    init(serverName: String, language: String) {
        self.serverName = serverName
        self.language = language
        self.process = Process()
    }

    /// Initialize LSP server connection
    func initialize(serverPath: String, arguments: [String], initParams: LSPInitializeRequest) async throws -> LSPInitializeResponse {
        try startServer(serverPath: serverPath, arguments: arguments)

        let raw: AnyCodable = try await request(method: "initialize", params: initParams)
        let data = try JSONEncoder().encode(raw)
        features = (try? JSONDecoder().decode(LSPServerFeatures.self, from: data)) ?? LSPServerFeatures()
        let response = try JSONDecoder().decode(LSPInitializeResponse.self, from: data)
        // `initialized` is a notification per the LSP spec, not a
        // request — sending it as a request would block forever
        // waiting on a response the server will never produce.
        try notify(method: "initialized", params: EmptyParams())
        return response
    }

    /// Seconds to wait for a response before failing a request with `LSPError.timeout`.
    private let requestTimeout: UInt64 = 30

    /// Send JSON-RPC request and wait for response
    ///
    /// Fails with `LSPError.timeout` if the server does not answer in `timeout` seconds (default: `requestTimeout`)
    /// and with `LSPError.connectionClosed` if the server exits while the request is pending.
    func request<T: Decodable>(method: String, params: Codable, timeout seconds: UInt64? = nil) async throws -> T {
        let id = nextMessageId()
        let message = buildRequestMessage(id: id, method: method, params: params)

        let result = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AnyCodable, Error>) in
            responseWaiters[id] = continuation
            
            do {
                try sendMessage(message)
            } catch {
                responseWaiters.removeValue(forKey: id)
                continuation.resume(throwing: LSPError.communicationError(error))
                return
            }

            let timeout = seconds ?? requestTimeout
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: timeout * 1_000_000_000)
                await self?.expireRequest(id: id)
            }
        }

        let decoder = JSONDecoder()
        let data = try JSONEncoder().encode(result)
        return try decoder.decode(T.self, from: data)
    }

    /// Send JSON-RPC notification (no response expected)
    func notify(method: String, params: Codable) throws {
        let message = buildNotificationMessage(method: method, params: params)
        try sendMessage(message)
    }

    /// Subscribe to a notification
    func subscribe(to notification: String, handler: @escaping @Sendable (AnyCodable) -> Void) {
        notificationHandlers[notification] = handler
    }

    /// Answers requests of the server for `method` with the result of `handler` (for example `workspace/applyEdit`,
    /// whose reply tells the server whether the edit was applied).
    func setRequestHandler(for method: String, handler: @escaping @Sendable (AnyCodable) async -> AnyCodable) {
        requestHandlers[method] = handler
    }

    /// Close LSP server connection: `shutdown` request, `exit` notification, then stop the process.
    ///
    /// The request and notification must be sent while the connection is still marked running (otherwise
    /// `sendMessage` refuses them); errors are ignored because the server may already be gone.
    func shutdown() async throws {
        if isRunning {
            _ = try? await request(method: "shutdown", params: EmptyParams()) as AnyCodable
            try? notify(method: "exit", params: EmptyParams())
        }

        isRunning = false
        reader?.cancel()
        failAllWaiters(with: LSPError.connectionClosed)
        if process.isRunning {
            process.terminate()
        }
    }

    /// Fails a pending request that has been waiting too long (no-op if it already completed).
    private func expireRequest(id: Int) {
        if let waiter = responseWaiters.removeValue(forKey: id) {
            waiter.resume(throwing: LSPError.timeout)
        }
    }

    /// Fails every pending request, e.g. when the server's output stream ends.
    private func failAllWaiters(with error: Error) {
        let waiters = responseWaiters
        responseWaiters.removeAll()
        for (_, waiter) in waiters { waiter.resume(throwing: error) }
    }

    /// Called by the reader task when the server's stdout closes.
    private func readerFinished() {
        isRunning = false
        failAllWaiters(with: LSPError.connectionClosed)
    }

    // MARK: - Private

    private func startServer(serverPath: String, arguments: [String]) throws {
        process.executableURL = URL(fileURLWithPath: serverPath)
        process.arguments = arguments
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = Pipe() // Silence stderr

        try process.run()
        isRunning = true

        // Read on a detached task so the blocking pipe read doesn't
        // wedge the actor's executor — without this, `notify` calls
        // can never reach the wire because the actor is parked inside
        // `FileHandle.readData(ofLength:)`.
        let handle = outputPipe.fileHandleForReading
        reader = Task.detached { [weak self] in
            await Self.readMessageStream(handle: handle) { message in
                await self?.deliver(message)
            } shouldContinue: {
                await self?.isStillRunning() ?? false
            }
            await self?.readerFinished()
        }
    }

    /// Answers a request of the server.
    private func sendReply(id: JSONRPCID, result: AnyCodable) {
        let reply = JSONRPCMessage(id: id, method: nil, params: nil, result: result, error: nil)
        try? sendMessage(reply)
    }

    /// Actor-isolated read used by the off-actor reader to decide
    /// whether to keep looping.
    private func isStillRunning() -> Bool { isRunning }

    /// Process a single parsed JSON-RPC message: either resume a
    /// pending request or invoke a notification handler.
    private func deliver(_ message: JSONRPCMessage) {
        // A message with both `id` and `method` is a request *from the server* (for example
        // `workspace/configuration`, `client/registerCapability`, `window/workDoneProgress/create`).
        // Servers wait for the answer, so reply with an empty result instead of ignoring it.
        if let id = message.id, let method = message.method {
            if let handler = requestHandlers[method] {
                let params = message.params ?? .null
                Task { [weak self] in
                    let result = await handler(params)
                    await self?.sendReply(id: id, result: result)
                }
            } else {
                let reply = JSONRPCMessage(id: id, method: nil, params: nil, result: .null, error: nil)
                try? sendMessage(reply)
            }
            return
        }

        if case .int(let id)? = message.id {
            if let waiter = responseWaiters.removeValue(forKey: id) {
                if let error = message.error {
                    waiter.resume(throwing: LSPError.rpcError(error.message))
                } else if let result = message.result {
                    waiter.resume(returning: result)
                } else {
                    waiter.resume(returning: .null)
                }
            }
        } else if let method = message.method, let handler = notificationHandlers[method] {
            handler(message.params ?? .null)
        }
    }

    /// Off-actor read loop. Owns its own pending-bytes buffer so the
    /// content immediately after the "\r\n\r\n" header delimiter is
    /// not dropped before the body read.
    private static func readMessageStream(
        handle: FileHandle,
        deliver: @escaping @Sendable (JSONRPCMessage) async -> Void,
        shouldContinue: @escaping @Sendable () async -> Bool
    ) async {
        var pending = Data()
        let delimiter = Data("\r\n\r\n".utf8)

        while await shouldContinue() {
            // Read until we have a header block.
            while pending.range(of: delimiter) == nil {
                let chunk = handle.availableData
                if chunk.isEmpty {
                    // EOF: server closed the pipe.
                    return
                }
                pending.append(chunk)
            }
            guard let range = pending.range(of: delimiter) else { return }
            let headerData = pending.subdata(in: pending.startIndex..<range.lowerBound)
            pending.removeSubrange(pending.startIndex..<range.upperBound)

            guard let headerString = String(data: headerData, encoding: .utf8) else { continue }
            var contentLength = 0
            for line in headerString.split(separator: "\r\n") {
                if line.hasPrefix("Content-Length:") {
                    let raw = line.replacingOccurrences(of: "Content-Length:", with: "")
                                  .trimmingCharacters(in: .whitespaces)
                    if let n = Int(raw) { contentLength = n }
                }
            }
            guard contentLength > 0 else { continue }

            // Top up `pending` until it has the full body.
            while pending.count < contentLength {
                let chunk = handle.availableData
                if chunk.isEmpty { return } // EOF mid-message
                pending.append(chunk)
            }

            let bodyData = pending.prefix(contentLength)
            pending.removeFirst(contentLength)

            do {
                let message = try JSONDecoder().decode(JSONRPCMessage.self, from: bodyData)
                await deliver(message)
            } catch {
                // Skip malformed messages.
                continue
            }
        }
    }

    private func sendMessage(_ message: JSONRPCMessage) throws {
        guard isRunning else {
            throw LSPError.serverNotRunning
        }

        let encoder = JSONEncoder()
        let data = try encoder.encode(message)

        let headers = "Content-Length: \(data.count)\r\n\r\n"
        guard let headerData = headers.data(using: .utf8) else {
            throw LSPError.encodingError
        }

        inputPipe.fileHandleForWriting.write(headerData)
        inputPipe.fileHandleForWriting.write(data)
    }

    /// Encodes `params` into the generic JSON value used on the wire. Decoding with `JSONDecoder` (instead of
    /// round-tripping through `JSONSerialization`) keeps numbers and booleans distinct: `NSNumber` 0/1 would
    /// otherwise be mistaken for `false`/`true`, corrupting positions such as `line: 1`.
    private func encodeParams(_ params: Codable) -> AnyCodable? {
        guard let data = try? JSONEncoder().encode(params) else { return nil }
        return try? JSONDecoder().decode(AnyCodable.self, from: data)
    }

    private func buildRequestMessage(id: Int, method: String, params: Codable) -> JSONRPCMessage {
        JSONRPCMessage(id: .int(id), method: method, params: encodeParams(params), result: nil, error: nil)
    }

    private func buildNotificationMessage(method: String, params: Codable) -> JSONRPCMessage {
        JSONRPCMessage(id: nil, method: method, params: encodeParams(params), result: nil, error: nil)
    }

    private func nextMessageId() -> Int {
        messageId += 1
        return messageId
    }
}

// MARK: - LSPError

enum LSPError: LocalizedError, Sendable {
    case serverNotRunning
    case communicationError(Error)
    case rpcError(String)
    case decodingError(Error)
    case encodingError
    case connectionClosed
    case timeout

    var errorDescription: String? {
        switch self {
        case .serverNotRunning:
            return "LSP server is not running"
        case let .communicationError(error):
            return "Communication error: \(error.localizedDescription)"
        case let .rpcError(message):
            return "RPC error: \(message)"
        case let .decodingError(error):
            return "Decoding error: \(error.localizedDescription)"
        case .encodingError:
            return "Failed to encode message"
        case .connectionClosed:
            return "Connection closed by server"
        case .timeout:
            return "Request timeout"
        }
    }
}

// MARK: - Empty params for requests that don't need params

struct EmptyParams: Codable {}
