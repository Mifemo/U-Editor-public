import Foundation

/// Values for the variables in run, build, test, lint and docs templates:
/// `${file}` (path), `${fileDir}`, `${fileBase}` (name with extension), `${fileBasenameNoExtension}`,
/// `${workspace}` (project folder), `${workspaceBase}` (its name), `${word}` (word at the caret) and
/// `${selection}`. Unknown variables are left as they are; variables without a value expand to nothing.
public struct TaskVariables: Sendable, Equatable {
    public var file: String?
    public var workspace: String?
    public var word: String
    public var selection: String

    public init(file: String? = nil, workspace: String? = nil, word: String = "", selection: String = "") {
        self.file = file
        self.workspace = workspace
        self.word = word
        self.selection = selection
    }

    /// Variable name (without `${}`) to value.
    public var values: [String: String] {
        var result: [String: String] = [
            "file": "",
            "fileDir": "",
            "fileBase": "",
            "fileBasenameNoExtension": "",
            "workspace": workspace ?? "",
            "workspaceBase": workspace.map { TaskVariables.lastComponent($0) } ?? "",
            "word": word,
            "selection": selection,
        ]
        if let file {
            let base = TaskVariables.lastComponent(file)
            result["file"] = file
            result["fileBase"] = base
            result["fileDir"] = TaskVariables.directory(of: file)
            result["fileBasenameNoExtension"] = TaskVariables.removingExtension(base)
        }
        return result
    }

    // MARK: Expansion

    /// `template` with every known variable replaced by its value, as it is.
    public func expand(_ template: String) -> String {
        substitute(template, values: values, transform: { $0 })
    }

    /// Every element of `arguments` expanded (for process arguments, which need no quoting).
    public func expand(_ arguments: [String]) -> [String] {
        let values = self.values
        return arguments.map { substitute($0, values: values, transform: { $0 }) }
    }

    /// `template` for a shell command line: every value is single-quoted, so paths with spaces or quotes are safe.
    /// With `fileRelativeToDirectory`, `${file}` is the file's name only (for commands run in the file's folder;
    /// a name starting with `-` gets `./` so it is not read as an option).
    public func expandForShell(_ template: String, fileRelativeToDirectory: Bool = false) -> String {
        var values = self.values
        if fileRelativeToDirectory, let file {
            let name = TaskVariables.lastComponent(file)
            values["file"] = name.hasPrefix("-") ? "./" + name : name
        }
        return substitute(template, values: values, transform: { TaskVariables.shellQuote($0) })
    }

    /// `text` in single quotes for a POSIX shell.
    public static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: Helpers

    /// One pass over `template`, so a value that itself contains `${...}` is not expanded again.
    private func substitute(_ template: String, values: [String: String], transform: (String) -> String) -> String {
        guard template.contains("${") else { return template }
        var result = ""
        var rest = Substring(template)
        while let open = rest.range(of: "${") {
            result += rest[rest.startIndex..<open.lowerBound]
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.firstIndex(of: "}") else {
                result += rest[open.lowerBound...]
                return result
            }
            let name = String(afterOpen[afterOpen.startIndex..<close])
            if let value = values[name] {
                result += transform(value)
            } else {
                result += "${" + name + "}"
            }
            rest = afterOpen[afterOpen.index(after: close)...]
        }
        result += rest
        return result
    }

    static func lastComponent(_ path: String) -> String {
        var trimmed = Substring(path)
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed = trimmed.dropLast() }
        guard let slash = trimmed.lastIndex(of: "/") else { return String(trimmed) }
        return String(trimmed[trimmed.index(after: slash)...])
    }

    static func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "." }
        if slash == path.startIndex { return "/" }
        return String(path[path.startIndex..<slash])
    }

    static func removingExtension(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        return String(name[name.startIndex..<dot])
    }
}
