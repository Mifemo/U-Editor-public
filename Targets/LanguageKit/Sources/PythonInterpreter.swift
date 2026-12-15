import Foundation

/// A Python interpreter the project can use: a virtual environment, conda environment, uv or Poetry project, or the
/// system Python. The choice drives the Python pack's run command and REPL.
public struct PythonInterpreter: Codable, Sendable, Equatable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case venv, conda, uv, poetry, system
    }

    public var kind: Kind
    /// The interpreter program: an absolute path, or a name such as `python3` (system). Unused for uv and Poetry.
    public var path: String
    /// Menu title, e.g. ".venv (Python)" or "uv Project".
    public var label: String

    public var id: String { kind.rawValue + ":" + path }

    public init(kind: Kind, path: String, label: String) {
        self.kind = kind
        self.path = path
        self.label = label
    }

    /// The program and arguments that start Python (or `tool` instead when given).
    public func launchPrefix(replacingTool tool: String?) -> (executable: String, arguments: [String]) {
        switch kind {
        case .uv: return ("uv", ["run", "python"])
        case .poetry: return ("poetry", ["run", "python"])
        case .venv, .conda, .system: return (tool ?? path, [])
        }
    }

    /// Where `tool` (ipython, pytest, …) lives next to this interpreter, or nil when that can't be known (uv and Poetry
    /// run tools through their own commands).
    public func siblingTool(_ tool: String) -> String? {
        switch kind {
        case .uv, .poetry: return nil
        case .system: return tool
        case .venv, .conda:
            return (path as NSString).deletingLastPathComponent + "/" + tool
        }
    }

    /// `command` (a shell line such as `python3 'a.py'`) with its leading `python3`/`python` replaced by this interpreter.
    public func rewriting(runCommand command: String) -> String {
        let words = command.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = words.first, first == "python3" || first == "python" else { return command }
        let rest = words.count > 1 ? " " + words[1] : ""
        let prefix = launchPrefix(replacingTool: nil)
        let head = ([prefix.executable] + prefix.arguments).map { TaskVariables.shellQuote($0) }.joined(separator: " ")
        return head + rest
    }
}

/// Finds the Python interpreters of a project and of the machine. Pure: the caller supplies the file system queries.
public enum PythonInterpreterDetector {
    static let projectEnvironmentFolders = [".venv", "venv", "env"]

    /// - Parameters:
    ///   - projectRoot: The project folder, if any.
    ///   - environment: Process environment (`VIRTUAL_ENV`, `CONDA_PREFIX`).
    ///   - home: The home folder, where conda distributions keep their environments.
    ///   - fileExists: Does a file exist at this path?
    ///   - listDirectory: Names in a folder (empty when it does not exist).
    public static func detect(projectRoot: String?, environment: [String: String], home: String,
                              fileExists: (String) -> Bool, listDirectory: (String) -> [String]) -> [PythonInterpreter] {
        var found: [PythonInterpreter] = []
        func add(_ interpreter: PythonInterpreter) {
            if !found.contains(where: { $0.id == interpreter.id }) { found.append(interpreter) }
        }

        if let root = projectRoot, !root.isEmpty {
            for folder in projectEnvironmentFolders {
                let python = "\(root)/\(folder)/bin/python"
                if fileExists(python) { add(PythonInterpreter(kind: .venv, path: python, label: "\(folder) (Virtual Environment)")) }
            }
            if fileExists("\(root)/uv.lock") { add(PythonInterpreter(kind: .uv, path: "", label: "uv Project")) }
            if fileExists("\(root)/poetry.lock") { add(PythonInterpreter(kind: .poetry, path: "", label: "Poetry Project")) }
        }
        if let venv = environment["VIRTUAL_ENV"], !venv.isEmpty, fileExists(venv + "/bin/python") {
            add(PythonInterpreter(kind: .venv, path: venv + "/bin/python",
                                  label: (venv as NSString).lastPathComponent + " (Active Environment)"))
        }
        if let prefix = environment["CONDA_PREFIX"], !prefix.isEmpty, fileExists(prefix + "/bin/python") {
            add(PythonInterpreter(kind: .conda, path: prefix + "/bin/python",
                                  label: (prefix as NSString).lastPathComponent + " (Conda)"))
        }
        for base in ["miniconda3", "anaconda3", "miniforge3", "mambaforge", "opt/anaconda3"] {
            let envs = "\(home)/\(base)/envs"
            for name in listDirectory(envs).sorted() where fileExists("\(envs)/\(name)/bin/python") {
                add(PythonInterpreter(kind: .conda, path: "\(envs)/\(name)/bin/python", label: "\(name) (Conda)"))
            }
        }
        add(PythonInterpreter(kind: .system, path: "python3", label: "System Python"))
        return found
    }
}
