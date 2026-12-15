/// HelpDocumentation.swift
/// 
/// Auto-generated documentation strings for the CLI help system.
/// These are displayed via ArgumentParser's built-in help generation.
/// All command help text is embedded in CommandConfiguration structs.
///
/// To verify: Run `u-editor --help` or `u-editor <command> --help`

import Foundation

/// CLI Help Documentation Index
///
/// This file serves as a reference for all generated help text.
/// ArgumentParser automatically generates help from CommandConfiguration descriptions.
///
/// **Global Commands:**
/// - `u-editor --help` - Show this help
/// - `u-editor --version` - Show CLI version (0.2.0)
/// - `u-editor --verbose` - Enable verbose output for all commands
/// - `u-editor --format {plaintext|json|ansi}` - Set output format (default: plaintext)
/// - `u-editor --quiet` - Suppress non-error output
///
/// **Available Subcommands:**
///
/// 1. **build** - Build a Swift project
///    ```
///    u-editor build [<project>] [--target <target>] [--config {debug|release}] [--run-after-build] [--verbose]
///    ```
///    - Build Swift projects with real-time output streaming
///    - Parses compiler errors and displays them in a user-friendly format
///    - Supports post-build execution (--run-after-build)
///    - Examples:
///      - `u-editor build` - Build current project with default settings
///      - `u-editor build --target MyTarget --config release` - Build specific target
///      - `u-editor build --run-after-build` - Build and run executable
///
/// 2. **format** - Format source files
///    ```
///    u-editor format [<file>] [--language <language>] [--in-place] [--check] [--verbose]
///    ```
///    - Apply formatting rules to source code
///    - Supports: Swift, Python, JSON, Markdown, YAML, XML, TypeScript, JavaScript, C, C++, Go, Rust
///    - Read from stdin if no file provided
///    - Examples:
///      - `u-editor format main.swift` - Format and print to stdout
///      - `u-editor format -i main.swift` - Format in place
///      - `cat main.swift | u-editor format -l swift` - Format from stdin
///      - `u-editor format --check main.swift` - Check if changes needed (exit code 2 if yes)
///
/// 3. **scaffold** - Generate projects or files from templates
///    ```
///    u-editor scaffold --type {project|file} --name <name> [--language <language>] [--dest <destination>] [--verbose]
///    ```
///    - Create new projects or individual files from built-in templates
///    - Supports languages: Swift, Python, JavaScript, JSON, YAML, Markdown
///    - Auto-substitutes: {{NAME}}, {{DATE}}, {{AUTHOR}}, {{LANGUAGE}}
///    - Examples:
///      - `u-editor scaffold --type project --name MyApp --language swift` - Create Swift package
///      - `u-editor scaffold --type file --name main.swift --language swift --dest ~/MyProject/` - Create file
///      - `u-editor scaffold --type project --name web-app --language typescript` - Create TypeScript project
///
/// 4. **export** - Export documents to other formats
///    ```
///    u-editor export --input <file> --to {html|latex|markdown|rtf|txt|pdf} [--output <file>] [--verbose]
///    ```
///    - Convert between document formats
///    - Auto-detects input format from file extension
///    - Outputs to file or stdout
///    - Examples:
///      - `u-editor export --input README.md --to html` - Convert Markdown to HTML (prints to stdout)
///      - `u-editor export --input doc.md --to latex --output doc.tex` - Export to file
///      - `u-editor export --input notes.tex --to html --output notes.html` - LaTeX to HTML
///
/// 5. **parse** - Parse and analyze document structure
///    ```
///    u-editor parse <file> [--format {tree|json|debug}] [--verbose]
///    ```
///    - Display document structure and Abstract Syntax Tree (AST)
///    - Supports Markdown, HTML, LaTeX
///    - Output formats: tree (indented), json (structured), debug (detailed)
///    - Examples:
///      - `u-editor parse README.md` - Show tree view (default)
///      - `u-editor parse README.md --format json` - Output AST as JSON
///      - `u-editor parse doc.html --format debug` - Detailed debug output
///
/// 6. **run** - Run, build or test a file with the command of its language pack
///    ```
///    u-editor run <file> [--build | --test] [--language <language>] [--dry-run] [-- <program arguments>]
///    ```
///    - Runs the pack's run command in the file's folder; --build / --test use the pack's build / test command
///    - Examples:
///      - `u-editor run script.py -- --verbose` - Run with python3, passing --verbose
///      - `u-editor run main.rs --test` - Run `cargo test`
///
/// 7. **fmt** - Format files with the formatter of their language pack (ruff, prettier, gofmt, …)
///    ```
///    u-editor fmt [<file>...] [--language <language>] [--write] [--check]
///    ```
///    - One file prints the formatted text; --write rewrites files; --check lists files that would change (exit 1)
///    - Reads stdin when no file is given (needs --language)
///
/// 8. **lint** - Check files with the linter of their language pack
///    ```
///    u-editor lint <file>... [--language <language>] [--json] [--strict]
///    ```
///    - Prints `file:line:column: severity: message`; exit 1 on errors (or any finding with --strict), 2 when the
///      linter is missing
///
/// 9. **doctor** - Check which language tools are installed
///    ```
///    u-editor doctor [--language <language>] [--missing] [--json] [--strict]
///    ```
///    - Lists language servers, formatters, linters, debuggers and run commands with the install command for missing ones
///
/// **Exit Codes:**
/// - 0: Success
/// - 1: Error during operation
/// - 2: Invalid arguments or usage error (command shows help after exit)
///
/// **Output Formats:**
/// - `plaintext` (default) - Human-readable text with ANSI colors
/// - `json` - Structured JSON output (use with tools like `jq`)
/// - `ansi` - ANSI escape codes for advanced terminal rendering
///
/// **Verbose Output:**
/// Use `--verbose` flag with any command to see detailed diagnostics:
/// ```
/// u-editor build --verbose
/// u-editor format README.md --verbose
/// ```
///
/// **Error Handling:**
/// The CLI provides clear, actionable error messages:
/// ```
/// u-editor build /nonexistent/path
/// ERROR: Build failed: Project directory not found at /nonexistent/path
/// ```
///
/// **Examples with Piping:**
/// ```
/// # Format and count lines
/// cat main.swift | u-editor format --language swift | wc -l
///
/// # Export multiple files
/// for f in *.md; do u-editor export --input "$f" --to html --output "${f%.md}.html"; done
///
/// # Combine with jq for JSON parsing
/// u-editor parse README.md --format json | jq '.root.children'
/// ```

// MARK: - Version & Metadata

/// Version and last-updated strings shown in help output. Duplicates `CLIConstants.VERSION`; keep both in sync.
public struct CLIMetadata {
    public static let version = "0.2.0"
    public static let updated = "2026-05-09"
}

// MARK: - Test Examples

/// Example test commands for quick verification
public struct CLIExamples {
    public static let buildExample = "u-editor build --config release --run-after-build"
    public static let formatExample = "u-editor format --in-place main.swift"
    public static let scaffoldExample = "u-editor scaffold --type project --name MyApp --language swift"
    public static let exportExample = "u-editor export --input README.md --to html"
    public static let parseExample = "u-editor parse README.md --format json"
}
