import Foundation
import MarkdownCore

/// Starter documents for File ▸ New From Template… and the start screen (ported from Xcode-Markdown's
/// new-document formats plus `MarkdownCore.DocumentTemplates`).
struct NewFileTemplate: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        /// Files from the user's template folders (`.templates` in the project, Application Support).
        case mine = "My Templates"
        case documents = "Documents"
        case code = "Code"
        case starters = "Starters"
    }

    let id: String
    let title: String
    let subtitle: String
    let fileExtension: String
    let symbol: String
    let category: Category
    let contents: String

    static let all: [NewFileTemplate] = documents + code + starters

    /// The user's template folder in Application Support.
    static var userTemplatesFolder: String {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("U-Editor/Templates", isDirectory: true).path
    }

    /// Templates from `<project>/.templates` and the user's template folder, with `{{date}}`, `{{time}}`,
    /// `{{weekday}}` and `{{title}}` filled in.
    static func userTemplates(projectRoot: String?, date: Date = Date()) -> [NewFileTemplate] {
        var folders = [userTemplatesFolder]
        if let projectRoot, !projectRoot.isEmpty {
            folders.insert((projectRoot as NSString).appendingPathComponent(".templates"), at: 0)
        }
        return folders.flatMap(NoteTemplates.templates(in:)).compactMap { path -> NewFileTemplate? in
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let ext = (path as NSString).pathExtension.lowercased()
            return NewFileTemplate(id: "user:" + path, title: name, subtitle: (path as NSString).abbreviatingWithTildeInPath,
                                   fileExtension: ext == "markdown" ? "md" : ext, symbol: "doc.badge.gearshape",
                                   category: .mine, contents: NoteTemplates.expand(text, title: name, date: date))
        }
    }

    static var `default`: NewFileTemplate { documents[0] }

    static func template(id: String) -> NewFileTemplate? { all.first { $0.id == id } }

    /// The template for a bare extension ("md", "py"…), used by "New File" with the default extension setting.
    static func template(forExtension ext: String) -> NewFileTemplate? {
        all.first { $0.fileExtension == ext.lowercased() && $0.id.hasPrefix("blank-") }
            ?? all.first { $0.fileExtension == ext.lowercased() }
    }

    private static func core(_ kind: String, title: String) -> String {
        DocumentTemplates.make(kind: kind, title: title)?.contents ?? ""
    }

    static let documents: [NewFileTemplate] = [
        NewFileTemplate(id: "blank-md", title: "Markdown", subtitle: "Empty Markdown document", fileExtension: "md",
                        symbol: "doc.text", category: .documents, contents: "# Untitled\n\n"),
        NewFileTemplate(id: "readme", title: "README", subtitle: "Project readme with install and usage", fileExtension: "md",
                        symbol: "book", category: .documents, contents: core("readme", title: "Project")),
        NewFileTemplate(id: "article", title: "Article", subtitle: "Title, abstract, sections, references", fileExtension: "md",
                        symbol: "newspaper", category: .documents, contents: core("article", title: "Article")),
        NewFileTemplate(id: "report", title: "Report", subtitle: "Summary, findings, recommendations", fileExtension: "md",
                        symbol: "chart.bar.doc.horizontal", category: .documents, contents: core("report", title: "Report")),
        NewFileTemplate(id: "notes", title: "Meeting Notes", subtitle: "Attendees, agenda, action items", fileExtension: "md",
                        symbol: "list.bullet.rectangle", category: .documents, contents: core("notes", title: "Notes")),
        NewFileTemplate(id: "calc", title: "Calculation Sheet", subtitle: "Budget with live results", fileExtension: "md",
                        symbol: "function", category: .documents, contents: """
                        # Budget

                        Type an expression ending in `=` to see its result: (12 + 8) * 1.19 =

                        ```calc
                        rent = 950
                        food = 320
                        transport = 85
                        total
                        ```

                        | Item | Amount |
                        |------|-------:|
                        | Rent | 950 |
                        | Food | 320 |
                        | **Total** | =SUM(above) |

                        """),
        NewFileTemplate(id: "blank-tex", title: "LaTeX", subtitle: "Article with packages and math", fileExtension: "tex",
                        symbol: "function", category: .documents, contents: """
                        \\documentclass[11pt]{article}
                        \\usepackage[utf8]{inputenc}
                        \\usepackage{amsmath, amssymb, graphicx, hyperref}

                        \\title{Untitled}
                        \\author{}
                        \\date{\\today}

                        \\begin{document}
                        \\maketitle

                        \\section{Introduction}


                        \\end{document}

                        """),
        NewFileTemplate(id: "letter", title: "LaTeX Letter", subtitle: "Formal letter", fileExtension: "tex",
                        symbol: "envelope", category: .documents, contents: core("letter", title: "Letter")),
        NewFileTemplate(id: "beamer", title: "LaTeX Slides", subtitle: "Beamer presentation", fileExtension: "tex",
                        symbol: "rectangle.on.rectangle", category: .documents, contents: core("beamer", title: "Presentation")),
        NewFileTemplate(id: "blank-html", title: "HTML", subtitle: "HTML5 page", fileExtension: "html",
                        symbol: "globe", category: .documents, contents: """
                        <!DOCTYPE html>
                        <html lang="en">
                        <head>
                          <meta charset="UTF-8">
                          <meta name="viewport" content="width=device-width, initial-scale=1">
                          <title>New Page</title>
                        </head>
                        <body>

                        </body>
                        </html>

                        """),
        NewFileTemplate(id: "blank-txt", title: "Plain Text", subtitle: "Empty text file", fileExtension: "txt",
                        symbol: "doc.plaintext", category: .documents, contents: ""),
        NewFileTemplate(id: "blank-calc", title: "Calculator", subtitle: "Every line is calculated (.calc)", fileExtension: "calc",
                        symbol: "plus.forwardslash.minus", category: .documents, contents: """
                        # Every line shows its result; "total" adds the results above it.
                        rent = 950
                        food = 320
                        transport = 85
                        total
                        ans * 12
                        1299 - 15%

                        """)
    ]

    static let code: [NewFileTemplate] = [
        codeTemplate("swift", "Swift", "swift", "import Foundation\n\nfunc main() {\n    print(\"Hello, World!\")\n}\n\nmain()\n"),
        codeTemplate("py", "Python", "chevron.left.forwardslash.chevron.right", "#!/usr/bin/env python3\n\n\ndef main():\n    print(\"Hello, World!\")\n\n\nif __name__ == \"__main__\":\n    main()\n"),
        codeTemplate("js", "JavaScript", "curlybraces", "'use strict';\n\nfunction main() {\n  console.log('Hello, World!');\n}\n\nmain();\n"),
        codeTemplate("ts", "TypeScript", "curlybraces", "function main(): void {\n  console.log('Hello, World!');\n}\n\nmain();\n"),
        codeTemplate("css", "CSS", "paintbrush", "body {\n  margin: 0;\n  font-family: system-ui, sans-serif;\n}\n"),
        codeTemplate("sh", "Shell Script", "terminal", "#!/usr/bin/env bash\nset -euo pipefail\n\nmain() {\n  echo \"Hello, World!\"\n}\n\nmain \"$@\"\n"),
        codeTemplate("json", "JSON", "curlybraces.square", "{\n  \"name\": \"\",\n  \"version\": \"1.0.0\"\n}\n"),
        codeTemplate("yaml", "YAML", "list.dash", "name: \"\"\nversion: \"1.0.0\"\n"),
        codeTemplate("go", "Go", "chevron.left.forwardslash.chevron.right", "package main\n\nimport \"fmt\"\n\nfunc main() {\n\tfmt.Println(\"Hello, World!\")\n}\n"),
        codeTemplate("rs", "Rust", "gearshape.2", "fn main() {\n    println!(\"Hello, World!\");\n}\n"),
        codeTemplate("rb", "Ruby", "diamond", "def main\n  puts \"Hello, World!\"\nend\n\nmain\n"),
        codeTemplate("c", "C", "c.square", "#include <stdio.h>\n\nint main(void) {\n    printf(\"Hello, World!\\n\");\n    return 0;\n}\n"),
        codeTemplate("cpp", "C++", "plus.square", "#include <iostream>\n\nint main() {\n    std::cout << \"Hello, World!\" << std::endl;\n    return 0;\n}\n"),
        codeTemplate("java", "Java", "cup.and.saucer", "public class Main {\n    public static void main(String[] args) {\n        System.out.println(\"Hello, World!\");\n    }\n}\n"),
        codeTemplate("kt", "Kotlin", "k.square", "fun main() {\n    println(\"Hello, World!\")\n}\n"),
        codeTemplate("cs", "C#", "number.square", "using System;\n\nclass Program\n{\n    static void Main(string[] args)\n    {\n        Console.WriteLine(\"Hello, World!\");\n    }\n}\n"),
        codeTemplate("m", "Objective-C", "o.square", "#import <Foundation/Foundation.h>\n\nint main(int argc, const char * argv[]) {\n    @autoreleasepool {\n        NSLog(@\"Hello, World!\");\n    }\n    return 0;\n}\n"),
        codeTemplate("php", "PHP", "p.square", "<?php\n\ndeclare(strict_types=1);\n\necho \"Hello, World!\\n\";\n"),
        codeTemplate("sql", "SQL", "cylinder", "-- New SQL file\n\nSELECT 1;\n"),
        codeTemplate("toml", "TOML", "doc.badge.gearshape", "[package]\nname = \"\"\nversion = \"1.0.0\"\n"),
        codeTemplate("xml", "XML", "chevron.left.slash.chevron.right", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<root>\n\n</root>\n"),
        codeTemplate("pas", "Pascal", "p.circle", "program HelloWorld;\n\nbegin\n  WriteLn('Hello, World!');\nend.\n"),
        codeTemplate("f90", "Fortran", "f.square", "program hello\n  implicit none\n  print *, 'Hello, World!'\nend program hello\n"),
        codeTemplate("lua", "Lua", "moon", "print(\"Hello, World!\")\n")
    ]

    private static func codeTemplate(_ ext: String, _ title: String, _ symbol: String, _ contents: String) -> NewFileTemplate {
        NewFileTemplate(id: "blank-\(ext)", title: title, subtitle: ".\(ext)", fileExtension: ext,
                        symbol: symbol, category: .code, contents: contents)
    }
}
