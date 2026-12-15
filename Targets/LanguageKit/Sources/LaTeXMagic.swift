import Foundation

/// TeXShop/TeXstudio style magic comments at the top of a `.tex` file (`% !TEX program = xelatex`, `% !TEX root = ../main.tex`).
public struct LaTeXMagicComments: Sendable, Equatable {
    /// `% !TEX program = …` (also `TS-program`), lowercased.
    public var program: String?
    /// `% !TEX root = …`, as written (relative to the file's folder unless absolute).
    public var root: String?

    public init(program: String? = nil, root: String? = nil) {
        self.program = program
        self.root = root
    }

    /// Engines `program` may name.
    public static let engines: [String] = ["lualatex", "xelatex", "pdflatex", "latex", "latexmk"]

    /// Reads the magic comments in the first `lineLimit` lines of `source`.
    public static func parse(_ source: String, lineLimit: Int = 20) -> LaTeXMagicComments {
        var result = LaTeXMagicComments()
        var seen = 0
        // "\r\n" is one Character in Swift, so fold it first or CRLF files would not split into lines.
        for rawLine in source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            seen += 1
            if seen > lineLimit { break }
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("%") else { continue }
            var body = String(line.drop(while: { $0 == "%" || $0 == " " }))
            guard body.lowercased().hasPrefix("!tex") else { continue }
            body = String(body.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            guard let equals = body.firstIndex(of: "=") else { continue }
            let key = body[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = body[body.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.isEmpty { continue }
            switch key {
            case "program", "ts-program":
                if result.program == nil { result.program = value.lowercased() }
            case "root":
                if result.root == nil { result.root = value }
            default:
                break
            }
        }
        return result
    }
}

/// Finds the main file of a multi-file LaTeX project.
public enum LaTeXRoot {
    /// A `.tex` file of the project folder, with its text.
    public struct Candidate: Sendable, Equatable {
        public var path: String
        public var text: String
        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    /// The file to compile for `path`: the magic comment's root; else the file itself when it has `\documentclass`;
    /// else a candidate that has `\documentclass` and `\input`/`\include`s this file; else `path`.
    public static func detect(path: String, source: String, candidates: [Candidate]) -> String {
        if let root = LaTeXMagicComments.parse(source).root {
            return resolve(root, relativeTo: path)
        }
        if source.contains("\\documentclass") { return path }
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        for candidate in candidates.sorted(by: { $0.path < $1.path }) where candidate.path != path {
            guard candidate.text.contains("\\documentclass") else { continue }
            if includes(candidate.text, name: name) { return candidate.path }
        }
        return path
    }

    /// Resolves `root` against the folder of `path`, folding `.` and `..`.
    public static func resolve(_ root: String, relativeTo path: String) -> String {
        let full = root.hasPrefix("/") ? root : ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(root)
        var parts: [String] = []
        for part in full.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(String(part))
        }
        return "/" + parts.joined(separator: "/")
    }

    /// True when `text` has `\input{…name}`, `\include{…name}` or `\subfile{…name}` (with or without `.tex`).
    static func includes(_ text: String, name: String) -> Bool {
        for command in ["\\input", "\\include", "\\subfile"] {
            var search = text.startIndex..<text.endIndex
            while let r = text.range(of: command, range: search) {
                search = r.upperBound..<text.endIndex
                guard text[r.upperBound...].first == "{", let close = text[r.upperBound...].firstIndex(of: "}") else { continue }
                var target = String(text[text.index(after: r.upperBound)..<close])
                if target.hasSuffix(".tex") { target = String(target.dropLast(4)) }
                if (target as NSString).lastPathComponent == name { return true }
            }
        }
        return false
    }
}
