import Foundation

/// Starter documents produced by the `markdown-preview scaffold` command (and
/// reusable by the app's "New from Template…" flows).
///
/// Each template renders to a single file; `fileExtension` tells the caller
/// what to name it.
public enum DocumentTemplates {

    /// A scaffolded document: the file extension to use and its contents.
    public struct Template {
        public let fileExtension: String
        public let contents: String
    }

    /// All template identifiers, for help text and validation.
    public static let available = ["readme", "article", "report", "notes", "letter", "beamer"]

    /// Build the template `kind` for a document titled `title`.
    /// Returns `nil` for an unknown kind.
    public static func make(kind: String, title: String) -> Template? {
        let safeTitle = title.isEmpty ? "Untitled" : title
        switch kind.lowercased() {
        case "readme":   return Template(fileExtension: "md",  contents: readme(safeTitle))
        case "article":  return Template(fileExtension: "md",  contents: article(safeTitle))
        case "report":   return Template(fileExtension: "md",  contents: report(safeTitle))
        case "notes":    return Template(fileExtension: "md",  contents: notes(safeTitle))
        case "letter":   return Template(fileExtension: "tex", contents: letter(safeTitle))
        case "beamer":   return Template(fileExtension: "tex", contents: beamer(safeTitle))
        default:         return nil
        }
    }

    // MARK: - Markdown templates

    private static func readme(_ title: String) -> String {
        """
        # \(title)

        One-line description of the project.

        ## Features

        - Feature one
        - Feature two

        ## Installation

        ```bash
        # how to install
        ```

        ## Usage

        ```bash
        # how to use
        ```

        ## License

        MIT
        """
    }

    private static func article(_ title: String) -> String {
        """
        ---
        title: \(title)
        author: Your Name
        date: \(today())
        ---

        # \(title)

        ## Introduction

        Start writing here.

        ## Conclusion

        Wrap up here.
        """
    }

    private static func report(_ title: String) -> String {
        """
        ---
        title: \(title)
        author: Your Name
        date: \(today())
        ---

        # \(title)

        ## Summary

        A short abstract of the report.

        ## Background

        ## Findings

        1. First finding
        2. Second finding

        ## Recommendations

        ## Appendix
        """
    }

    private static func notes(_ title: String) -> String {
        """
        # \(title)

        _\(today())_

        ## Key points

        -

        ## To do

        - [ ]
        """
    }

    // MARK: - LaTeX templates

    private static func letter(_ title: String) -> String {
        """
        \\documentclass{letter}
        \\usepackage[utf8]{inputenc}
        \\signature{Your Name}
        \\address{Your Address}
        \\begin{document}

        \\begin{letter}{Recipient Address}
        \\opening{Dear Recipient,}

        % \(title)
        Write the body of your letter here.

        \\closing{Sincerely,}
        \\end{letter}

        \\end{document}
        """
    }

    private static func beamer(_ title: String) -> String {
        """
        \\documentclass{beamer}
        \\usepackage[utf8]{inputenc}
        \\title{\(title)}
        \\author{Your Name}
        \\date{\(today())}

        \\begin{document}

        \\frame{\\titlepage}

        \\begin{frame}{Outline}
        \\tableofcontents
        \\end{frame}

        \\section{Introduction}
        \\begin{frame}{Introduction}
        \\begin{itemize}
            \\item First point
            \\item Second point
        \\end{itemize}
        \\end{frame}

        \\end{document}
        """
    }

    // MARK: - Helpers

    private static func today() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }
}
