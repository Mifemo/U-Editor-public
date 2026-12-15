import Foundation

// MARK: - Roles

/// What an external tool does for a language.
public enum ToolRole: String, Codable, Sendable, CaseIterable, Equatable {
    case languageServer, debugger, formatter, linter, runtime

    /// Title Case name for tables and menus.
    public var title: String {
        switch self {
        case .languageServer: return "Language Server"
        case .debugger: return "Debugger"
        case .formatter: return "Formatter"
        case .linter: return "Linter"
        case .runtime: return "Run and Build"
        }
    }
}

// MARK: - Rows

/// What to tell someone about installing a tool: the text to show or copy, and whether it is a shell command (as
/// opposed to an instruction such as "download from github.com/...").
public struct InstallAdvice: Sendable, Equatable {
    public let text: String
    public let isCommand: Bool

    public init(text: String, isCommand: Bool) {
        self.text = text
        self.isCommand = isCommand
    }
}

/// One tool a language pack needs, and whether it is installed.
public struct ToolchainRow: Sendable, Equatable, Identifiable, Encodable {
    public let packId: String
    public let packName: String
    public let role: ToolRole
    /// The executable the pack asks for.
    public let tool: String
    /// Other executables that serve as well (a language server's `alternatives`).
    public let alternatives: [String]
    /// The executable that was found (`tool` or one of `alternatives`), or nil when none is installed.
    public let foundName: String?
    public let path: String?
    /// The pack's install hint for this platform, as written in the pack.
    public let installHint: String?

    public init(packId: String, packName: String, role: ToolRole, tool: String, alternatives: [String] = [],
                foundName: String? = nil, path: String? = nil, installHint: String? = nil) {
        self.packId = packId
        self.packName = packName
        self.role = role
        self.tool = tool
        self.alternatives = alternatives
        self.foundName = foundName
        self.path = path
        self.installHint = installHint
    }

    public var id: String { packId + "/" + role.rawValue + "/" + tool }

    public var isInstalled: Bool { path != nil }

    /// The install hint cleaned up for copying; nil when the pack has none.
    public var install: InstallAdvice? {
        guard let installHint, !installHint.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ToolchainDoctor.advice(fromHint: installHint)
    }
}

// MARK: - Doctor

/// Checks which of the external tools named by the language packs are installed (Settings ▸ Languages and
/// `u-editor doctor`). Foundation only; the lookups go through a `ToolProbe`.
public struct ToolchainDoctor: Sendable {
    public let probe: ToolProbe

    public init(probe: ToolProbe = ToolProbe.shared) {
        self.probe = probe
    }

    /// The tools of one pack with their status, in role order. A run, build or test command adds a `runtime` row
    /// for its first word (`cargo`, `python3`) unless a row for the same tool exists already.
    public func rows(for pack: LanguagePack) -> [ToolchainRow] {
        var rows: [ToolchainRow] = []
        if let lsp = pack.lsp, !lsp.cmd.isEmpty {
            rows.append(row(pack, .languageServer, lsp.cmd, lsp.alternatives, lsp.install))
        }
        if let dap = pack.dap, !dap.cmd.isEmpty {
            rows.append(row(pack, .debugger, dap.cmd, [], dap.install))
        }
        if let format = pack.format, !format.cmd.isEmpty {
            rows.append(row(pack, .formatter, format.cmd, [], format.install))
        }
        if let lint = pack.lint, !lint.cmd.isEmpty {
            rows.append(row(pack, .linter, lint.cmd, [], lint.install))
        }
        var known = Set(rows.map { $0.tool })
        for line in [pack.run, pack.build, pack.test] {
            if let tool = ToolchainDoctor.runtimeTool(in: line), known.insert(tool).inserted {
                rows.append(row(pack, .runtime, tool, [], nil))
            }
        }
        return rows
    }

    /// The rows of every pack in `store` that names a tool, sorted by language name.
    public func rows(in store: LanguagePackStore = LanguagePackStore.shared) -> [ToolchainRow] {
        let packs = store.packs.sorted {
            let order = $0.name.caseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        return packs.flatMap { rows(for: $0) }
    }

    /// The tools of `pack` with one of `roles` that are not installed.
    public func missing(for pack: LanguagePack,
                        roles: Set<ToolRole> = [.languageServer, .formatter, .linter]) -> [ToolchainRow] {
        rows(for: pack).filter { roles.contains($0.role) && !$0.isInstalled }
    }

    private func row(_ pack: LanguagePack, _ role: ToolRole, _ tool: String, _ alternatives: [String],
                     _ install: LanguagePack.Install?) -> ToolchainRow {
        var foundName: String?
        var path: String?
        if let hit = probe.firstInstalled(of: [tool] + alternatives) {
            foundName = hit.name
            path = hit.path
        }
        return ToolchainRow(packId: pack.id, packName: pack.name, role: role, tool: tool, alternatives: alternatives,
                            foundName: foundName, path: path, installHint: install?.current)
    }

    // MARK: Text helpers

    /// Words that start a shell command which installs something.
    private static let installerWords: Set<String> = [
        "brew", "npm", "pnpm", "yarn", "bun", "pip", "pip3", "pipx", "uv", "python", "python3", "cargo", "go", "gem",
        "dotnet", "rustup", "sudo", "apt", "apt-get", "dnf", "pacman", "snap", "opam", "cabal", "stack", "ghcup",
        "luarocks", "dart", "mix", "xcode-select", "nimble", "nix", "raco", "cs", "cpanm", "cpan", "julia", "alr",
        "conda", "mamba", "composer", "gh", "flutter",
    ]

    /// Turns an install hint into text to copy. A trailing remark after two spaces and a bracket
    /// (`brew install x  (or: apt install x)`) is dropped; `isCommand` says whether what is left starts with a
    /// package manager rather than being an instruction.
    public static func advice(fromHint hint: String) -> InstallAdvice {
        var text = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let remark = text.range(of: "  (") {
            text = String(text[text.startIndex..<remark.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        let first = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        return InstallAdvice(text: text, isCommand: installerWords.contains(first))
    }

    /// Words that are part of the shell, not tools to install.
    private static let shellBuiltins: Set<String> = [
        "cd", "echo", "exit", "export", "set", "source", "eval", "exec", "true", "false", "test", "[", ".", ":", "pwd",
        "printf",
    ]

    /// The executable a command line starts with (`cargo` for `cargo run`, `python3` for `FOO=1 python3 ${file}`),
    /// or nil for shell built-ins, paths and anything with shell syntax in the first word.
    public static func runtimeTool(in commandLine: String?) -> String? {
        guard let commandLine else { return nil }
        var words = commandLine.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        // Leading VAR=value assignments.
        while let first = words.first, first.contains("="), !first.hasPrefix("-"), !first.contains("/") {
            words.removeFirst()
        }
        guard let word = words.first, !word.isEmpty else { return nil }
        let forbidden = CharacterSet(charactersIn: "/$'\"`(){}<>|&;~*?\\")
        if word.rangeOfCharacter(from: forbidden) != nil { return nil }
        if shellBuiltins.contains(word) { return nil }
        return word
    }

    // MARK: Reports

    /// A plain-text table of `rows` for the terminal: one line per tool with a status word, the path or the install
    /// hint. With `onlyMissing`, installed tools are left out.
    public static func report(rows: [ToolchainRow], onlyMissing: Bool = false) -> String {
        let shown = onlyMissing ? rows.filter { !$0.isInstalled } : rows
        guard !shown.isEmpty else {
            return onlyMissing ? "All tools are installed." : "No tools to check."
        }
        let languageWidth = shown.map { $0.packName.count }.max() ?? 0
        let roleWidth = shown.map { $0.role.title.count }.max() ?? 0
        let toolWidth = shown.map { $0.tool.count }.max() ?? 0
        var lines: [String] = []
        for row in shown {
            var line = pad(row.packName, languageWidth) + "  " + pad(row.role.title, roleWidth) + "  "
                + pad(row.tool, toolWidth) + "  "
            if let path = row.path {
                line += "found    " + path
            } else {
                line += "missing"
                if let advice = row.install { line += "  " + advice.text }
            }
            lines.append(line)
        }
        let installed = shown.filter { $0.isInstalled }.count
        lines.append("")
        lines.append("\(installed) of \(shown.count) tools installed.")
        return lines.joined(separator: "\n")
    }

    /// The rows as JSON (keys sorted), for scripts.
    public static func json(rows: [ToolchainRow]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(rows) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
    }
}
