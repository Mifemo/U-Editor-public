import Foundation

/// A command people run in a project (Product ▸ Run Task…).
struct ProjectTask: Equatable, Identifiable, Sendable {
    var name: String
    var command: String
    /// Working directory relative to the project (nil: the project folder).
    var cwd: String?
    /// Where the task comes from ("tasks.json", "npm", "make", …).
    var source: String

    var id: String { source + ":" + name }
}

/// Finds the tasks of a project: `.ueditor/tasks.json`, VS Code's `.vscode/tasks.json`, `package.json` scripts and
/// Makefile targets.
enum ProjectTasks {
    static let fileName = ".ueditor/tasks.json"

    static let template = """
    {
      "tasks": [
        { "name": "Build", "command": "make" },
        { "name": "Test", "command": "make test" },
        { "name": "Serve docs", "command": "python3 -m http.server 8000", "cwd": "docs" }
      ]
    }

    """

    static func load(projectRoot: String) -> [ProjectTask] {
        let root = URL(fileURLWithPath: projectRoot)
        var tasks: [ProjectTask] = []
        if let data = try? Data(contentsOf: root.appendingPathComponent(fileName)) {
            tasks += ueditorTasks(from: data)
        }
        if let data = try? Data(contentsOf: root.appendingPathComponent(".vscode/tasks.json")) {
            tasks += vscodeTasks(from: data)
        }
        if let data = try? Data(contentsOf: root.appendingPathComponent("package.json")) {
            let runner = FileManager.default.fileExists(atPath: root.appendingPathComponent("pnpm-lock.yaml").path) ? "pnpm"
                : FileManager.default.fileExists(atPath: root.appendingPathComponent("yarn.lock").path) ? "yarn" : "npm run"
            tasks += npmTasks(from: data, runner: runner)
        }
        for name in ["Makefile", "makefile", "GNUmakefile"] {
            if let text = try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8) {
                tasks += makeTasks(from: text)
                break
            }
        }
        tasks += EcosystemDetector.allTasks(projectRoot: projectRoot)
        return tasks
    }

    // MARK: Parsers

    private struct UEditorFile: Decodable {
        struct Task: Decodable { let name: String; let command: String; let cwd: String? }
        let tasks: [Task]
    }

    static func ueditorTasks(from data: Data) -> [ProjectTask] {
        guard let file = try? JSONDecoder().decode(UEditorFile.self, from: strippingComments(data)) else { return [] }
        return file.tasks.map { ProjectTask(name: $0.name, command: $0.command, cwd: $0.cwd, source: "tasks.json") }
    }

    private struct VSCodeFile: Decodable {
        struct Options: Decodable { let cwd: String? }
        struct Task: Decodable {
            let label: String?
            let command: String?
            let args: [String]?
            let options: Options?
        }
        let tasks: [Task]?
    }

    /// Shell and process tasks of `.vscode/tasks.json` (comments allowed; `${workspaceFolder}` becomes the project).
    static func vscodeTasks(from data: Data) -> [ProjectTask] {
        guard let file = try? JSONDecoder().decode(VSCodeFile.self, from: strippingComments(data)) else { return [] }
        return (file.tasks ?? []).compactMap { task in
            guard let command = task.command else { return nil }
            let line = ([command] + (task.args ?? []).map { $0.contains(" ") ? "'\($0)'" : $0 }).joined(separator: " ")
            let cwd = task.options?.cwd?
                .replacingOccurrences(of: "${workspaceFolder}/", with: "")
                .replacingOccurrences(of: "${workspaceFolder}", with: "")
            return ProjectTask(name: task.label ?? command, command: line.replacingOccurrences(of: "${workspaceFolder}", with: "."),
                               cwd: cwd?.isEmpty == true ? nil : cwd, source: "VS Code")
        }
    }

    private struct PackageJSON: Decodable { let scripts: [String: String]? }

    static func npmTasks(from data: Data, runner: String = "npm run") -> [ProjectTask] {
        guard let package = try? JSONDecoder().decode(PackageJSON.self, from: data) else { return [] }
        return (package.scripts ?? [:]).keys.sorted().map {
            ProjectTask(name: $0, command: "\(runner) \($0)", cwd: nil, source: runner.components(separatedBy: " ")[0])
        }
    }

    /// Explicit targets of a Makefile (no pattern rules, variables or special targets).
    static func makeTasks(from text: String) -> [ProjectTask] {
        var seen = Set<String>()
        var tasks: [ProjectTask] = []
        for line in text.components(separatedBy: "\n") {
            guard let first = line.first, first != "\t", first != " ", first != "#", first != "." else { continue }
            guard let colon = line.firstIndex(of: ":"), line[line.index(after: colon)...].first != "=" else { continue }
            for target in line[..<colon].split(separator: " ").map(String.init)
            where !target.contains("%") && !target.contains("$") && !target.contains("=") && !target.contains("/") {
                if seen.insert(target).inserted {
                    tasks.append(ProjectTask(name: target, command: "make \(target)", cwd: nil, source: "make"))
                }
            }
        }
        return tasks
    }

    /// JSON with `//` line comments, `/* */` block comments and trailing commas (VS Code style) made plain.
    static func strippingComments(_ data: Data) -> Data {
        guard let text = String(data: data, encoding: .utf8) else { return data }
        var result = ""
        var inString = false, escaped = false
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            let next = text.index(after: index) < text.endIndex ? text[text.index(after: index)] : nil
            if inString {
                result.append(char)
                if escaped { escaped = false } else if char == "\\" { escaped = true } else if char == "\"" { inString = false }
            } else if char == "\"" {
                inString = true
                result.append(char)
            } else if char == "/", next == "/" {
                while index < text.endIndex, text[index] != "\n" { index = text.index(after: index) }
                continue
            } else if char == "/", next == "*" {
                index = text.index(index, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                while index < text.endIndex {
                    if text[index] == "*", text.index(after: index) < text.endIndex, text[text.index(after: index)] == "/" {
                        index = text.index(index, offsetBy: 2)
                        break
                    }
                    index = text.index(after: index)
                }
                continue
            } else {
                result.append(char)
            }
            index = text.index(after: index)
        }
        // Trailing commas before } or ].
        let cleaned = result.replacingOccurrences(of: #",(\s*[}\]])"#, with: "$1", options: .regularExpression)
        return Data(cleaned.utf8)
    }
}
