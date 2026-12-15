import Foundation

/// Supported preview formats
public enum PreviewFormat: String, Codable, Hashable {
    case markdown, html, latex, rtf, plainText
}

/// Document type for editor
public enum DocumentType: String, Codable, Hashable {
    case markdown, latex, html, rtf, plainText, pdf
}

/// Preview rendering state
public enum PreviewRenderingState: Hashable {
    case idle, rendering, success
    case error(String)
}

/// Scroll synchronization mode
public enum ScrollSyncMode: String, Codable, Hashable {
    case bidirectional, editorToPreview, previewToEditor, disabled
}

/// Page layout configuration for printing
public struct PageLayout: Codable, Hashable {
    public let width: Double, height: Double
    public let marginTop: Double, marginBottom: Double
    public let marginLeft: Double, marginRight: Double
    
    public static let a4 = PageLayout(width: 595.28, height: 841.89, marginTop: 40, marginBottom: 40, marginLeft: 40, marginRight: 40)
    public static let letter = PageLayout(width: 612, height: 792, marginTop: 40, marginBottom: 40, marginLeft: 40, marginRight: 40)
}

/// Theme configuration for preview rendering
public struct PreviewTheme: Codable, Hashable {
    /// Theme mode: light, dark or follow the system.
    public enum Mode: String, Codable {
        case light, dark, auto
    }
    
    public let mode: Mode
    public let backgroundColor: String
    public let textColor: String
    public let accentColor: String
    
    public static let lightDefault = PreviewTheme(mode: .light, backgroundColor: "#FFFFFF", textColor: "#000000", accentColor: "#0066CC")
    public static let darkDefault = PreviewTheme(mode: .dark, backgroundColor: "#1E1E1E", textColor: "#E0E0E0", accentColor: "#4A9EFF")
}

/// Configuration for HTML rendering in preview
public struct HTMLRenderConfig: Codable, Hashable {
    public let sanitizeHTML: Bool
    public let enableScripts: Bool
    public let enableFormSubmission: Bool
    public let loadExternalResources: Bool
    
    public static let secure = HTMLRenderConfig(sanitizeHTML: true, enableScripts: false, enableFormSubmission: false, loadExternalResources: false)
    public static let permissive = HTMLRenderConfig(sanitizeHTML: false, enableScripts: true, enableFormSubmission: true, loadExternalResources: true)
}

/// Preview rendering configuration
public struct PreviewConfig: Codable, Hashable {
    public var format: PreviewFormat
    public var theme: PreviewTheme
    public var scrollSyncMode: ScrollSyncMode
    public var debounceIntervalMs: Int
    public var pageLayout: PageLayout
    public var htmlConfig: HTMLRenderConfig
    public var enablePrintPreview: Bool
    public var enableLivePreview: Bool
    
    public init(
        format: PreviewFormat = .markdown,
        theme: PreviewTheme = .lightDefault,
        scrollSyncMode: ScrollSyncMode = .bidirectional,
        debounceIntervalMs: Int = 500,
        pageLayout: PageLayout = .a4,
        htmlConfig: HTMLRenderConfig = .secure,
        enablePrintPreview: Bool = true,
        enableLivePreview: Bool = true
    ) {
        self.format = format
        self.theme = theme
        self.scrollSyncMode = scrollSyncMode
        self.debounceIntervalMs = debounceIntervalMs
        self.pageLayout = pageLayout
        self.htmlConfig = htmlConfig
        self.enablePrintPreview = enablePrintPreview
        self.enableLivePreview = enableLivePreview
    }
    
    public static let `default` = PreviewConfig(format: .markdown, theme: .lightDefault, scrollSyncMode: .bidirectional, debounceIntervalMs: 500, pageLayout: .a4, htmlConfig: .secure, enablePrintPreview: true, enableLivePreview: true)
}

/// Preview state for TCA
public struct PreviewState: Equatable {
    public var isPreviewVisible: Bool = true
    public var previewFormat: PreviewFormat = .markdown
    public var renderingState: PreviewRenderingState = .idle
    public var renderedHTML: String = ""
    public var renderedPDFPath: URL? = nil
    public var previewConfig: PreviewConfig = .default
    public var lastUpdateTimestamp: Date = Date()
    public var selectedPageNumber: Int = 1
    public var totalPages: Int = 1
    public var currentScrollY: Double = 0
    public var editorScrollY: Double = 0
    public var previewScrollY: Double = 0
    public var isScrollSyncing: Bool = false
    
    public init(
        isPreviewVisible: Bool = true,
        previewFormat: PreviewFormat = .markdown,
        renderingState: PreviewRenderingState = .idle,
        renderedHTML: String = "",
        renderedPDFPath: URL? = nil,
        previewConfig: PreviewConfig = .default,
        lastUpdateTimestamp: Date = Date(),
        selectedPageNumber: Int = 1,
        totalPages: Int = 1,
        currentScrollY: Double = 0,
        editorScrollY: Double = 0,
        previewScrollY: Double = 0,
        isScrollSyncing: Bool = false
    ) {
        self.isPreviewVisible = isPreviewVisible
        self.previewFormat = previewFormat
        self.renderingState = renderingState
        self.renderedHTML = renderedHTML
        self.renderedPDFPath = renderedPDFPath
        self.previewConfig = previewConfig
        self.lastUpdateTimestamp = lastUpdateTimestamp
        self.selectedPageNumber = selectedPageNumber
        self.totalPages = totalPages
        self.currentScrollY = currentScrollY
        self.editorScrollY = editorScrollY
        self.previewScrollY = previewScrollY
        self.isScrollSyncing = isScrollSyncing
    }
    
    public func copy(
        isPreviewVisible: Bool? = nil,
        previewFormat: PreviewFormat? = nil,
        renderingState: PreviewRenderingState? = nil,
        renderedHTML: String? = nil,
        renderedPDFPath: URL? = nil,
        scrollY: Double? = nil
    ) -> PreviewState {
        PreviewState(
            isPreviewVisible: isPreviewVisible ?? self.isPreviewVisible,
            previewFormat: previewFormat ?? self.previewFormat,
            renderingState: renderingState ?? self.renderingState,
            renderedHTML: renderedHTML ?? self.renderedHTML,
            renderedPDFPath: renderedPDFPath ?? self.renderedPDFPath,
            previewConfig: self.previewConfig,
            lastUpdateTimestamp: Date(),
            selectedPageNumber: self.selectedPageNumber,
            totalPages: self.totalPages,
            currentScrollY: scrollY ?? self.currentScrollY,
            editorScrollY: self.editorScrollY,
            previewScrollY: self.previewScrollY,
            isScrollSyncing: self.isScrollSyncing
        )
    }
}

/// Errors during preview rendering (Markdown, LaTeX, PDF, missing file, unsupported format, sanitization).
public enum PreviewError: LocalizedError {
    case markdownConversionFailed(String), laTeXCompilationFailed(String), pdfRenderingFailed(String)
    case fileNotFound(String), unsupportedFormat(PreviewFormat), htmlSanitizationFailed(String)
    
    public var errorDescription: String? {
        switch self {
        case .markdownConversionFailed(let msg): return "Markdown conversion failed: \(msg)"
        case .laTeXCompilationFailed(let msg): return "LaTeX compilation failed: \(msg)"
        case .pdfRenderingFailed(let msg): return "PDF rendering failed: \(msg)"
        case .fileNotFound(let path): return "File not found: \(path)"
        case .unsupportedFormat(let format): return "Unsupported preview format: \(format)"
        case .htmlSanitizationFailed(let msg): return "HTML sanitization failed: \(msg)"
        }
    }
}

/// A heading of the document: level, text and anchor.
public struct OutlineItem: Equatable {
    public let level: Int
    public let text: String
    public let anchor: String
}
