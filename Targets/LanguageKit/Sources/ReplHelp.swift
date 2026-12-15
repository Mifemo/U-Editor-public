import Foundation

/// A program to run with `ToolRunner`; `executable` is always absolute (`/usr/bin/env` finds the real tool on PATH).
public struct ReplToolCommand: Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    /// The program the user must have installed, for the install hint.
    public var tool: String

    public init(executable: String = "/usr/bin/env", arguments: [String], tool: String) {
        self.executable = executable
        self.arguments = arguments
        self.tool = tool
    }
}

/// One installed package of a language, as the Packages pane lists it.
public struct ReplPackage: Sendable, Equatable, Identifiable {
    public var name: String
    public var version: String
    public var id: String { name }

    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }
}

/// Help lookups and package lists for Python, R, Julia and Octave (Help and Packages panes). Pure command building and
/// parsing; the app runs the commands off the main thread.
public enum ReplHelp {
    /// Pack ids with help and package support.
    public static let languageIds = ["python", "r", "julia", "octave"]

    /// Topics are names such as `os.path` or `data.frame`; anything else is refused, since it ends up in code.
    public static func isSafeTopic(_ topic: String) -> Bool {
        guard !topic.isEmpty, topic.count <= 80 else { return false }
        return topic.unicodeScalars.allSatisfy { scalar in
            scalar == "_" || scalar == "." || ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
                || ("0"..."9").contains(scalar)
        }
    }

    private static func pythonPrefix(_ interpreter: PythonInterpreter?) -> [String] {
        guard let interpreter else { return ["python3"] }
        let parts = interpreter.launchPrefix(replacingTool: nil)
        return [parts.executable] + parts.arguments
    }

    /// The command that prints the help text of `topic`, or nil for an unsafe topic or unsupported language.
    public static func helpCommand(languageId: String, topic: String, interpreter: PythonInterpreter? = nil) -> ReplToolCommand? {
        guard isSafeTopic(topic) else { return nil }
        switch languageId {
        case "python":
            let prefix = pythonPrefix(interpreter)
            return ReplToolCommand(arguments: prefix + ["-m", "pydoc", topic], tool: prefix[0])
        case "r":
            let code = "tools::Rd2txt(utils:::.getHelpFile(utils::help(\"\(topic)\")), options = list(underline_titles = FALSE))"
            return ReplToolCommand(arguments: ["Rscript", "--vanilla", "-e", code], tool: "Rscript")
        case "julia":
            let code = "show(stdout, MIME(\"text/plain\"), Core.eval(Main, Meta.parse(\"@doc \(topic)\")))"
            return ReplToolCommand(arguments: ["julia", "--startup-file=no", "-e", code], tool: "julia")
        case "octave":
            return ReplToolCommand(arguments: ["octave", "--no-gui", "-q", "-f", "--eval", "help \(topic)"], tool: "octave")
        default:
            return nil
        }
    }

    /// The online documentation for `topic` (empty topic opens the start page), or nil without a known site.
    public static func docsURL(languageId: String, topic: String) -> URL? {
        let query = topic.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        switch languageId {
        case "python": return URL(string: query.isEmpty ? "https://docs.python.org/3/" : "https://docs.python.org/3/search.html?q=\(query)")
        case "r": return URL(string: query.isEmpty ? "https://www.rdocumentation.org/" : "https://www.rdocumentation.org/search?q=\(query)")
        case "julia": return URL(string: query.isEmpty ? "https://docs.julialang.org/en/v1/" : "https://docs.julialang.org/en/v1/search/?q=\(query)")
        case "octave": return URL(string: "https://docs.octave.org/latest/")
        default: return nil
        }
    }

    /// The command that lists installed packages (`pip list`, `installed.packages()`, `Pkg.dependencies()`, `pkg list`).
    public static func packagesCommand(languageId: String, interpreter: PythonInterpreter? = nil) -> ReplToolCommand? {
        switch languageId {
        case "python":
            let prefix = pythonPrefix(interpreter)
            return ReplToolCommand(arguments: prefix + ["-m", "pip", "list", "--format=json", "--disable-pip-version-check"],
                                   tool: prefix[0])
        case "r":
            let code = #"ip <- installed.packages(); cat(paste(ip[, "Package"], ip[, "Version"], sep = "\t"), sep = "\n")"#
            return ReplToolCommand(arguments: ["Rscript", "--vanilla", "-e", code], tool: "Rscript")
        case "julia":
            let code = #"import Pkg; for (_, p) in Pkg.dependencies(); if p.is_direct_dep; println(p.name, "\t", something(p.version, "")); end; end"#
            return ReplToolCommand(arguments: ["julia", "--startup-file=no", "-e", code], tool: "julia")
        case "octave":
            let code = #"x = pkg("list"); for i = 1:numel(x), printf("%s\t%s\n", x{i}.name, x{i}.version); end"#
            return ReplToolCommand(arguments: ["octave", "--no-gui", "-q", "-f", "--eval", code], tool: "octave")
        default:
            return nil
        }
    }

    /// Packages from the output of `packagesCommand`: pip's JSON, else lines of `name<TAB>version`. Sorted by name;
    /// lines that are neither (warnings) are skipped.
    public static func parsePackages(_ output: String) -> [ReplPackage] {
        struct Entry: Decodable { var name: String; var version: String }
        var packages: [ReplPackage] = []
        if let data = output.data(using: .utf8), let entries = try? JSONDecoder().decode([Entry].self, from: data) {
            packages = entries.map { ReplPackage(name: $0.name, version: $0.version) }
        } else {
            for line in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
                let cells = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                guard cells.count == 2 else { continue }
                let name = cells[0].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !name.contains(" ") else { continue }
                let version = cells[1].trimmingCharacters(in: .whitespaces)
                packages.append(ReplPackage(name: name, version: version == "nothing" ? "" : version))
            }
        }
        return packages.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Help text without terminal overstrike (`X<BS>X` bold, `_<BS>X` underline) and with trailing blanks trimmed.
    public static func cleanHelpText(_ text: String) -> String {
        var result = ""
        for character in text {
            if character == "\u{8}" {
                if !result.isEmpty { result.removeLast() }
            } else {
                result.append(character)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
