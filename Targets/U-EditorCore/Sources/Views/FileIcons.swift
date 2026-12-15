import SwiftUI

/// SF Symbol and tint for a file, chosen by its extension (used by the file tree and the tab bar).
enum FileIcons {
    static func symbol(forFileNamed name: String) -> String {
        let lower = name.lowercased()
        switch lower {
        case "package.swift", "makefile", "dockerfile", "cmakelists.txt", "gemfile", "podfile":
            return "hammer"
        case "jenkinsfile", "vagrantfile", "rakefile", "guardfile", "justfile", "brewfile", "procfile":
            return "hammer"
        case ".gitignore", ".gitattributes", ".gitmodules", ".dockerignore", ".npmignore":
            return "arrow.triangle.branch"
        case ".env", ".env.local", ".env.example", ".editorconfig", ".npmrc":
            return "gearshape"
        case "license", "license.md", "license.txt":
            return "checkmark.seal"
        default:
            break
        }
        switch (lower as NSString).pathExtension {
        case "swift": return "swift"
        case "md", "markdown", "txt", "rtf": return "doc.text"
        case "json", "yaml", "yml", "toml", "plist", "xml", "ini", "conf", "env": return "curlybraces"
        case "js", "jsx", "ts", "tsx", "mjs", "cjs": return "chevron.left.forwardslash.chevron.right"
        case "html", "htm", "css", "scss", "sass", "less", "vue", "svelte": return "globe"
        case "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "hpp", "cc", "m", "mm", "cs", "php", "lua", "dart", "scala":
            return "chevron.left.forwardslash.chevron.right"
        case "sh", "bash", "zsh", "fish", "ps1": return "terminal"
        case "tex", "bib", "sty", "cls": return "function"
        case "png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "ico", "tiff", "bmp": return "photo"
        case "pdf": return "doc.richtext"
        case "zip", "tar", "gz", "tgz", "xz", "7z", "rar": return "archivebox"
        case "mp3", "wav", "aiff", "m4a", "flac": return "waveform"
        case "mp4", "mov", "m4v", "avi", "mkv": return "film"
        case "csv", "tsv", "xlsx", "xls", "numbers": return "tablecells"
        case "sql", "db", "sqlite": return "cylinder"
        case "lock", "resolved": return "lock"
        case "ex", "exs", "erl", "hrl", "hs", "lhs", "ml", "mli", "clj", "cljs", "cljc", "edn", "nim", "zig", "jl", "r",
             "pl", "pm", "pas", "vb", "vbs", "fs", "fsx", "fsi", "ada", "adb", "ads", "d", "cr", "tcl", "groovy", "gradle",
             "kts", "asm", "s", "nasm", "f90", "f95", "f77", "for", "cob", "cbl", "cpy", "cu", "cuh", "wgsl", "glsl",
             "hlsl", "sol", "prisma", "elm", "purs", "coffee", "sv", "svh", "vhd", "vhdl", "pro", "prolog", "scm", "rkt",
             "el", "lisp", "lsp", "nix", "bas", "bat", "cmd", "awk", "v", "mojo", "ps":
            return "chevron.left.forwardslash.chevron.right"
        case "tf", "tfvars", "hcl", "cfg", "properties", "proto", "service", "timer", "socket", "mount", "slice", "swap":
            return "gearshape"
        case "rst", "adoc", "asciidoc", "org", "textile", "typ", "qmd", "rmd", "fountain":
            return "doc.text"
        case "dot", "gv", "puml", "plantuml", "mmd", "mermaid", "drawio":
            return "point.3.connected.trianglepath.dotted"
        case "diff", "patch": return "plusminus"
        case "log": return "list.bullet.rectangle"
        case "http", "rest", "graphql", "gql": return "network"
        case "jinja", "j2", "jinja2", "hbs", "handlebars", "liquid", "mustache", "tmpl": return "curlybraces"
        case "jsonl", "ndjson", "json5", "jsonc": return "curlybraces"
        case "mk", "mak", "cmake": return "hammer"
        default: return "doc"
        }
    }

    static func color(forFileNamed name: String) -> Color {
        switch (name.lowercased() as NSString).pathExtension {
        case "swift": return .orange
        case "md", "markdown": return .blue
        case "json", "yaml", "yml", "toml", "plist": return .purple
        case "js", "jsx", "mjs", "cjs": return .yellow
        case "ts", "tsx": return .blue
        case "html", "htm": return .orange
        case "css", "scss", "sass", "less": return .pink
        case "py": return .green
        case "rb": return .red
        case "go": return .cyan
        case "rs": return .orange
        case "java", "kt": return .red
        case "c", "h", "cpp", "hpp", "cc", "m", "mm": return .indigo
        case "sh", "bash", "zsh": return .green
        case "tex", "bib": return .teal
        case "png", "jpg", "jpeg", "gif", "svg", "webp": return .mint
        case "pdf": return .red
        default: return .secondary
        }
    }

    /// Human-readable name of a language id (status bar).
    static func languageName(for languageId: String?) -> String {
        guard let id = languageId?.lowercased(), !id.isEmpty else { return "Plain Text" }
        let names: [String: String] = [
            "swift": "Swift", "markdown": "Markdown", "md": "Markdown", "python": "Python", "javascript": "JavaScript",
            "typescript": "TypeScript", "json": "JSON", "yaml": "YAML", "yml": "YAML", "html": "HTML", "css": "CSS",
            "c": "C", "cpp": "C++", "objc": "Objective-C", "java": "Java", "kotlin": "Kotlin", "go": "Go",
            "rust": "Rust", "ruby": "Ruby", "shell": "Shell", "sql": "SQL", "latex": "LaTeX", "tex": "LaTeX",
            "xml": "XML", "csharp": "C#", "php": "PHP", "lua": "Lua", "toml": "TOML", "text": "Plain Text",
            "plain": "Plain Text", "dart": "Dart", "elixir": "Elixir", "erlang": "Erlang", "haskell": "Haskell",
            "ocaml": "OCaml", "fsharp": "F#", "vbnet": "VB.NET", "scala": "Scala", "r": "R", "perl": "Perl",
            "powershell": "PowerShell", "dockerfile": "Dockerfile", "github-actions": "GitHub Actions",
            "gitignore": "gitignore", "graphql": "GraphQL", "cmake": "CMake", "terraform": "Terraform", "zig": "Zig",
            "julia": "Julia", "matlab": "MATLAB", "groovy": "Groovy", "clojure": "Clojure", "json5": "JSON5",
            "jsonc": "JSON with Comments", "ndjson": "NDJSON", "gcode": "G-code", "emacs-lisp": "Emacs Lisp",
            "plain-tex": "Plain TeX", "nim": "Nim", "svelte": "Svelte", "vue": "Vue"
        ]
        return names[id] ?? id.capitalized
    }
}
