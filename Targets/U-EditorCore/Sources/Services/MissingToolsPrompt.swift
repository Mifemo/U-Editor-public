import Foundation
import LanguageKit

/// What to offer when a file opens whose language needs tools that are not installed (the bar above the editor).
struct MissingToolsPrompt: Equatable, Identifiable {
    let packId: String
    let packName: String
    /// The missing tools, in the order of `ToolRole`.
    let tools: [ToolchainRow]

    var id: String { packId }

    /// The names of the missing tools, each once.
    var toolNames: [String] {
        var names: [String] = []
        for tool in tools where !names.contains(tool.tool) { names.append(tool.tool) }
        return names
    }

    /// "ruff", "basedpyright-langserver and ruff", "a, b and c".
    var toolList: String {
        let names = toolNames
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }

    /// One sentence for the bar.
    var message: String {
        "\(packName) works better with \(toolList), which \(toolNames.count == 1 ? "is" : "are") not installed."
    }

    /// What the Copy button puts on the pasteboard: the install commands, one per line, without repeats. Tools whose
    /// hint is an instruction rather than a command contribute that instruction as a comment line.
    var copyText: String {
        var lines: [String] = []
        for tool in tools {
            guard let advice = tool.install else { continue }
            let line = advice.isCommand ? advice.text : "# \(tool.tool): \(advice.text)"
            if !lines.contains(line) { lines.append(line) }
        }
        return lines.joined(separator: "\n")
    }

    /// True when `copyText` has at least one real command.
    var hasInstallCommand: Bool { tools.contains { $0.install?.isCommand == true } }

    /// True when there is anything to copy.
    var canCopy: Bool { !copyText.isEmpty }
}

/// The languages whose prompt the user turned off with "Don't Ask Again" (kept in the user defaults) or with "Not Now"
/// (kept until the app quits, for all windows).
enum MissingToolsPromptStore {
    /// "Not Now" answers of this run of the app.
    private final class Session: @unchecked Sendable {
        let lock = NSLock()
        var ids = Set<String>()
    }

    private static let session = Session()

    /// The languages dismissed with "Not Now" since the app started.
    static func dismissedForNow() -> Set<String> {
        session.lock.lock()
        defer { session.lock.unlock() }
        return session.ids
    }

    static func dismissForNow(_ packId: String) {
        session.lock.lock()
        defer { session.lock.unlock() }
        session.ids.insert(packId)
    }

    static func dismissed(defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: SettingsKey.dismissedToolPrompts) ?? [])
    }

    static func dismiss(_ packId: String, defaults: UserDefaults = .standard) {
        var all = dismissed(defaults: defaults)
        all.insert(packId)
        defaults.set(all.sorted(), forKey: SettingsKey.dismissedToolPrompts)
    }

    /// Asks again for every language (Settings › Languages).
    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: SettingsKey.dismissedToolPrompts)
        session.lock.lock()
        session.ids.removeAll()
        session.lock.unlock()
    }
}

/// Decides whether opening a file should show the missing-tools bar.
enum MissingToolsAdvisor {
    /// Tools worth asking about: the language server, formatter and linter. A missing debugger or runtime shows up
    /// when it is needed (Debug, Run), not when a file opens.
    static let roles: Set<ToolRole> = [.languageServer, .formatter, .linter]

    /// The prompt for `path`, or nil when its language has no pack, nothing is missing, or the user turned the
    /// prompt off for this language (`dismissed`: the pack ids to leave alone).
    static func prompt(forFile path: String, store: LanguagePackStore, doctor: ToolchainDoctor,
                       dismissed: Set<String>) -> MissingToolsPrompt? {
        guard let pack = store.pack(forPath: path) else { return nil }
        if dismissed.contains(pack.id) { return nil }
        let missing = doctor.missing(for: pack, roles: roles)
        guard !missing.isEmpty else { return nil }
        return MissingToolsPrompt(packId: pack.id, packName: pack.name, tools: missing)
    }
}
