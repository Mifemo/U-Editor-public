import SwiftUI
#if os(macOS)
import AppKit

/// The jump bar above the editor (as in Xcode): the file's folders, the file, and the symbols around the caret;
/// each symbol is a menu of its siblings to jump to.
extension MacOSEditorView {
    private struct SymbolKey: Equatable {
        var path: String?
        var language: String?
        var text: String
    }

    var jumpBar: some View {
        JumpBar(folders: jumpBarFolders, fileName: documentTitle, symbols: documentSymbols, currentLine: cursorLine,
                onJump: { scrollEditorToLine($0) })
            .task(id: SymbolKey(path: selectedFile, language: editorLanguageId, text: editorContent)) {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if Task.isCancelled { return }
                await refreshDocumentSymbols()
            }
    }

    /// The folders from the project root to the file (just the parent folder outside a project).
    private var jumpBarFolders: [String] {
        guard let selectedFile, !Self.isUntitled(selectedFile) else { return [] }
        let folder = (selectedFile as NSString).deletingLastPathComponent
        if isProjectOpen, !currentProjectPath.isEmpty, folder.hasPrefix(currentProjectPath) {
            let relative = folder.dropFirst(currentProjectPath.count).split(separator: "/").map(String.init)
            return [(currentProjectPath as NSString).lastPathComponent] + relative
        }
        return [(folder as NSString).lastPathComponent]
    }

    @MainActor
    func refreshDocumentSymbols() async {
        let headings = HeadingExtractor.headings(in: editorContent, languageId: editorLanguageId)
        if !headings.isEmpty || TextEditing.DocumentKind.from(languageId: editorLanguageId) != .other {
            let lineCount = editorContent.utf16.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
            documentSymbols = SymbolTree.fromHeadings(headings.map { (level: $0.level, title: $0.title, line: $0.lineIndex) },
                                                      lineCount: lineCount)
            return
        }
        documentSymbols = await lspBridge.requestDocumentSymbols()
    }
}

struct JumpBar: View {
    let folders: [String]
    let fileName: String
    let symbols: [SymbolNode]
    let currentLine: Int
    var onJump: (Int) -> Void

    private var path: [SymbolNode] { SymbolTree.path(at: currentLine, in: symbols) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(folders.enumerated()), id: \.offset) { _, folder in
                Label(folder, systemImage: "folder")
                    .foregroundStyle(.secondary)
                chevron
            }
            Label {
                Text(fileName)
            } icon: {
                Image(systemName: FileIcons.symbol(forFileNamed: fileName))
                    .foregroundStyle(FileIcons.color(forFileNamed: fileName))
            }
            let chain = path
            if chain.isEmpty {
                if !symbols.isEmpty {
                    chevron
                    symbolMenu(title: "No Selection", systemImage: nil, items: symbols)
                }
            } else {
                ForEach(Array(chain.enumerated()), id: \.element.id) { level, node in
                    chevron
                    symbolMenu(title: node.name, systemImage: node.systemImage,
                               items: level == 0 ? symbols : chain[level - 1].children)
                }
                if let last = chain.last, !last.children.isEmpty {
                    chevron
                    symbolMenu(title: "", systemImage: "ellipsis", items: last.children)
                }
            }
            Spacer(minLength: 0)
        }
        .labelStyle(.titleAndIcon)
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .frame(height: 24)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Jump Bar")
    }

    private var chevron: some View {
        Image(systemName: "chevron.compact.right")
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private func symbolMenu(title: String, systemImage: String?, items: [SymbolNode]) -> some View {
        Menu {
            ForEach(items) { item in
                Button { onJump(item.selectionLine) } label: {
                    Label(item.name, systemImage: item.systemImage)
                }
            }
        } label: {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
#endif
