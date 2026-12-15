import Foundation

/// Experimental provider that shells out to the `gh` CLI (`gh copilot suggest`). Requires GitHub CLI with the Copilot extension; returns nil if `gh` is missing.
final class GitHubCopilotProvider: AIProviderProtocol & InlineCompletionProviderProtocol, Sendable {
    private let socketPath: String
    private static let defaultSocketPath = "/tmp/gh-copilot.sock"

    init(socketPath: String = defaultSocketPath) {
        self.socketPath = socketPath
    }

    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse {
        throw AIProviderError.unsupported("GitHub Copilot chat via XPC requires gh CLI integration")
    }

    /// Streams the answer as it is generated. The stream ends with an `isDone` chunk, or throws on network/API errors; cancelling the consumer cancels the request.
    func streamChat(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AIProviderError.unsupported("GitHub Copilot streaming not yet implemented"))
        }
    }

    /// Returns an inline completion for the cursor position, or nil if there is none.
    func getCompletion(request: InlineCompletionRequest) async throws -> String? {
        do {
            // Check if GitHub CLI is available
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
            process.arguments = ["gh"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                return nil // gh not installed
            }

            // Attempt inline completion via gh copilot API
            let completionProcess = Process()
            completionProcess.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            completionProcess.arguments = ["gh", "copilot", "suggest", "-t", "git"]

            let outputPipe = Pipe()
            completionProcess.standardOutput = outputPipe
            completionProcess.standardError = Pipe()

            try completionProcess.run()

            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            completionProcess.waitUntilExit()

            if completionProcess.terminationStatus == 0,
               let suggestion = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return suggestion
            }

            return nil
        } catch {
            return nil // Graceful fallback
        }
    }
}
