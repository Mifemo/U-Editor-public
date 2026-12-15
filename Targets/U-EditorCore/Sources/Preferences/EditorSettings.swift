import Foundation
#if os(macOS)
import AppKit
#endif

/// `UserDefaults` keys of every user setting. Views bind to them with `@AppStorage(SettingsKey.x)`; code outside
/// SwiftUI reads them through `EditorSettings`. Defaults live in `EditorSettings.defaults` and are registered at
/// launch, so `@AppStorage` declarations must use the same default values.
public enum SettingsKey {
    // General
    public static let restoreStateOnLaunch = "restoreStateOnLaunch"
    public static let restoreTabsOnLaunch = "restoreTabsOnLaunch"
    /// Show the Welcome window when the app launches (its checkbox and Settings › General).
    public static let showWelcomeAtLaunch = "welcome.showAtLaunch"
    /// Recent documents and projects appear in Spotlight.
    public static let spotlightIndexing = "spotlight.indexRecents"
    public static let autoSaveEnabled = "autoSaveEnabled"
    public static let autoSaveDelay = "autoSaveDelay"
    public static let confirmDelete = "confirmBeforeDelete"
    public static let showHiddenFiles = "fileTree.showHidden"
    public static let excludedNames = "fileTree.excludedNames"
    public static let newFileExtension = "newFileExtension"

    // Appearance
    public static let appearance = "appearance"
    public static let editorTheme = "UEditorTheme"
    public static let showStatusBar = "showStatusBar"
    public static let compactTabs = "compactTabs"

    // Editor
    public static let fontName = "editor.fontName"
    public static let fontSize = "editor.fontSize"
    public static let lineSpacing = "editor.lineSpacing"
    public static let tabWidth = "editor.tabWidth"
    public static let insertSpaces = "editor.insertSpaces"
    public static let wordWrap = "editor.wordWrap"
    public static let showLineNumbers = "editor.showLineNumbers"
    public static let highlightCurrentLine = "editor.highlightCurrentLine"
    public static let showInvisibles = "editor.showInvisibles"
    public static let autoIndent = "editor.autoIndent"
    public static let autoClosePairs = "editor.autoClosePairs"
    public static let spellCheck = "editor.spellCheck"
    public static let lspCompletions = "editor.lspCompletions"
    public static let trimTrailingWhitespace = "editor.trimTrailingWhitespace"
    public static let ensureFinalNewline = "editor.ensureFinalNewline"
    /// Snippet suggestions (Markdown, LaTeX, HTML and code) in the completion list.
    public static let snippets = "editor.snippets"
    /// Build `.tex` files with latexmk (reruns, biber/bibtex) every time they are saved.
    public static let latexmkOnSave = "editor.latexmkOnSave"
    /// Return continues Markdown/LaTeX lists, quotes and task lists.
    public static let listContinuation = "editor.listContinuation"
    /// Curly quotes, en/em dashes and ellipses while typing prose.
    public static let smartTypography = "editor.smartTypography"
    /// Structure checks for Markdown, LaTeX, HTML, JSON, XML and YAML (`DocumentLinter`).
    public static let lint = "editor.lint"
    /// `SyntaxEngine` raw value: automatic (tree-sitter + lexer) or regex (lexer only).
    public static let syntaxEngine = "editor.syntaxEngine"
    /// Larger headings in Markdown and LaTeX.
    public static let scaledHeadings = "editor.scaledHeadings"
    /// A miniature of the document in place of the vertical scroller.
    public static let showMinimap = "editor.showMinimap"
    /// Vertical lines at each indentation level in code.
    public static let indentGuides = "editor.indentGuides"
    /// Column rulers, e.g. "80, 120" (empty: none).
    public static let rulers = "editor.rulers"
    /// Spaces and tabs at line ends are shaded.
    public static let showTrailingWhitespace = "editor.showTrailingWhitespace"
    /// Who last changed the caret line, after the line's text.
    public static let inlineBlame = "editor.inlineBlame"
    public static let inlayHints = "editor.inlayHints"
    /// The jump bar (folders › file › symbols) above the editor.
    public static let showJumpBar = "editor.showJumpBar"
    /// Folder for daily notes (empty: "Daily" in the project or ~/Documents/Notes).
    public static let dailyNotesFolder = "notes.dailyFolder"
    /// Template for new daily notes ({{date}}, {{weekday}}, {{time}}, {{title}}).
    public static let dailyNoteTemplate = "notes.dailyTemplate"
    /// Underline filler words, adverbs, clichés and repeated words in prose.
    public static let styleCheck = "notes.styleCheck"
    /// Keep the caret line in the middle of the editor.
    public static let typewriterScrolling = "editor.typewriterScrolling"
    /// Focus mode dims everything but the current "sentence" or "paragraph" ("off": nothing).
    public static let focusDimming = "editor.focusDimming"
    /// Pin the headers of the enclosing scopes (or headings) at the top of the editor.
    public static let stickyScroll = "editor.stickyScroll"
    /// Format Document uses the installed formatter (prettier, swift-format, black, gofmt, …).
    public static let externalFormatter = "editor.externalFormatter"
    /// ⌘S formats first (with the installed formatter).
    public static let formatOnSave = "editor.formatOnSave"
    /// ⌘S runs the language pack's optional `fix` command (auto-fixer such as ruff --fix) first.
    public static let fixOnSave = "editor.fixOnSave"
    /// Run the language pack's linter on a file when it opens and when it is saved (Settings › Languages).
    public static let packLint = "tooling.packLint"
    /// Offer to install a language's missing tools when a file of that language opens (Settings › Languages).
    public static let missingToolPrompt = "tooling.missingToolPrompt"
    /// Language pack ids whose missing-tools prompt the user turned off ("Don't Ask Again").
    public static let dismissedToolPrompts = "tooling.dismissedPrompts"
    /// Error Lens: the message of each problem is shown after the end of its line.
    public static let errorLens = "editor.errorLens"
    /// The language server's semantic tokens color identifiers on top of the syntax colors (experimental).
    public static let semanticTokens = "editor.semanticTokens"
    /// Code lens from the language server ("3 references", "Run Test") after the end of a line.
    public static let codeLens = "editor.codeLens"
    /// A light bulb in the gutter on a line where the language server has quick fixes.
    public static let lightbulb = "editor.lightbulb"
    /// Matching brackets share a color per nesting level.
    public static let bracketPairColors = "editor.bracketPairColors"
    /// ⌘S applies the language server's "fix all" action first.
    public static let fixAllOnSave = "editor.fixAllOnSave"
    /// ⌘S organizes imports with the language server first.
    public static let organizeImportsOnSave = "editor.organizeImportsOnSave"
    /// Vim mode: modal editing in the editor (Editor ▸ Vim Mode).
    public static let vimMode = "editor.vimMode"
    /// The `.vimrc` subset applied to Vim mode (`set`, `map`, `noremap` ...), as text.
    public static let vimRC = "editor.vimRC"
    /// Id of the keymap preset (`Keymaps` in LanguageKit): xcode, vscode, jetbrains, sublime or emacs.
    public static let keymapPreset = "keymap.preset"

    // Calculations
    public static let calcEnabled = "calc.enabled"
    public static let calcInline = "calc.inline"
    public static let calcBlocks = "calc.blocks"
    public static let calcTables = "calc.tables"
    public static let calcInPreview = "calc.preview"
    public static let calcPrecision = "calc.precision"

    // Preview
    public static let previewFontSize = "preview.fontSize"
    public static let previewMath = "preview.math"
    public static let previewCodeHighlighting = "preview.codeHighlighting"
    public static let previewScrollSync = "preview.scrollSync"
    /// Show Markdown/LaTeX as pages (paper size, margins, header/footer below).
    public static let previewPages = "preview.pages"
    public static let pageSize = "page.size"
    public static let pageLandscape = "page.landscape"
    public static let pageMarginTop = "page.marginTop"
    public static let pageMarginBottom = "page.marginBottom"
    public static let pageMarginLeft = "page.marginLeft"
    public static let pageMarginRight = "page.marginRight"
    public static let pageHeaderLeft = "page.headerLeft"
    public static let pageHeaderRight = "page.headerRight"
    public static let pageFooterLeft = "page.footerLeft"
    public static let pageFooterRight = "page.footerRight"
    public static let pageShowNumbers = "page.showNumbers"
    public static let pageNumbersInFooter = "page.numbersInFooter"

    // AI
    public static let aiTemperature = "ai.temperature"
    public static let aiMaxTokens = "ai.maxTokens"
    public static let aiSendWithEnter = "ai.sendWithEnter"
    public static let aiIncludeContext = "ai.includeContext"
    public static let aiCustomInstructions = "ai.customInstructions"
    /// `AIProvider` raw value the chat starts with (switching in the chat does not change it).
    public static let aiDefaultProvider = "ai.defaultProvider"
    /// AI suggestions as ghost text while typing (Tab accepts).
    public static let aiInlineSuggestions = "ai.inlineSuggestions"
    /// `AIProvider` raw value for suggestions ("" = the chat's default provider).
    public static let aiInlineProvider = "ai.inlineProvider"
    /// Model for suggestions ("" = a fast model of the provider).
    public static let aiInlineModel = "ai.inlineModel"
    public static let ollamaURL = "ai.ollamaURL"
    /// Model id for one provider (empty = the provider's default model).
    public static func aiModel(_ provider: AIProvider) -> String { "ai.model.\(provider.rawValue)" }

    // Console
    public static let consoleFontSize = "console.fontSize"
    public static let clearConsoleOnBuild = "console.clearOnBuild"
    /// Shell of the terminal panel (empty = the login shell, `$SHELL`).
    public static let terminalShell = "console.shell"

    // Layout
    public static let previewWidth = "layout.previewWidth"
    public static let bottomPanelHeight = "layout.bottomPanelHeight"
    /// Width of the preview beside the editor in the Split layout.
    public static let splitPreviewWidth = "layout.splitPreviewWidth"
}

/// App appearance (window chrome), independent of the editor color theme.
public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

#if os(macOS)
import AppKit

extension AppAppearance {
    /// The appearance chosen in Settings › Appearance.
    static var stored: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: SettingsKey.appearance) ?? "") ?? .system
    }

    /// Applies the stored choice to the whole app (every window, Settings and alerts follow it; `nil` = the system
    /// appearance).
    @MainActor static func applyStored() {
        let appearance: NSAppearance?
        switch stored {
        case .system: appearance = nil
        case .light: appearance = NSAppearance(named: .aqua)
        case .dark: appearance = NSAppearance(named: .darkAqua)
        }
        if NSApp.appearance != appearance { NSApp.appearance = appearance }
    }
}
#endif

/// Paper sizes of the Pages view and PDF export (width × height in millimetres, portrait).
public enum PaperSize: String, CaseIterable, Identifiable, Sendable {
    case a4, a5, letter, legal
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .a4: return "A4"
        case .a5: return "A5"
        case .letter: return "US Letter"
        case .legal: return "US Legal"
        }
    }
    public var millimetres: (width: Double, height: Double) {
        switch self {
        case .a4: return (210, 297)
        case .a5: return (148, 210)
        case .letter: return (215.9, 279.4)
        case .legal: return (215.9, 355.6)
        }
    }
}

/// Typed, non-SwiftUI access to the settings plus their defaults.
public enum EditorSettings {
    public static let defaultExcludedNames = ".git, node_modules, .build, .swiftpm, DerivedData, .DS_Store, __pycache__"
    public static let defaultFontSize: Double = 14
    public static let defaultOllamaURL = "http://localhost:11434"

    /// Every default, registered with `UserDefaults` at launch (`registerDefaults()`).
    public static let defaults: [String: Any] = [
        SettingsKey.autoSaveDelay: 2.0,
        SettingsKey.confirmDelete: true,
        SettingsKey.showHiddenFiles: false,
        SettingsKey.excludedNames: defaultExcludedNames,
        SettingsKey.newFileExtension: "md",
        SettingsKey.showWelcomeAtLaunch: true,
        SettingsKey.spotlightIndexing: true,
        SettingsKey.appearance: AppAppearance.system.rawValue,
        SettingsKey.editorTheme: "auto",
        SettingsKey.showStatusBar: true,
        SettingsKey.compactTabs: false,
        SettingsKey.fontName: "",
        SettingsKey.fontSize: defaultFontSize,
        SettingsKey.lineSpacing: 1.2,
        SettingsKey.tabWidth: 4,
        SettingsKey.insertSpaces: true,
        SettingsKey.wordWrap: true,
        SettingsKey.showLineNumbers: true,
        SettingsKey.highlightCurrentLine: true,
        SettingsKey.showInvisibles: false,
        SettingsKey.autoIndent: true,
        SettingsKey.autoClosePairs: true,
        SettingsKey.spellCheck: false,
        SettingsKey.lspCompletions: true,
        SettingsKey.trimTrailingWhitespace: false,
        SettingsKey.ensureFinalNewline: false,
        SettingsKey.snippets: true,
        SettingsKey.latexmkOnSave: false,
        SettingsKey.listContinuation: true,
        SettingsKey.smartTypography: false,
        SettingsKey.lint: true,
        SettingsKey.syntaxEngine: "automatic",
        SettingsKey.scaledHeadings: true,
        SettingsKey.showMinimap: false,
        SettingsKey.indentGuides: true,
        SettingsKey.rulers: "",
        SettingsKey.showTrailingWhitespace: false,
        SettingsKey.inlineBlame: false,
        SettingsKey.inlayHints: true,
        SettingsKey.showJumpBar: true,
        SettingsKey.dailyNotesFolder: "",
        SettingsKey.dailyNoteTemplate: "",
        SettingsKey.styleCheck: false,
        SettingsKey.typewriterScrolling: false,
        SettingsKey.focusDimming: "off",
        SettingsKey.stickyScroll: true,
        SettingsKey.externalFormatter: true,
        SettingsKey.formatOnSave: false,
        SettingsKey.fixOnSave: false,
        SettingsKey.packLint: true,
        SettingsKey.missingToolPrompt: true,
        SettingsKey.errorLens: false,
        SettingsKey.semanticTokens: false,
        SettingsKey.codeLens: false,
        SettingsKey.lightbulb: true,
        SettingsKey.bracketPairColors: false,
        SettingsKey.fixAllOnSave: false,
        SettingsKey.organizeImportsOnSave: false,
        SettingsKey.vimMode: false,
        SettingsKey.vimRC: "",
        SettingsKey.keymapPreset: "xcode",
        SettingsKey.calcEnabled: true,
        SettingsKey.calcInline: true,
        SettingsKey.calcBlocks: true,
        SettingsKey.calcTables: true,
        SettingsKey.calcInPreview: true,
        SettingsKey.calcPrecision: 6,
        SettingsKey.previewFontSize: 16.0,
        SettingsKey.previewMath: true,
        SettingsKey.previewCodeHighlighting: true,
        SettingsKey.previewScrollSync: true,
        SettingsKey.previewPages: false,
        SettingsKey.pageSize: PaperSize.a4.rawValue,
        SettingsKey.pageLandscape: false,
        SettingsKey.pageMarginTop: 25.4,
        SettingsKey.pageMarginBottom: 25.4,
        SettingsKey.pageMarginLeft: 25.4,
        SettingsKey.pageMarginRight: 25.4,
        SettingsKey.pageHeaderLeft: "",
        SettingsKey.pageHeaderRight: "",
        SettingsKey.pageFooterLeft: "",
        SettingsKey.pageFooterRight: "",
        SettingsKey.pageShowNumbers: true,
        SettingsKey.pageNumbersInFooter: true,
        SettingsKey.aiTemperature: 0.7,
        SettingsKey.aiMaxTokens: 16000,
        SettingsKey.aiSendWithEnter: true,
        SettingsKey.aiIncludeContext: true,
        SettingsKey.aiCustomInstructions: "",
        SettingsKey.aiDefaultProvider: "claude",
        SettingsKey.aiInlineSuggestions: false,
        SettingsKey.aiInlineProvider: "",
        SettingsKey.aiInlineModel: "",
        SettingsKey.ollamaURL: defaultOllamaURL,
        SettingsKey.consoleFontSize: 11.0,
        SettingsKey.clearConsoleOnBuild: false,
        SettingsKey.terminalShell: "",
        SettingsKey.previewWidth: 380.0,
        SettingsKey.bottomPanelHeight: 220.0,
        SettingsKey.splitPreviewWidth: 460.0
    ]

    /// Registers the defaults so `UserDefaults.bool/double/...` return them for keys the user never changed.
    public static func registerDefaults() {
        UserDefaults.standard.register(defaults: defaults)
    }

    /// One-time cleanup of values written by older versions: the old Theme menu stored "xcode_light"/"xcode_dark" as
    /// the editor theme, which would now pin the editor to one look; "automatic" follows the appearance instead.
    public static func migrateLegacySettings() {
        let flag = "settings.migratedV2"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        if let theme = UserDefaults.standard.string(forKey: SettingsKey.editorTheme),
           theme == Theme.xcodeLight.id || theme == Theme.xcodeDark.id {
            UserDefaults.standard.removeObject(forKey: SettingsKey.editorTheme)
        }
        UserDefaults.standard.set(true, forKey: flag)
    }

    /// Keys of settings the native window chrome replaced: the toolbar is shown, hidden and customized by the system
    /// (View ▸ Show Toolbar, Customize Toolbar…), and the sidebar width is kept by the split view.
    static let retiredKeys = ["showToolbar", "toolbar.hiddenItems", "layout.sidebarWidth"]

    /// Removes values of settings that no longer exist (see `retiredKeys`).
    public static func removeRetiredSettings(from defaults: UserDefaults = .standard) {
        for key in retiredKeys { defaults.removeObject(forKey: key) }
    }

    /// Removes the stored values of `keys`, so they fall back to the defaults.
    public static func reset(_ keys: [String]) {
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
    }

    private static var store: UserDefaults { .standard }

    public static var autoSaveEnabled: Bool { store.bool(forKey: SettingsKey.autoSaveEnabled) }
    public static var autoSaveDelay: Double { max(0.5, store.double(forKey: SettingsKey.autoSaveDelay)) }
    public static var confirmDelete: Bool { store.bool(forKey: SettingsKey.confirmDelete) }
    public static var showHiddenFiles: Bool { store.bool(forKey: SettingsKey.showHiddenFiles) }
    public static var newFileExtension: String { store.string(forKey: SettingsKey.newFileExtension) ?? "md" }

    /// Folder and file names the file tree skips (comma separated in the settings).
    public static var excludedNames: Set<String> {
        let raw = store.string(forKey: SettingsKey.excludedNames) ?? defaultExcludedNames
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    public static var tabWidth: Int { max(1, store.integer(forKey: SettingsKey.tabWidth)) }
    public static var insertSpaces: Bool { store.bool(forKey: SettingsKey.insertSpaces) }
    public static var trimTrailingWhitespace: Bool { store.bool(forKey: SettingsKey.trimTrailingWhitespace) }
    public static var ensureFinalNewline: Bool { store.bool(forKey: SettingsKey.ensureFinalNewline) }

    /// The calculation switches (Settings › Editor › Calculations).
    static var calcOptions: CalcOptions {
        CalcOptions(
            enabled: store.bool(forKey: SettingsKey.calcEnabled),
            inline: store.bool(forKey: SettingsKey.calcInline),
            blocks: store.bool(forKey: SettingsKey.calcBlocks),
            tables: store.bool(forKey: SettingsKey.calcTables),
            fractionDigits: max(0, min(12, store.integer(forKey: SettingsKey.calcPrecision)))
        )
    }

    static var calcInPreview: Bool { store.bool(forKey: SettingsKey.calcInPreview) }

    /// Paper, margins and running headers of the Pages view (Settings › Preview).
    static var pageLayout: PreviewRenderer.PageLayout {
        let paper = PaperSize(rawValue: store.string(forKey: SettingsKey.pageSize) ?? "") ?? .a4
        let size = paper.millimetres
        let landscape = store.bool(forKey: SettingsKey.pageLandscape)
        func margin(_ key: String) -> Double { min(max(store.double(forKey: key), 0), 80) }
        return PreviewRenderer.PageLayout(
            widthMM: landscape ? size.height : size.width,
            heightMM: landscape ? size.width : size.height,
            marginTopMM: margin(SettingsKey.pageMarginTop),
            marginBottomMM: margin(SettingsKey.pageMarginBottom),
            marginLeftMM: margin(SettingsKey.pageMarginLeft),
            marginRightMM: margin(SettingsKey.pageMarginRight),
            headerLeft: store.string(forKey: SettingsKey.pageHeaderLeft) ?? "",
            headerRight: store.string(forKey: SettingsKey.pageHeaderRight) ?? "",
            footerLeft: store.string(forKey: SettingsKey.pageFooterLeft) ?? "",
            footerRight: store.string(forKey: SettingsKey.pageFooterRight) ?? "",
            showPageNumbers: store.bool(forKey: SettingsKey.pageShowNumbers),
            pageNumberInFooter: store.bool(forKey: SettingsKey.pageNumbersInFooter)
        )
    }

    /// The shells listed in /etc/shells that exist on this Mac.
    public static func installedShells() -> [String] {
        let listed = (try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? ""
        var shells = listed.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
        for extra in ["/opt/homebrew/bin/fish", "/usr/local/bin/fish", "/opt/homebrew/bin/nu", "/opt/homebrew/bin/bash"]
        where FileManager.default.isExecutableFile(atPath: extra) && !shells.contains(extra) {
            shells.append(extra)
        }
        return shells
    }

    public static var aiTemperature: Double { store.double(forKey: SettingsKey.aiTemperature) }
    public static var aiMaxTokens: Int { max(256, store.integer(forKey: SettingsKey.aiMaxTokens)) }
    public static var aiCustomInstructions: String { store.string(forKey: SettingsKey.aiCustomInstructions) ?? "" }
    public static var ollamaURL: String {
        let value = (store.string(forKey: SettingsKey.ollamaURL) ?? "").trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? defaultOllamaURL : value
    }

    /// The model chosen for `provider` in the settings, or nil for the provider's default.
    public static func aiModel(for provider: AIProvider) -> String? {
        let value = (store.string(forKey: SettingsKey.aiModel(provider)) ?? "").trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// Model ids offered in the pickers. The first one is the provider's default.
    public static func suggestedModels(for provider: AIProvider) -> [String] {
        switch provider {
        case .claude: return ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-1"]
        case .openai: return ["gpt-4o", "gpt-4o-mini", "gpt-4.1", "o4-mini"]
        case .gemini: return ["gemini-2.0-flash", "gemini-2.5-flash", "gemini-2.5-pro"]
        case .ollama: return ["llama3.2", "mistral", "qwen2.5-coder", "codellama"]
        case .copilot, .apple: return []
        }
    }

    /// The model a request for `provider` uses: the setting, else the first suggestion.
    public static func effectiveModel(for provider: AIProvider) -> String? {
        // Ollama: nil lets the provider use a model that is actually installed.
        if provider == .ollama { return aiModel(for: provider) }
        return aiModel(for: provider) ?? suggestedModels(for: provider).first
    }

    #if os(macOS)
    /// The editor font for `size`: the chosen family if it is installed, else the system monospaced font.
    public static func editorFont(name: String, size: CGFloat) -> NSFont {
        if !name.isEmpty {
            if let font = NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: size) { return font }
            if let font = NSFont(name: name, size: size) { return font }
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Installed fixed-pitch font families offered in Settings > Editor (the system font is listed separately).
    public static func availableMonospacedFonts() -> [String] {
        let preferred = ["SF Mono", "Menlo", "Monaco", "Courier New", "JetBrains Mono", "Fira Code", "Source Code Pro",
                         "IBM Plex Mono", "Cascadia Code", "Hack", "Inconsolata", "Roboto Mono", "Ubuntu Mono"]
        let manager = NSFontManager.shared
        let installed = Set(manager.availableFontFamilies)
        var result = preferred.filter { installed.contains($0) }
        let fixedPitch = manager.availableFontNames(with: .fixedPitchFontMask) ?? []
        for fontName in fixedPitch {
            guard let family = NSFont(name: fontName, size: 12)?.familyName,
                  !family.hasPrefix("."), !result.contains(family) else { continue }
            result.append(family)
        }
        return result
    }
    #endif
}
