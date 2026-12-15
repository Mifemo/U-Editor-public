import Foundation
import LanguageKit

/// Filter of the Settings › Languages table.
enum ToolchainFilter {
    /// The rows whose language, role or tool contains `query` (case-insensitive); with `onlyMissing`, only tools that
    /// are not installed.
    static func apply(_ rows: [ToolchainRow], query: String, onlyMissing: Bool) -> [ToolchainRow] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return rows.filter { row in
            if onlyMissing && row.isInstalled { return false }
            if text.isEmpty { return true }
            return row.packName.localizedCaseInsensitiveContains(text)
                || row.tool.localizedCaseInsensitiveContains(text)
                || row.role.title.localizedCaseInsensitiveContains(text)
        }
    }

    /// "12 of 40 tools installed".
    static func summary(_ rows: [ToolchainRow]) -> String {
        let installed = rows.filter { $0.isInstalled }.count
        return "\(installed) of \(rows.count) tools installed"
    }
}

#if os(macOS)

/// Where the app looks for external tools.
enum ToolchainEnvironment {
    /// The probe in use, guarded by its own lock (a plain static variable is not safe under strict concurrency).
    private final class Holder: @unchecked Sendable {
        let lock = NSLock()
        var probe: ToolProbe?
    }

    private static let holder = Holder()

    /// A probe that searches the PATH of the user's login shell first (nvm, pyenv, cargo, Homebrew…, as Build and Run
    /// see it), then the usual install folders. The probe is reused so found tools are remembered; with `fresh` a new
    /// one is made, which notices tools installed since.
    static func probe(fresh: Bool = false) async -> ToolProbe {
        if !fresh, let existing = current() { return existing }
        let path = await ShellEnvironment.resolved()?["PATH"]
        let probe = ToolProbe(pathOverride: path)
        remember(probe)
        return probe
    }

    // The lock is taken in plain synchronous functions (it can't be held across a suspension point).
    private static func current() -> ToolProbe? {
        holder.lock.lock()
        defer { holder.lock.unlock() }
        return holder.probe
    }

    private static func remember(_ probe: ToolProbe) {
        holder.lock.lock()
        defer { holder.lock.unlock() }
        holder.probe = probe
    }
}

#endif
