import Foundation

// MARK: - Context Builder Protocol

/// Protocol for custom context builders that can create contexts from editor state.
///
/// This protocol allows for extensibility—new context builders can be created
/// to provide custom logic for building contexts based on the current editor state.
/// All conformers must be `Sendable` for use with Swift concurrency.
public protocol ContextBuilderProtocol: Sendable {
    /// Builds a context given the current editor state.
    ///
    /// Implementations should examine the provided editor state and determine
    /// which context type is most appropriate, gathering necessary data and
    /// returning a configured `ChatContext` instance.
    ///
    /// - Parameter editor: The current editor state
    /// - Returns: A `ChatContext` representing the appropriate context
    func buildContext(for editor: any ContextEditorState) -> ChatContext
}

// MARK: - Default Implementation

/// The default context builder for transforming editor state into AI context.
struct DefaultContextBuilder: ContextBuilderProtocol {
    /// Largest file excerpt sent along with a question.
    static let maxFilePreviewCharacters = 8_000

    /// Picks the most specific context the editor offers: the selected text, else the open file (the buffer,
    /// including unsaved edits, cut at `maxFilePreviewCharacters`), else the project tree two levels deep.
    func buildContext(for editor: any ContextEditorState) -> ChatContext {
        if let selection = editor.selectedText, !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = editor.selectedLineRange ?? 1...1
            return .currentSelection(
                text: selection,
                file: editor.currentFile,
                startLine: lines.lowerBound,
                endLine: lines.upperBound
            )
        }
        if let file = editor.currentFile, let content = editor.currentFileContent {
            return .currentFile(
                url: file,
                language: editor.currentLanguage,
                preview: String(content.prefix(Self.maxFilePreviewCharacters))
            )
        }
        if let root = editor.projectRoot {
            return .projectTree(
                root: root,
                maxDepth: 2,
                fileListing: ContextFormatter.projectTreeLines(root: root, maxDepth: 2, maxFiles: 50)
            )
        }
        return .none
    }

    /// Short label of what `buildContext` would pick, without touching the disk (used by the chat header).
    func describe(_ editor: any ContextEditorState) -> String {
        if let selection = editor.selectedText, !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Selection (\(selection.count) characters)"
        }
        if let file = editor.currentFile, editor.currentFileContent != nil { return "Current file: \(file.lastPathComponent)" }
        if let root = editor.projectRoot { return "Project: \(root.lastPathComponent)" }
        return "No context"
    }
}

// MARK: - Context Conversion

/// Helper struct for converting `ChatContext` to formatted strings for AI prompts.
struct ContextFormatter: Sendable {
    private static let maxContextCharacters = 20_000
    private static let maxProjectFiles = 50

    static func buildSystemPrompt(for provider: AIProvider, language: String? = nil) -> String {
        ProviderSystemPrompts.systemPrompt(for: provider, language: language)
    }

    /// The language of the attached context, if it has one (file context only).
    static func language(of context: ChatContext?) -> String? {
        if case .currentFile(_, let language, _)? = context { return language }
        return nil
    }

    /// Appended to context text that was cut at `maxContextCharacters`.
    static let truncationMarker = "[... truncated ...]"

    /// True if sending `context` would cut it at the size limit (the chat shows a warning then).
    static func isTruncated(_ context: ChatContext?) -> Bool {
        buildUserContext(context: context, currentFile: nil).hasSuffix(truncationMarker)
    }

    static func buildUserContext(
        context: ChatContext?,
        currentFile: (url: URL, language: String)?
    ) -> String {
        guard let context = context else { return "" }

        var contextStr = ""

        switch context {
        case .none:
            return ""

        case .currentFile(let url, let language, let preview):
            contextStr = buildFileContextFromData(url: url, language: language, preview: preview)

        case .currentSelection(let text, _, _, _):
            contextStr = """
            Selected text:
            ```
            \(text)
            ```
            """

        case .projectTree(let root, let maxDepth, let fileListing):
            contextStr = """
            Project structure (\(root.lastPathComponent)):
            ```
            \(root.lastPathComponent)/
            \(fileListing)
            ```
            """

        case .multipleFiles(let urls, let summaries):
            contextStr = summaries
                .prefix(5)
                .joined(separator: "\n\n---\n\n")

        case .customContext(let text):
            contextStr = text
        }

        if contextStr.count > Self.maxContextCharacters {
            contextStr = String(contextStr.prefix(Self.maxContextCharacters)) + "\n\n" + Self.truncationMarker
        }

        return contextStr
    }

    static func buildFileContextFromData(url: URL, language: String? = nil, preview: String? = nil) -> String {
        let content: String
        if let preview = preview {
            content = preview
        } else {
            do {
                content = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return "Error reading file: \(url.lastPathComponent)"
            }
        }

        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        let numberedLines = lines.enumerated()
            .map { "\(String(format: "%3d", $0.offset + 1)) | \($0.element)" }
            .joined(separator: "\n")

        let langTag = language ?? url.pathExtension
        return """
        File: \(url.lastPathComponent)
        ```\(langTag)
        \(numberedLines)
        ```
        """
    }

    static func buildFileContext(url: URL, language: String? = nil) -> String {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
            let numberedLines = lines.enumerated()
                .map { "\(String(format: "%3d", $0.offset + 1)) | \($0.element)" }
                .joined(separator: "\n")

            let langTag = language ?? url.pathExtension
            return """
            File: \(url.lastPathComponent)
            ```\(langTag)
            \(numberedLines)
            ```
            """
        } catch {
            return "Error reading file: \(url.lastPathComponent)"
        }
    }

    static func buildProjectContext(root: URL, maxDepth: Int = 3, maxFiles: Int = 50) -> String {
        let tree = projectTreeLines(root: root, maxDepth: maxDepth, maxFiles: maxFiles)
        return """
        Project structure (\(root.lastPathComponent)):
        ```
        \(root.lastPathComponent)/
        \(tree)
        ```
        """
    }

    /// Indented tree of the folder (hidden files skipped, at most `maxFiles` entries), without any heading.
    static func projectTreeLines(root: URL, maxDepth: Int = 3, maxFiles: Int = 50) -> String {
        var fileCount = 0
        var treeLines: [String] = []

        func buildTree(url: URL, depth: Int, prefix: String = "") {
            guard depth > 0, fileCount < maxFiles else { return }

            do {
                let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                let sorted = items.sorted { $0.lastPathComponent < $1.lastPathComponent }

                for (index, item) in sorted.enumerated() {
                    let isLast = index == sorted.count - 1
                    let connector = isLast ? "└── " : "├── "
                    let name = item.lastPathComponent

                    if name.hasPrefix(".") { continue }

                    treeLines.append(prefix + connector + name)
                    fileCount += 1

                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: item.path, isDirectory: &isDir),
                       isDir.boolValue {
                        let newPrefix = prefix + (isLast ? "    " : "│   ")
                        buildTree(url: item, depth: depth - 1, prefix: newPrefix)
                    }
                }
            } catch {
                treeLines.append(prefix + "└── [Error reading directory]")
            }
        }

        buildTree(url: root, depth: maxDepth)

        return treeLines.prefix(maxFiles).joined(separator: "\n")
    }
}
