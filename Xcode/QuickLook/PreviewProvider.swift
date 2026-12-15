import Foundation
import QuickLookUI
import UniformTypeIdentifiers
import MarkdownCore

/// Finder Quick Look (space bar) for Markdown and LaTeX files: renders the same HTML as U-Editor's preview, offline
/// (no MathJax or highlight.js network loads in the sandboxed extension).
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let renderer = HTMLRenderer(theme: .auto, mathRendering: .none, codeHighlighting: false)
        let isLaTeX = ["tex", "latex", "ltx"].contains(url.pathExtension.lowercased())
        let html = isLaTeX ? renderer.render(latex: text) : renderer.render(markdown: text)
        return QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 820, height: 1000)) { reply in
            reply.title = url.lastPathComponent
            return Data(html.utf8)
        }
    }
}
