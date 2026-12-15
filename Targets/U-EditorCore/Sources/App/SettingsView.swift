import SwiftUI
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

/// The Settings window (⌘,): General, Appearance, Editor, Preview, AI, Console, Languages and Accounts panes. Every control writes a
/// `UserDefaults` key from `SettingsKey`; the editor reads the same keys with `@AppStorage`, so changes apply live.
///
/// HIG Settings: a toolbar of panes with SF Symbols (not customizable), grouped forms, the last pane remembered, and
/// a window that fits its content.
struct PreferencesView: View {
    let store: StoreOf<AppReducer>
    @AppStorage(SettingsWindow.selectedTabKey) private var selectedTab = SettingsWindow.Pane.general.rawValue

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("General", systemImage: "gearshape", value: SettingsWindow.Pane.general.rawValue) {
                GeneralSettingsTab()
            }
            Tab("Appearance", systemImage: "paintpalette", value: SettingsWindow.Pane.appearance.rawValue) {
                AppearanceSettingsTab()
            }
            Tab("Editor", systemImage: "character.cursor.ibeam", value: SettingsWindow.Pane.editor.rawValue) {
                EditorSettingsTab()
            }
            Tab("Preview", systemImage: "eye", value: SettingsWindow.Pane.preview.rawValue) {
                PreviewSettingsTab()
            }
            Tab("AI", systemImage: "sparkles", value: SettingsWindow.Pane.ai.rawValue) {
                AISettingsTab()
            }
            Tab("Console", systemImage: "terminal", value: SettingsWindow.Pane.console.rawValue) {
                ConsoleSettingsTab()
            }
            Tab("Languages", systemImage: "chevron.left.forwardslash.chevron.right",
                value: SettingsWindow.Pane.languages.rawValue) {
                LanguagesSettingsTab()
            }
            Tab("Accounts", systemImage: "person.crop.circle", value: SettingsWindow.Pane.accounts.rawValue) {
                AccountsSettingsTab()
            }
        }
        .scenePadding()
        .frame(width: HIGMetrics.settingsWidth)
        .frame(minHeight: 460, idealHeight: 600, maxHeight: 900)
    }
}

/// A slider row aligned with the other form rows: label, slider and the current value.
private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step)
                    .labelsHidden()
                    .accessibilityLabel(title)
                    .accessibilityValue(format(value))
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 48, alignment: .trailing)
            }
        }
    }
}

/// Settings › AI › Ollama models: the installed models (choose, delete) and pulling new ones with progress.
private struct OllamaModelsSection: View {
    @Binding var selectedModel: String
    let serverURL: String

    @State private var models: [OllamaClient.Model] = []
    @State private var status = ""
    @State private var newModel = ""
    @State private var progress: OllamaClient.PullProgress?
    @State private var pullTask: Task<Void, Never>?
    @State private var pullID = UUID()

    private var client: OllamaClient { OllamaClient(baseURL: serverURL.isEmpty ? EditorSettings.defaultOllamaURL : serverURL) }

    var body: some View {
        Section("Ollama Models") {
            if models.isEmpty {
                Text(status.isEmpty ? "No models installed." : status)
                    .foregroundStyle(.secondary)
            }
            ForEach(models) { model in
                HStack {
                    Image(systemName: model.name == selectedModel ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(model.name == selectedModel ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .accessibilityHidden(true)
                    Text(model.name).font(.system(.body, design: .monospaced))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: model.size, countStyle: .file))
                        .foregroundStyle(.secondary)
                    Button("Use") { selectedModel = model.name }
                        .disabled(model.name == selectedModel)
                    IconButton("Delete \(model.name)", systemImage: "trash", role: .destructive) { delete(model.name) }
                }
            }
            HStack {
                TextField("Model to download, e.g. llama3.2 or qwen2.5-coder:7b", text: $newModel)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { pull() }
                if pullTask != nil {
                    Button("Cancel") {
                        pullTask?.cancel()
                        pullTask = nil
                        pullID = UUID()
                        progress = nil
                    }
                } else {
                    Button("Download") { pull() }
                        .disabled(newModel.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let progress {
                VStack(alignment: .leading, spacing: 4) {
                    if let fraction = progress.fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(progress.status).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("Browse models at ollama.com/library").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") { Task { await reload() } }
            }
        }
        .task(id: serverURL) { await reload() }
    }

    private func reload() async {
        do {
            models = try await client.models()
            status = ""
        } catch {
            models = []
            status = "Ollama is not reachable at \(serverURL.isEmpty ? EditorSettings.defaultOllamaURL : serverURL). Install it from ollama.com and start it."
        }
    }

    private func pull() {
        let name = newModel.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, pullTask == nil else { return }
        progress = OllamaClient.PullProgress(status: "Starting download of \(name)…")
        let client = client
        // Each download has an id: a cancelled one must not touch the state of a newer download.
        let id = UUID()
        pullID = id
        pullTask = Task {
            do {
                try await client.pull(name) { update in
                    Task { @MainActor in if pullID == id { progress = update } }
                }
                await MainActor.run {
                    guard pullID == id else { return }
                    progress = nil
                    pullTask = nil
                    newModel = ""
                    if selectedModel.isEmpty { selectedModel = name }
                }
                await reload()
            } catch {
                await MainActor.run {
                    // Cancelled by the user: the Cancel button already reset the state.
                    guard pullID == id, !(error is CancellationError), !Task.isCancelled else { return }
                    progress = OllamaClient.PullProgress(status: "Download failed: \(error.localizedDescription)")
                    pullTask = nil
                }
            }
        }
    }

    private func delete(_ name: String) {
        Alerts.confirmDestructive("Delete “\(name)”?",
                                  message: "The model is removed from Ollama and has to be downloaded again to use it.",
                                  actionTitle: "Delete") { confirmed in
            if confirmed { performDelete(name) }
        }
    }

    private func performDelete(_ name: String) {
        Task {
            do {
                try await client.delete(name)
                if selectedModel == name { selectedModel = "" }
            } catch {
                status = error.localizedDescription
            }
            await reload()
        }
    }
}

/// "Restore Defaults" row shared by the tabs.
private struct RestoreDefaultsButton: View {
    let keys: [String]

    var body: some View {
        HStack {
            Spacer()
            Button("Restore Defaults") { EditorSettings.reset(keys) }
        }
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @AppStorage(SettingsKey.restoreStateOnLaunch) private var restoreState = false
    @AppStorage(SettingsKey.restoreTabsOnLaunch) private var restoreTabs = false
    @AppStorage(SettingsKey.showWelcomeAtLaunch) private var showWelcome = true
    @AppStorage(SettingsKey.autoSaveEnabled) private var autoSave = false
    @AppStorage(SettingsKey.autoSaveDelay) private var autoSaveDelay = 2.0
    @AppStorage(SettingsKey.confirmDelete) private var confirmDelete = true
    @AppStorage(SettingsKey.showHiddenFiles) private var showHiddenFiles = false
    @AppStorage(SettingsKey.excludedNames) private var excludedNames = EditorSettings.defaultExcludedNames
    @AppStorage(SettingsKey.newFileExtension) private var newFileExtension = "md"
    @AppStorage(SettingsKey.spotlightIndexing) private var spotlightIndexing = true

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Show the Welcome window at launch", isOn: $showWelcome)
                Toggle("Restore window layout on launch", isOn: $restoreState)
                Toggle("Reopen the last project and tabs on launch", isOn: $restoreTabs)
            }

            Section("Saving") {
                Toggle("Auto-save files", isOn: $autoSave)
                SliderRow(title: "Save after", value: $autoSaveDelay, range: 0.5...10, step: 0.5) {
                    String(format: "%.1f s", $0)
                }
                .disabled(!autoSave)
                .help("Untitled documents are never saved automatically. On-save cleanups are in the Editor pane.")
            }

            Section("Files") {
                Picker("Default extension for new files", selection: $newFileExtension) {
                    ForEach(["md", "txt", "swift", "py", "js", "ts", "json", "html", "tex"], id: \.self) { ext in
                        Text(".\(ext)").tag(ext)
                    }
                }
                Toggle("Ask before moving files to the Trash", isOn: $confirmDelete)
                Toggle("Show hidden files (names starting with “.”)", isOn: $showHiddenFiles)
                Toggle("Show recent documents and projects in Spotlight", isOn: $spotlightIndexing)
                    .onChange(of: spotlightIndexing) { _ in
                        let recents = RecentItemsStore.shared
                        SpotlightIndexer.reindex(files: recents.existingFiles, projects: recents.existingProjects)
                    }
                TextField("Hidden folders and files", text: $excludedNames, prompt: Text(".git, node_modules"))
                    .font(.body.monospaced())
                    .help("Comma-separated names the sidebar and project search skip.")
            }

            RestoreDefaultsButton(keys: [
                SettingsKey.showWelcomeAtLaunch, SettingsKey.restoreStateOnLaunch, SettingsKey.restoreTabsOnLaunch,
                SettingsKey.autoSaveEnabled,
                SettingsKey.autoSaveDelay, SettingsKey.confirmDelete, SettingsKey.showHiddenFiles,
                SettingsKey.excludedNames, SettingsKey.newFileExtension, SettingsKey.spotlightIndexing
            ])
        }
        .formStyle(.grouped)
    }
}

// MARK: - Appearance

private struct AppearanceSettingsTab: View {
    @AppStorage(SettingsKey.appearance) private var appearance = AppAppearance.system.rawValue
    @AppStorage(SettingsKey.editorTheme) private var editorTheme = "auto"
    @AppStorage(SettingsKey.showStatusBar) private var showStatusBar = true
    @AppStorage(SettingsKey.compactTabs) private var compactTabs = false

    @State private var importError: String?
    @State private var themeRevision = 0

    private func importTheme() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.message = "Choose a VS Code color theme (.json) or a TextMate theme (.tmTheme)."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            editorTheme = try ImportedThemes.importTheme(at: url)
            importError = nil
            themeRevision += 1
        } catch {
            importError = error.localizedDescription
        }
    }

    var body: some View {
        Form {
            Section("Window") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Show status bar", isOn: $showStatusBar)
                Toggle("Compact tabs", isOn: $compactTabs)
                Text("macOS draws the toolbar: choose View ▸ Customize Toolbar… to change its buttons.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Editor Theme") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                    ThemeSwatch(title: "Automatic", subtitle: "Xcode Light / Dark", themes: [.xcodeLight, .xcodeDark],
                                isSelected: editorTheme == "auto") { editorTheme = "auto" }
                    ForEach(Theme.allThemes, id: \.id) { theme in
                        ThemeSwatch(title: theme.name, subtitle: nil, themes: [theme],
                                    isSelected: editorTheme == theme.id) { editorTheme = theme.id }
                    }
                }
                .padding(.vertical, 4)
                .id(themeRevision)
                HStack {
                    Button("Import Theme…", action: importTheme)
                        .help("Import a VS Code color theme (.json) or a TextMate theme (.tmTheme)")
                    Button("Show Themes Folder") {
                        try? FileManager.default.createDirectory(at: ImportedThemes.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ImportedThemes.folder)
                    }
                }
                if let importError {
                    Label(importError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            RestoreDefaultsButton(keys: [
                SettingsKey.appearance, SettingsKey.editorTheme, SettingsKey.showStatusBar, SettingsKey.compactTabs
            ])
        }
        .formStyle(.grouped)
    }
}

/// A clickable preview of one (or, for "Automatic", two) editor themes.
private struct ThemeSwatch: View {
    let title: String
    let subtitle: String?
    let themes: [Theme]
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(themes, id: \.id) { theme in
                        sample(theme)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1)
                )
                HStack(spacing: 4) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                    }
                    Text(title).font(.callout).fontWeight(.medium)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func sample(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            (Text("func ").foregroundColor(theme.keywordColor)
                + Text("greet").foregroundColor(theme.typeColor)
                + Text("() {").foregroundColor(theme.textColor))
            (Text("  let n = ").foregroundColor(theme.keywordColor)
                + Text("42").foregroundColor(theme.numberColor))
            (Text("  print(").foregroundColor(theme.textColor)
                + Text("\"hi\"").foregroundColor(theme.stringColor)
                + Text(")").foregroundColor(theme.textColor))
            Text("  // done").foregroundColor(theme.commentColor)
        }
        .font(.caption.monospaced())
        .padding(8)
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.backgroundColor)
    }
}

// MARK: - Editor

private struct EditorSettingsTab: View {
    @AppStorage(SettingsKey.fontName) private var fontName = ""
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorSettings.defaultFontSize
    @AppStorage(SettingsKey.lineSpacing) private var lineSpacing = 1.2
    @AppStorage(SettingsKey.tabWidth) private var tabWidth = 4
    @AppStorage(SettingsKey.insertSpaces) private var insertSpaces = true
    @AppStorage(SettingsKey.wordWrap) private var wordWrap = true
    @AppStorage(SettingsKey.showLineNumbers) private var showLineNumbers = true
    @AppStorage(SettingsKey.highlightCurrentLine) private var highlightCurrentLine = true
    @AppStorage(SettingsKey.showInvisibles) private var showInvisibles = false
    @AppStorage(SettingsKey.autoIndent) private var autoIndent = true
    @AppStorage(SettingsKey.autoClosePairs) private var autoClosePairs = true
    @AppStorage(SettingsKey.spellCheck) private var spellCheck = false
    @AppStorage(SettingsKey.lspCompletions) private var completions = true
    @AppStorage(SettingsKey.snippets) private var snippets = true
    @AppStorage(SettingsKey.latexmkOnSave) private var latexmkOnSave = false
    @AppStorage(SettingsKey.listContinuation) private var listContinuation = true
    @AppStorage(SettingsKey.smartTypography) private var smartTypography = false
    @AppStorage(SettingsKey.lint) private var lint = true
    @AppStorage(SettingsKey.syntaxEngine) private var syntaxEngine = "automatic"
    @AppStorage(SettingsKey.scaledHeadings) private var scaledHeadings = true
    @AppStorage(SettingsKey.showMinimap) private var showMinimap = false
    @AppStorage(SettingsKey.indentGuides) private var indentGuides = true
    @AppStorage(SettingsKey.rulers) private var rulers = ""
    @AppStorage(SettingsKey.showTrailingWhitespace) private var showTrailingWhitespace = false
    @AppStorage(SettingsKey.inlineBlame) private var inlineBlame = false
    @AppStorage(SettingsKey.inlayHints) private var inlayHints = true
    @AppStorage(SettingsKey.errorLens) private var errorLens = false
    @AppStorage(SettingsKey.semanticTokens) private var semanticTokens = false
    @AppStorage(SettingsKey.codeLens) private var codeLens = false
    @AppStorage(SettingsKey.lightbulb) private var lightbulb = true
    @AppStorage(SettingsKey.bracketPairColors) private var bracketPairColors = false
    @AppStorage(SettingsKey.fixAllOnSave) private var fixAllOnSave = false
    @AppStorage(SettingsKey.organizeImportsOnSave) private var organizeImportsOnSave = false
    @AppStorage(SettingsKey.showJumpBar) private var showJumpBar = true
    @AppStorage(SettingsKey.stickyScroll) private var stickyScroll = true
    @AppStorage(SettingsKey.styleCheck) private var styleCheck = false
    @AppStorage(SettingsKey.typewriterScrolling) private var typewriterScrolling = false
    @AppStorage(SettingsKey.dailyNotesFolder) private var dailyNotesFolder = ""
    @AppStorage(SettingsKey.dailyNoteTemplate) private var dailyNoteTemplate = ""
    @AppStorage(SettingsKey.externalFormatter) private var externalFormatter = true
    @AppStorage(SettingsKey.formatOnSave) private var formatOnSave = false
    @AppStorage(SettingsKey.fixOnSave) private var fixOnSave = false
    @AppStorage(SettingsKey.trimTrailingWhitespace) private var trimTrailingWhitespace = false
    @AppStorage(SettingsKey.ensureFinalNewline) private var ensureFinalNewline = false
    @AppStorage(SettingsKey.calcEnabled) private var calcEnabled = true
    @AppStorage(SettingsKey.calcInline) private var calcInline = true
    @AppStorage(SettingsKey.calcBlocks) private var calcBlocks = true
    @AppStorage(SettingsKey.calcTables) private var calcTables = true
    @AppStorage(SettingsKey.calcInPreview) private var calcInPreview = true
    @AppStorage(SettingsKey.calcPrecision) private var calcPrecision = 6

    @State private var fonts: [String] = []

    var body: some View {
        Form {
            Section("Font") {
                Picker("Font", selection: $fontName) {
                    Text("System Monospaced").tag("")
                    ForEach(fonts, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }
                SliderRow(title: "Size", value: $fontSize, range: 8...36, step: 1) { "\(Int($0)) pt" }
                SliderRow(title: "Line spacing", value: $lineSpacing, range: 1.0...2.0, step: 0.05) {
                    String(format: "%.2f×", $0)
                }
                Text("The quick brown fox → { return 0x2A; } // 0O 1lI")
                    .font(Font(EditorSettings.editorFont(name: fontName, size: CGFloat(fontSize)) as CTFont))
                    .lineLimit(1)
                    .padding(.vertical, 4)
            }

            Section("Indentation") {
                Picker("Tab width", selection: $tabWidth) {
                    ForEach([2, 3, 4, 8], id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Insert spaces when pressing Tab", isOn: $insertSpaces)
                Toggle("Auto-indent new lines", isOn: $autoIndent)
                Toggle("Auto-close brackets and quotes", isOn: $autoClosePairs)
            }

            Section("Display") {
                Picker("Syntax highlighting", selection: $syntaxEngine) {
                    ForEach(SyntaxEngine.allCases) { engine in
                        Text(engine.title).tag(engine.rawValue)
                    }
                }
                Toggle("Larger headings in Markdown and LaTeX", isOn: $scaledHeadings)
                Toggle("Wrap long lines", isOn: $wordWrap)
                Toggle("Show line numbers", isOn: $showLineNumbers)
                Toggle("Show minimap", isOn: $showMinimap)
                Toggle("Show the jump bar (file and symbol path) above the editor", isOn: $showJumpBar)
                Toggle("Sticky scroll: keep the enclosing scopes or headings at the top", isOn: $stickyScroll)
                Toggle("Highlight current line", isOn: $highlightCurrentLine)
                Toggle("Show invisible characters", isOn: $showInvisibles)
                Toggle("Show indentation guides in code", isOn: $indentGuides)
                Toggle("Show trailing spaces", isOn: $showTrailingWhitespace)
                Toggle("Show who last changed the current line (Git)", isOn: $inlineBlame)
                Toggle("Inlay hints: show inferred types and parameter names from the language server", isOn: $inlayHints)
                Toggle("Error Lens: show each problem at the end of its line", isOn: $errorLens)
                Toggle("Color matching brackets by nesting level", isOn: $bracketPairColors)
                Toggle("Code lens: show references and tests from the language server after the line", isOn: $codeLens)
                Toggle("Semantic highlighting from the language server (experimental)", isOn: $semanticTokens)
                TextField("Column rulers", text: $rulers, prompt: Text("80, 120"))
                    .help("Columns where a vertical guide is drawn, separated by commas. Leave empty for none.")
            }

            Section("Writing") {
                Toggle("Style check: filler words, adverbs, clichés and repeated words", isOn: $styleCheck)
                Toggle("Typewriter scrolling (keep the current line in the middle)", isOn: $typewriterScrolling)
                TextField("Daily notes folder", text: $dailyNotesFolder, prompt: Text("Daily (in the project or ~/Documents/Notes)"))
                    .help("File ▸ Open Today’s Note creates and opens <folder>/<date>.md here.")
                TextField("Daily note template", text: $dailyNoteTemplate,
                          prompt: Text("# {{weekday}}, {{date}}"), axis: .vertical)
                    .lineLimit(2...6)
                    .font(.body.monospaced())
                    .help("{{date}}, {{time}}, {{weekday}}, {{title}} and {{date:FORMAT}} are filled in.")
            }

            Section("Assistance") {
                Toggle("Code completion from the language server", isOn: $completions)
                Toggle("Show a light bulb in the gutter when the language server has quick fixes", isOn: $lightbulb)
                Toggle("Snippets in the completion list (Tab jumps between fields)", isOn: $snippets)
                Toggle("Continue lists, quotes and task lists on Return", isOn: $listContinuation)
                Toggle("Build LaTeX with latexmk on save (reruns, biber/bibtex)", isOn: $latexmkOnSave)
                    .help("Needs latexmk from MacTeX or BasicTeX. The live preview still uses a single fast pass.")
                Toggle("Smart quotes, dashes and ellipses in Markdown and text", isOn: $smartTypography)
                Toggle("Check structure of Markdown, LaTeX, HTML, JSON, XML and YAML", isOn: $lint)
                Toggle("Check spelling while typing", isOn: $spellCheck)
            }

            Section("Calculations") {
                Toggle("Show calculation results", isOn: $calcEnabled)
                Group {
                    Toggle("Inline: “(12 + 8) * 1.19 =” shows the result (in code files: inside comments)", isOn: $calcInline)
                    Toggle("Calc blocks: ```calc with variables, “total” and one result per line", isOn: $calcBlocks)
                    Toggle("Table formulas: =SUM(above), =AVG(B), =B2*C2 in Markdown tables", isOn: $calcTables)
                    Toggle("Show results in the preview", isOn: $calcInPreview)
                    Stepper("Decimal places: \(calcPrecision)", value: $calcPrecision, in: 0...12)
                }
                .disabled(!calcEnabled)
                Text("Press Tab after “=” or click a result to insert it. Help ▸ U-Editor Help describes variables and functions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("When Saving") {
                Toggle("Trim trailing whitespace", isOn: $trimTrailingWhitespace)
                Toggle("Ensure the file ends with a newline", isOn: $ensureFinalNewline)
                Toggle("Fix all problems with the language server on ⌘S", isOn: $fixAllOnSave)
                Toggle("Organize imports with the language server on ⌘S", isOn: $organizeImportsOnSave)
                Toggle("Format the document on ⌘S", isOn: $formatOnSave)
                    .disabled(!externalFormatter)
                Toggle("Run the language's auto-fixer on ⌘S (e.g. ruff --fix)", isOn: $fixOnSave)
                    .help("Uses the optional \"fix\" command of the language pack. Languages without one are not changed.")
            }

            Section("Formatting") {
                Toggle("Format Document uses the installed formatter", isOn: $externalFormatter)
                    .help("prettier, swift-format or swiftformat, ruff or black, gofmt, rustfmt, clang-format, shfmt, rubocop, ktlint, stylua or taplo — whichever is installed. Project configuration files apply.")
                Text("Without an installed formatter, Format Document fixes indentation and whitespace.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            KeymapAndVimSettingsSections()

            RestoreDefaultsButton(keys: [
                SettingsKey.fontName, SettingsKey.fontSize, SettingsKey.lineSpacing, SettingsKey.tabWidth,
                SettingsKey.insertSpaces, SettingsKey.wordWrap, SettingsKey.showLineNumbers,
                SettingsKey.highlightCurrentLine, SettingsKey.showInvisibles, SettingsKey.autoIndent,
                SettingsKey.autoClosePairs, SettingsKey.spellCheck, SettingsKey.lspCompletions,
                SettingsKey.trimTrailingWhitespace, SettingsKey.ensureFinalNewline,
                SettingsKey.snippets, SettingsKey.latexmkOnSave, SettingsKey.listContinuation, SettingsKey.smartTypography, SettingsKey.lint,
                SettingsKey.syntaxEngine, SettingsKey.scaledHeadings, SettingsKey.showMinimap, SettingsKey.externalFormatter,
                SettingsKey.indentGuides, SettingsKey.rulers, SettingsKey.showTrailingWhitespace, SettingsKey.inlineBlame,
                SettingsKey.inlayHints, SettingsKey.errorLens, SettingsKey.bracketPairColors, SettingsKey.codeLens,
                SettingsKey.semanticTokens, SettingsKey.lightbulb, SettingsKey.fixAllOnSave,
                SettingsKey.organizeImportsOnSave,
                SettingsKey.showJumpBar, SettingsKey.stickyScroll, SettingsKey.styleCheck, SettingsKey.typewriterScrolling,
                SettingsKey.dailyNotesFolder, SettingsKey.dailyNoteTemplate,
                SettingsKey.formatOnSave, SettingsKey.fixOnSave,
                SettingsKey.calcEnabled, SettingsKey.calcInline, SettingsKey.calcBlocks, SettingsKey.calcTables,
                SettingsKey.calcInPreview, SettingsKey.calcPrecision
            ])
        }
        .formStyle(.grouped)
        .onAppear {
            if fonts.isEmpty { fonts = EditorSettings.availableMonospacedFonts() }
        }
    }
}

// MARK: - AI

private struct AISettingsTab: View {
    @AppStorage(SettingsKey.aiDefaultProvider) private var defaultProvider = AIProvider.claude.rawValue
    @AppStorage(SettingsKey.aiModel(.claude)) private var claudeModel = ""
    @AppStorage(SettingsKey.aiModel(.openai)) private var openAIModel = ""
    @AppStorage(SettingsKey.aiModel(.gemini)) private var geminiModel = ""
    @AppStorage(SettingsKey.aiModel(.ollama)) private var ollamaModel = ""
    @AppStorage(SettingsKey.aiTemperature) private var temperature = 0.7
    @AppStorage(SettingsKey.aiMaxTokens) private var maxTokens = 16000
    @AppStorage(SettingsKey.aiSendWithEnter) private var sendWithEnter = true
    @AppStorage(SettingsKey.aiIncludeContext) private var includeContext = true
    @AppStorage(SettingsKey.aiCustomInstructions) private var customInstructions = ""
    @AppStorage(SettingsKey.ollamaURL) private var ollamaURL = EditorSettings.defaultOllamaURL
    @AppStorage(SettingsKey.aiInlineSuggestions) private var inlineSuggestions = false
    @AppStorage(SettingsKey.aiInlineProvider) private var inlineProvider = ""
    @AppStorage(SettingsKey.aiInlineModel) private var inlineModel = ""

    @State private var showKeys = false

    var body: some View {
        Form {
            Section("Provider") {
                Picker("Default provider", selection: $defaultProvider) {
                    ForEach(AIProvider.chatProviders, id: \.self) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                LabeledContent("API keys") {
                    Button("Manage API Keys…") { showKeys = true }
                }
                .help("API keys are stored in your Keychain.")
                LabeledContent("Apple Intelligence") {
                    if let reason = AppleIntelligence.unavailableReason {
                        Label(reason, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("On-device model ready", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .help("Apple's on-device model is free, private and works offline. It has a smaller context than cloud models.")
            }

            Section("Models") {
                modelRow(.claude, $claudeModel)
                modelRow(.openai, $openAIModel)
                modelRow(.gemini, $geminiModel)
                modelRow(.ollama, $ollamaModel)
                TextField("Ollama server", text: $ollamaURL, prompt: Text(EditorSettings.defaultOllamaURL))
            }

            OllamaModelsSection(selectedModel: $ollamaModel, serverURL: ollamaURL)

            Section("Inline Suggestions") {
                Toggle("Suggest code and text while typing", isOn: $inlineSuggestions)
                Picker("Provider", selection: $inlineProvider) {
                    Text("Same as the chat").tag("")
                    ForEach(AIProvider.chatProviders, id: \.self) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                .disabled(!inlineSuggestions)
                TextField("Model", text: $inlineModel,
                          prompt: Text(InlineSuggestionService.model(for: AIProvider(rawValue: inlineProvider) ?? InlineSuggestionService.provider) ?? "default"))
                    .disabled(!inlineSuggestions)
                Text("Tab inserts a suggestion; Esc or typing dismisses it. Each suggestion is a request to the provider.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Responses") {
                SliderRow(title: "Temperature", value: $temperature, range: 0...1, step: 0.05) { String(format: "%.2f", $0) }
                    .help("Current Claude models choose their own sampling; the temperature applies to the other providers.")
                Picker("Maximum answer length", selection: $maxTokens) {
                    Text("Short (1,024 tokens)").tag(1024)
                    Text("Medium (4,096 tokens)").tag(4096)
                    Text("Long (8,192 tokens)").tag(8192)
                    Text("Very long (16,000 tokens)").tag(16000)
                    Text("Maximum (32,000 tokens)").tag(32000)
                }
            }

            Section("Chat") {
                Picker("Send message with", selection: $sendWithEnter) {
                    Text("Return (⇧Return for a new line)").tag(true)
                    Text("⌘Return (Return for a new line)").tag(false)
                }
                Toggle("Include editor context (selection, file) by default", isOn: $includeContext)
                TextField("Custom instructions", text: $customInstructions,
                          prompt: Text("For example: Answer in German."), axis: .vertical)
                    .lineLimit(3...8)
                    .help("Added to every conversation.")
            }

            RestoreDefaultsButton(keys: [
                SettingsKey.aiModel(.claude), SettingsKey.aiModel(.openai), SettingsKey.aiModel(.gemini),
                SettingsKey.aiModel(.ollama), SettingsKey.aiTemperature, SettingsKey.aiMaxTokens,
                SettingsKey.aiSendWithEnter, SettingsKey.aiIncludeContext, SettingsKey.aiCustomInstructions,
                SettingsKey.aiInlineSuggestions, SettingsKey.aiInlineProvider, SettingsKey.aiInlineModel,
                SettingsKey.aiDefaultProvider,
                SettingsKey.ollamaURL
            ])
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showKeys) {
            CredentialSetupSheet { showKeys = false }
        }
    }

    /// A model field with the suggested models in a menu next to it (empty = the provider's default).
    private func modelRow(_ provider: AIProvider, _ binding: Binding<String>) -> some View {
        let suggestions = EditorSettings.suggestedModels(for: provider)
        return LabeledContent(provider.displayName) {
            HStack {
                TextField(provider.displayName, text: binding, prompt: Text(suggestions.first ?? "model"))
                    .labelsHidden()
                    .font(.body.monospaced())
                Menu {
                    ForEach(suggestions, id: \.self) { model in
                        Button(model) { binding.wrappedValue = model }
                    }
                    Divider()
                    Button("Use Default") { binding.wrappedValue = "" }
                } label: {
                    Label("Suggested Models", systemImage: "chevron.down")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }
}

// MARK: - Preview

private struct PreviewSettingsTab: View {
    @AppStorage(SettingsKey.previewFontSize) private var fontSize = 16.0
    @AppStorage(SettingsKey.previewMath) private var math = true
    @AppStorage(SettingsKey.previewCodeHighlighting) private var codeHighlighting = true
    @AppStorage(SettingsKey.previewScrollSync) private var scrollSync = true
    @AppStorage(SettingsKey.calcInPreview) private var calcInPreview = true
    @AppStorage(SettingsKey.previewPages) private var pages = false
    @AppStorage(SettingsKey.pageSize) private var paper = PaperSize.a4.rawValue
    @AppStorage(SettingsKey.pageLandscape) private var landscape = false
    @AppStorage(SettingsKey.pageMarginTop) private var marginTop = 25.4
    @AppStorage(SettingsKey.pageMarginBottom) private var marginBottom = 25.4
    @AppStorage(SettingsKey.pageMarginLeft) private var marginLeft = 25.4
    @AppStorage(SettingsKey.pageMarginRight) private var marginRight = 25.4
    @AppStorage(SettingsKey.pageHeaderLeft) private var headerLeft = ""
    @AppStorage(SettingsKey.pageHeaderRight) private var headerRight = ""
    @AppStorage(SettingsKey.pageFooterLeft) private var footerLeft = ""
    @AppStorage(SettingsKey.pageFooterRight) private var footerRight = ""
    @AppStorage(SettingsKey.pageShowNumbers) private var showNumbers = true
    @AppStorage(SettingsKey.pageNumbersInFooter) private var numbersInFooter = true

    var body: some View {
        Form {
            Section("Rendering") {
                SliderRow(title: "Text size", value: $fontSize, range: 11...28, step: 1) { "\(Int($0)) px" }
                Toggle("Typeset math ($…$, $$…$$) with MathJax", isOn: $math)
                Toggle("Highlight code blocks", isOn: $codeHighlighting)
                Toggle("Show calculation results", isOn: $calcInPreview)
                Toggle("Sync scrolling between editor and preview", isOn: $scrollSync)
            }
            Section("Pages") {
                Toggle("Show Markdown and LaTeX as pages", isOn: $pages)
                Picker("Paper", selection: $paper) {
                    ForEach(PaperSize.allCases) { size in
                        Text(size.title).tag(size.rawValue)
                    }
                }
                Picker("Orientation", selection: $landscape) {
                    Text("Portrait").tag(false)
                    Text("Landscape").tag(true)
                }
                .pickerStyle(.segmented)
                marginRow("Top margin", value: $marginTop)
                marginRow("Bottom margin", value: $marginBottom)
                marginRow("Left margin", value: $marginLeft)
                marginRow("Right margin", value: $marginRight)
            }
            Section("Header and Footer") {
                HStack {
                    TextField("Header left", text: $headerLeft)
                    TextField("Header right", text: $headerRight)
                }
                HStack {
                    TextField("Footer left", text: $footerLeft)
                    TextField("Footer right", text: $footerRight)
                }
                Toggle("Page numbers", isOn: $showNumbers)
                Picker("Page numbers in", selection: $numbersInFooter) {
                    Text("Footer").tag(true)
                    Text("Header").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(!showNumbers)
            }
            RestoreDefaultsButton(keys: [
                SettingsKey.previewFontSize, SettingsKey.previewMath, SettingsKey.previewCodeHighlighting,
                SettingsKey.previewScrollSync, SettingsKey.calcInPreview, SettingsKey.previewPages, SettingsKey.pageSize,
                SettingsKey.pageLandscape, SettingsKey.pageMarginTop, SettingsKey.pageMarginBottom,
                SettingsKey.pageMarginLeft, SettingsKey.pageMarginRight, SettingsKey.pageHeaderLeft,
                SettingsKey.pageHeaderRight, SettingsKey.pageFooterLeft, SettingsKey.pageFooterRight,
                SettingsKey.pageShowNumbers, SettingsKey.pageNumbersInFooter
            ])
        }
        .formStyle(.grouped)
    }

    private func marginRow(_ title: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            Stepper(value: value, in: 0...80, step: 1) {
                Text(String(format: "%.1f mm", value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Console

private struct ConsoleSettingsTab: View {
    @AppStorage(SettingsKey.consoleFontSize) private var consoleFontSize = 11.0
    @AppStorage(SettingsKey.clearConsoleOnBuild) private var clearOnBuild = false
    @AppStorage(SettingsKey.terminalShell) private var shell = ""

    var body: some View {
        Form {
            Section("Console") {
                SliderRow(title: "Font size", value: $consoleFontSize, range: 9...20, step: 1) { "\(Int($0)) pt" }
                Toggle("Clear the console before each build or run", isOn: $clearOnBuild)
            }
            Section("Terminal") {
                Picker("Shell", selection: $shell) {
                    Text("Login shell (\(ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"))").tag("")
                    ForEach(EditorSettings.installedShells(), id: \.self) { path in
                        Text(path).tag(path)
                    }
                    if !shell.isEmpty && !EditorSettings.installedShells().contains(shell) {
                        Text("\(shell) (not installed: the login shell is used)").tag(shell)
                    }
                }
                Text("Applies to terminals opened after the change.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            RestoreDefaultsButton(keys: [SettingsKey.consoleFontSize, SettingsKey.clearConsoleOnBuild, SettingsKey.terminalShell])
        }
        .formStyle(.grouped)
    }
}

#endif
