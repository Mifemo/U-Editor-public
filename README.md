# U-Editor

U-Editor is a native Swift code/text editor for **macOS 26 Tahoe+** (iOS 15+ partially supported) with a companion
command-line tool. It is built with SwiftUI/AppKit and [The Composable Architecture (TCA)](https://github.com/pointfreeco/swift-composable-architecture).

| Product | What it is | Source |
|---|---|---|
| `U-Editor` | GUI editor: library `UEditorKit` (all app code) started by the executable `U-Editor-App` or the Xcode app target | `Targets/U-EditorCore`, `Targets/U-EditorApp` |
| `U-Editor-CLI` | `u-editor` command: build, format, scaffold, export, parse, run, fmt, lint, doctor | `Targets/U-Editor-CLI` |
| Markdown core | Parser, renderers, exporters and importers shared by the app | `Targets/MarkdownCore` |
| Text engine | `TextEngineLib`: text buffer, find/replace, `.editorconfig` (app and CLI) | `Targets/TextEngineLib` |
| Placeholder packages | Unlinked, kept for a future modular split | `Packages/*` |
| Xcode app bundle | App target with App Intents and the Quick Look extension (XcodeGen) | `Xcode/project.yml` |

## Features (GUI)

- **Native macOS 26 design** following Apple's Human Interface Guidelines: unified customizable toolbar, sidebar
  and inspector on Liquid Glass, standard menus and shortcuts, VoiceOver and keyboard support (see
  [docs/DESIGN.md](docs/DESIGN.md)).
- **Welcome window and two modes**: the Xcode-style Welcome window opens files, folders, templates (about 30
  document formats) and recent items. **Document mode** is a lean writing view (outline, editor, preview); **Project mode**
  is the full IDE. Switch with ⌃⌥⌘1 / ⌃⌥⌘2. More windows with File ▸ New Window (⌥⇧⌘N) or a tab's Move to New
  Window; closing a window or quitting asks about unsaved documents.
- **Layouts per tab**: Source, Source + Preview, Preview, and a **Visual (WYSIWYG) Markdown editor** that writes
  Markdown back without rewriting untouched paragraphs. Focus mode, split editor, preview in a separate window.
- **Calculations** (on/off with ƒ or ⌥⌘=): `(12 + 8) * 1.19 =` shows its result inline in any file (in comments
  in code), variables, ```` ```calc ```` blocks and `.calc` files, and table formulas such as `=SUM(above)`.
- **Highlighting**: tree-sitter for 17 languages combined with a fast lexer for about 40 more, rich Markdown /
  LaTeX / HTML highlighting with code blocks in their own language, TODO markers, optional minimap.
- **Writing**: formatting commands for Markdown, LaTeX and HTML, list continuation, snippets with placeholders (built-in starters for 19 languages),
  smart typography, image paste into `assets/`, embeds (`![[file]]`), outline, folding, table of contents, Tidy
  Markdown, text statistics, structure checks.
- **Preview**: GitHub-flavoured Markdown, footnotes, admonitions, math (MathJax), code highlighting, scroll sync,
  find, page view (A4/Letter…) with margins, header and footer; LaTeX compiled to PDF when TeX is installed.
- **LaTeX**: magic comments (`% !TEX root`, `% !TEX program`), root detection for included files, TeX log errors in
  Issues, SyncTeX (⌘-click in the PDF jumps to source), symbol insert, markup commands and word count (`texcount` optional).
- **Export and import**: PDF, HTML, Markdown, LaTeX, RTF, plain text, Word and Pages; import Word, RTF, Pages,
  HTML and LaTeX as Markdown; Quick Look viewers for images, PDFs and Office files.
- **Office and ebook import**: Word (`.docx`), OpenDocument text, sheets and slides (`.odt`, `.ods`, `.odp`), Excel (`.xlsx`), PowerPoint (`.pptx`), EPUB, Numbers and Keynote previews, and Google Docs / Sheets / Slides links convert to Markdown (tables and slide sections kept). Legacy `.doc`, `.xls` and `.ppt` need LibreOffice (`soffice`), except `.doc` on macOS, which uses `textutil`.
- **Tables and data files**: CSV, TSV and PSV open as a sortable, filterable grid with inline edit and Apply to Document (Editor ▸ Show as Table). SQLite and Parquet files browse as read-only tables (`sqlite3`; Parquet needs `duckdb`).
- **More importers**: OPML outlines, Jupyter notebooks, SRT/VTT subtitles, iCalendar and vCard, BibTeX, RIS, email (EML, MBOX), Fountain screenplays (`.fountain`), MHTML and Safari web archives convert to Markdown via File ▸ Import as Markdown (no extra installs).
- **IDE**: sidebar (files, search and replace across the project, outline, issues, TODOs), Open Quickly (⇧⌘O),
  command palette (⌥⇧⌘A), tabs with ⌘1…9 / ⌃Tab / reopen closed tab / drag to reorder, LSP diagnostics, completion and navigation,
  Build & Run for many build systems and single files in about 30 languages, run configurations, debugger
  (lldb-dap, debugpy, Delve) with breakpoints, pause, stepping, call stack and variables, external formatters with
  format on save.
- **Specialty tools**: G-code toolpath preview (G0–G3 arcs, layers by Z, bounds and length), an AppleScript dictionary browser (`.sdef` files or any app), COBOL 7/72 fixed-form rulers with column shading and a Fortran column-132 ruler, and COPY / copybook opening. Product ▸ Specialty Tools and the command palette.
- **Code editing**: several cursors (⌘D, ⌃⌘G, ⌃⇧↑/↓, column selection), line tools and case conversion,
  Expand/Shrink Selection, Find References, Rename Symbol, a jump bar with the symbol path, bookmarks,
  indentation guides and rulers, user snippets (VS Code format), Emmet in HTML, encodings and line endings, Local
  History, Compare (saved, clipboard, file), merge-conflict resolution, imported VS Code/TextMate themes.
- **File history and merges**: File ▸ File History… lists Git commits (following renames) and Local History versions in one
  timeline, with a diff and Restore; File ▸ Resolve Merge Conflicts… is a 3-way merge sheet (ours, theirs, result).
- **Notes and writing**: wiki-links with `[[` completion and ⌘-click, backlinks and unlinked mentions, tags, daily
  notes (also from Shortcuts and Control Center), your own templates, table formatting with Tab navigation,
  footnotes, writing goals, a style check, typewriter scrolling and sentence/paragraph focus, Paste as Markdown,
  Mermaid diagrams in the preview.
- **Tools**: tasks (`.ueditor/tasks.json`, VS Code tasks, npm scripts, Makefile targets), a Test Explorer (Swift,
  pytest, Cargo, Go), a SwiftTerm terminal with tabs, conditional breakpoints and logpoints, watch expressions and
  Evaluate.
- **Git**: status, diff, staging, commit, branches, fetch / pull / push, stash, discard, blame in the status bar,
  a Pull Requests tab lists GitHub pull requests and GitLab merge requests and checks them out
  (tokens in Settings ▸ Accounts, stored in the Keychain).
- **Terminal and console**: PTY terminal with a shell picker, build console with compiler-error parsing.
- **Data**: a Navigator ▸ Data tab connects to SQLite, PostgreSQL or MySQL and browses tables; ⌘↩ runs the statement in a `.sql` file and shows the rows in a result grid (needs `sqlite3`, `psql` or `mysql`). ⌘↩ in a `.http` / `.rest` file sends the request and shows status, headers and pretty JSON, with environments from `http-client.env.json`. Product ▸ Data has the same commands.
- **Build ecosystems**: Maven, Gradle, Swift Package, Xcode, .NET, CMake, npm, Cargo, Go, Composer, Bundler and Lazarus projects add build and run tasks to Product ▸ Run Task…. Navigate ▸ Switch Between Header and Source (⌃⌘↑) opens the matching header or source file.
- **Notebook**: runs `# %%` cells and `.Rmd` / `.qmd` / `.ipynb` cells in Python, R or Julia, shows text and image
  output in a bottom tab, edits `.ipynb` cells, and Knits or Renders R Markdown and Quarto (needs `Rscript` or `quarto`).
- **REPL and Environment**: send a line, selection, chunk or file to a Python or R REPL (⌘↩ / ⇧⌘↩); the Environment pane
  shows variables, plots and data frames; Run and the REPL use the project's `.venv`, uv, Poetry or conda Python.
  Needs `python3` or `R`; IPython and radian are optional. Scratch files for about nine languages (File ▸ New Scratch File).
- **AI**: chat with on-device Apple Intelligence, Claude, OpenAI, Gemini and Ollama (with model downloads); editor
  context; Copy / Insert code blocks; optional inline suggestions while typing (Tab accepts); AI actions (edit the
  selection with a reviewed diff, explain, fix, document, summarize) and generated commit messages; API keys in the
  Keychain.
- **macOS 26 integration**: Writing Tools in prose (never in code), Translate Selection, on-device audio
  transcription, Spotlight, Handoff, Services, Share, Shortcuts/Siri actions (App Intents), a Control Center control
  and a Quick Look preview for Markdown and LaTeX.
- **Help**: Help ▸ U-Editor Guide (⌘?) and 27 syntax guides; Help ▸ Keyboard Shortcuts (⌃⌘K).
- Settings for nearly everything (General, Appearance, Editor, Preview, AI, Console, Accounts);
  themes; session restore; auto-save.

## Quick start

```bash
# Build tools: Xcode 26+ (Swift 6.2 toolchain), macOS 26+
unset GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_COUNT   # these can break SwiftPM dependency fetches
swift build
swift test                    # unit tests: Tests/AppTests, Tests/CLIUnitTests, Tests/TextEngineTests, ...
swift run U-Editor            # launch the GUI
swift run U-Editor-CLI --help # CLI
./Scripts/build-macos-app.sh  # builds .build/App/U-Editor.app (release)
```

The code only compiles on macOS (it imports AppKit/Security/Darwin). It cannot be built on Linux. CI
(`.github/workflows/build.yml`) builds and runs the tests on a macOS runner.

## CLI usage

```bash
u-editor export notes.md --to html -o notes.html      # md/tex/html/rtf/txt conversions (no PDF)
u-editor convert report.docx report.md                 # Office, EPUB, iWork to md/txt; xlsx to csv/tsv/psv
u-editor export a.md b.md --to latex --enable-batch   # several files concurrently
u-editor format Sources/foo.json --language json -i   # -i writes back; -c exits 2 if changes are needed
u-editor parse README.md --format tree                # structure + statistics (tree|json|debug)
u-editor scaffold --type project --name Demo --language swift -d ~/Code
u-editor build ~/Code/Demo -c release --run-after-build
u-editor run script.py -- --verbose                   # language-pack run command (--build / --test: build and test)
u-editor fmt main.go --write                          # language-pack formatter (--check lists files that would change)
u-editor lint app.py                                  # language-pack linter: file:line:col: severity: message
u-editor doctor --missing                             # which language tools are installed
```

`export` is the default subcommand. Global options go *before* the subcommand and apply to all of them:
`u-editor --format json parse README.md`, `u-editor --quiet build`, `u-editor --verbose export a.md --to html`.
`--format json` switches `build` and `parse` to JSON output. Shell completions:
`u-editor --generate-completion-script zsh`.

`format` is a conservative whitespace formatter (trailing whitespace, final newline, indentation width, JSON pretty
printing), not a language-aware code formatter; see the type documentation in `FormatterService.swift`.

## Repository layout

```
Package.swift                 root manifest (two executables, two test targets)
Targets/
  U-EditorCore/Sources/       the GUI app: all real functionality
    App/        AppState + root reducer, window root view, persistence, multi-window
    AI/         providers, chat (TCA), inline completion, Keychain credentials, prompts
    Git/        process backend, models, diff + conflict parsers, GitHub/GitLab clients, TCA state, views
    LSP/        client, server manager, language registry, DAP debugger, diagnostics, navigation
    Terminal/   PTY/process management, ANSI + compiler output parsers, reducers, views
    Preview/    Markdown renderer, WebView bridge, printing    Services/  export, LaTeX compiler
    FileSystem/ bookmarks (sandbox), watcher, file ops          Project/ Tabs/ Layout/ Theming/ Views/
    Highlighting/ tree-sitter bridge, lexer, Markdown/LaTeX/HTML highlighters   Calc/ calculations
    Help/       in-app user guide and syntax guides
  MarkdownCore/               Markdown parser/renderer, exporters and importers (PDF, Word, Pages, RTF, LaTeX)
  TreeSitter/                 vendored tree-sitter runtime and 17 grammars (generated C)
  U-Editor-CLI/Sources/       ArgumentParser commands + services (Build/Format/Scaffold/Document/Batch)
  TextEngineLib/              text buffer, syntax highlighter, find/replace, .editorconfig (app and CLI)
  U-EditorApp/                the SwiftPM app executable (starts UEditorKit)
Xcode/                        project.yml (XcodeGen): app bundle with App Intents and extensions
Packages/                     unlinked placeholder packages
Tests/                        AppTests, CLIUnitTests, TextEngineTests, CLI integration tests; LegacyMockTests is not built
Scripts/                      app bundle build, git workflow helpers
docs/                         user guide, setup, supported languages, architecture + review
```

## Documentation

- [Architecture, code walkthrough and code review](docs/ARCHITECTURE.md)
- [Quick setup](docs/QuickSetup.md), [User guide](docs/UserGuide.md), [Help](docs/Help.md), [Supported languages](docs/SupportedLanguages.md)
- Historical build/debug notes (AI session logs): [docs/history/](docs/history/)

## Contributing notes

- Keep platform code behind `#if os(macOS)` / `#if os(iOS)`.
- State changes go through reducers; side effects through TCA `Effect`s.
- Run `swift build && swift test` before committing; do not commit `.build/`, `xcuserdata/` or `*.xcuserstate`.
- Document new types and non-obvious behaviour with `///` comments; the code base is documented in-line.
- Known open issues and the review of the code base are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#review).

## Status

CI (`.github/workflows/build.yml`) builds the app and runs the unit tests on a macOS runner for every push.
