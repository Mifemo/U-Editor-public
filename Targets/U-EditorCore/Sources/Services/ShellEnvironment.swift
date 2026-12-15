import Foundation
#if os(macOS)

/// The environment of the user's interactive login shell, resolved once: PATH entries added in `~/.zshrc`,
/// `~/.bashrc` or `config.fish` (nvm, pyenv, asdf, Homebrew, …) apply to Build and Run, as in a terminal.
enum ShellEnvironment {
    private static let lock = NSLock()
    private static var cached: [String: String]?
    private static let marker = "__UEDITOR_ENVIRONMENT__"

    /// The resolved environment, or nil when the shell could not be asked (the app's own environment is used then).
    static func resolved() async -> [String: String]? {
        lock.lock()
        if let cached {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let environment = await Task.detached(priority: .userInitiated) { () -> [String: String]? in
            ask(shell: shell)
        }.value
        if let environment {
            lock.lock()
            cached = environment
            lock.unlock()
        }
        return environment
    }

    private static func ask(shell: String) -> [String: String]? {
        guard FileManager.default.isExecutableFile(atPath: shell) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // Interactive and login, so both profile and rc files run; the marker separates their output from ours.
        process.arguments = ["-l", "-i", "-c", "printf '\(marker)'; env -0"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // A slow or hanging rc file must not block Build and Run.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
            if process.isRunning { process.terminate() }
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Parses `env -0` output that follows the marker.
    static func parse(_ text: String) -> [String: String]? {
        guard let range = text.range(of: marker) else { return nil }
        var environment: [String: String] = [:]
        for entry in text[range.upperBound...].split(separator: "\0") {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<equals])
            guard !key.isEmpty, !key.contains("\n") else { continue }
            environment[key] = String(entry[entry.index(after: equals)...])
        }
        return environment["PATH"] == nil ? nil : environment
    }
}
#endif
