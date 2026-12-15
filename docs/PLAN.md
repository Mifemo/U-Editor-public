# Ultraplan: IDE-grade languages, tools and documents for U-Editor (3 branches)

## Context
- **What exists:** U-Editor is a Swift editor. It has:
  - tree-sitter for 17 languages, a lexer for about 40, and an LSP client with 28 registry entries
  - DAP with 3 adapters, about 30 run commands (`Views/RunPlan.swift`), test discovery for 4 ecosystems and a formatter
  - a terminal, Git, AI, a Markdown/LaTeX preview, import (docx, rtf, pages, html, tex) and export (pdf, html, md, tex, rtf, docx, pages)
- **Gaps:**
  - The same per-language data is duplicated across six places: `LanguageRegistry`, `RunPlan`, the DAP table in `DAPModels`, `ExternalFormatter`, the `CodeHighlighter` lexer and `TestDiscovery`.
  - Bug: CSS is mapped to `typescript-language-server`.
  - Missing: HTML, Markdown, LaTeX, SQL and config-file LSPs; REPL, Vim, Docker, CSV and office formats.
  - There are two divergent tab bars (`Views/TabBarView.swift` and `Views/MacOSEditorChrome.swift`). Neither can drop a tab into another window or split pane, and neither has an accessible move action.
- **Goal:** get near the feature set of RStudio, IntelliJ/Eclipse, Xcode, PyCharm, WebStorm/VS Code, CLion, Visual Studio and Overleaf for about 45 languages plus config/data formats. Add Vim, Docker, the most-used IDE plugins, movable tabs, Apple HIG everywhere, and support for CSV, MS 365, iWork, LibreOffice, Google files and other common formats. Ship it on all 3 branches.
- **How:** reuse external language servers, debug adapters, formatters, linters, runners and REPLs, which supply about 80% of IDE features. Each language and format becomes **data**, so Haiku agents add it in very few tokens.
- **Not feasible:** SwiftUI previews, Interface Builder, and the WinForms/Lazarus/Qt form designers. We bridge to the native IDE instead ("Open in Xcode", xcodebuild).

## Branches
| Name | Branch | Stack | Notes |
|---|---|---|---|
| main | `main` | macOS 26, SwiftUI/AppKit, TCA 1.21, Liquid Glass | reference implementation |
| Monterey | `claude/macos-12-monterey` | macOS 12, TCA 1.9 | 52 files differ from main. UI goes through `DesignSystem/CompatibilityViews.swift` + `AdaptiveGlass.swift`. No macOS 13+ API (`Transferable`, `NavigationSplitView`, Regex literals, Charts). `MACOS12.md` says it was written without a compiler |
| Linux | `claude/kind-hamilton-qhhtfn` | GTK4 + libadwaita + GtkSourceView 5 + WebKitGTK 6 + VTE | Full rewrite: 476 files differ, no TCA, tools-version 5.9. Layout is `Targets/UEditorCore` (GUI-free), `Targets/UEditorApp`, `Targets/GtkKit`, `Targets/CGtk/shim.h`. No `Bundle.module` resources. Has `.github/workflows/linux.yml` (Swift 6.2, ubuntu-24.04) |

## Hard rules (all phases)
- **HIG:**
  - **main and Monterey:** follow Apple HIG via `.claude/skills/macos-hig` + `docs/DESIGN.md`:
    - DesignSystem types (`HIGMetrics`, `IconButton`, `Motion`, `Alerts`, `FloatingPalette`, `ConsoleLine`)
    - native structure, text styles, semantic colors, SF Symbols, Title Case menus
    - standard non-clashing shortcuts, full keyboard + VoiceOver support, Reduce Motion respected
    - Liquid Glass on main only; Monterey goes through the Compat layer
  - **Linux:** follow the GNOME HIG through native libadwaita widgets (AdwTabView, AdwPreferencesDialog, AdwAlertDialog), keeping Apple HIG principles where they don't clash. This is a default; see Decisions.
  - A phase is done only when its UI passes the checklist.
- **Tabs stay movable** on every branch, in every phase.
- **Earlier repo rules still hold:** skills, `docs/DESIGN.md`, `MACOS12*.md`, the Linux `docs/ARCHITECTURE.md`, GTK on the main thread only, `ue_as_*` casts, and past commit conventions. This plan overrides them only where they directly collide.
- **No new SPM dependency without asking.** External tools are optional: if one is missing, show an install hint, never crash.
- **Shared code** goes in Foundation-only targets (`LanguageKit`, `FormatKit`). It must compile on Swift 6 with strict concurrency (main) **and** on tools-version 5.9 (Linux): `Sendable` value types, no global mutable state, no Regex literals, no AppKit/GTK.
- **No GitHub Actions minutes:** every commit message ends with `[skip ci]`. Verification is local; see Verification.

## Shared architecture
1. **`LanguageKit`** (new target on all branches, same source):
   - `LanguagePack` model and `LanguagePackStore`: bundled packs plus user overrides in `~/Library/Application Support/U-Editor/Languages` or `~/.config/u-editor/languages`.
   - Also: `TaskVariables` (`${file} ${fileDir} ${fileBase} ${workspace} ${word} ${selection}`), `ProblemMatcher` (named-group regex), `ToolProbe` (`which` + version, cached), `VimEngine`, `KeymapPreset`.
   - **The source of truth is JSON:** `Targets/LanguageKit/Packs/<id>.json`.
   - `Scripts/gen-packs.sh` embeds the packs into `Packs.generated.swift`. This avoids `Bundle.module`, which is unreliable on the Linux install, and it is the same embed pattern the tree-sitter queries already use.
   - Agents never read generated files.
   - Pack schema (all optional except `id`, `name`, `extensions`):
     ```json
     {"id":"r","name":"R","aliases":[],"extensions":["r","R"],"filenames":[".Rprofile"],"shebangs":["Rscript"],
      "comment":{"line":"#","block":null},"brackets":[["(",")"]],"treeSitter":"r",
      "lexer":{"keywords":[],"types":[],"builtins":[],"strings":["\"","'"],"caseInsensitive":false},
      "lsp":{"cmd":"R","args":["--slave","-e","languageserver::run()"],"initOptions":{},"install":{"mac":"brew …","linux":"apt/dnf/pacman …"}},
      "dap":{"cmd":"…","args":[],"launch":{}},"format":{"cmd":"…","args":[],"inPlace":true},
      "lint":{"cmd":"…","matcher":"^(?<file>[^:]+):(?<line>\\d+):(?<col>\\d+): (?<sev>\\w+): (?<msg>.*)$"},
      "run":"Rscript ${file}","build":null,"test":"…","repl":{"cmd":"radian","fallback":"R"},
      "inspector":"r","docs":"https://…${word}","snippets":"r.json","columns":{"rulers":[],"fixedForm":false}}
     ```
2. **Migration on main:** `LanguageRegistry`, `RunPlan`, the `DAPModels` adapter table, `ExternalFormatter`, `TestDiscovery` and the `CodeHighlighter` keyword tables all read from packs. Their public APIs stay the same.
3. **`FormatKit`** (new target, Foundation-only, FoundationXML on Linux):
   - Protocol `DocumentFormat {id, extensions, utis, mime; sniff; capabilities [view, editText, richEdit, toMarkdown, fromMarkdown, export]; read; write; preview}`.
   - `FormatDocument` is one of: `.text`, `.table(TableModel)`, `.markdown`, `.tree`, `.binary`.
   - `FormatRegistry` replaces the `DocumentImporter` switch and the `ExportManager` enum; the old APIs become thin wrappers.
   - `ZipArchive` protocol: shell `unzip`/`zip` by default (the Linux branch already does this), swappable later.
   - XML is parsed with SAX `XMLParser`, so large sheets stream.
4. **Platform adapters** stay in each branch's UI layer:
   - main/Monterey: AppKit/SwiftUI, PDFKit, QuickLook, SwiftTerm.
   - Linux: GtkSourceView, VTE, WebKitGTK, GtkColumnView.
5. **Reuse** (main paths):
   - `Services/ShellEnvironment.swift`, `ExternalFormatter.swift`, `TestDiscovery.swift`, `LaTeXCompiler.swift`, `DocumentImporter`/`Exporter`, `ExportManager`
   - `Editor/ProjectTasks.swift`, `Editor/UserSnippets.swift`
   - `LSP/*`: client, `DiagnosticsManager`, `DebuggerController`, `DAPClient`
   - `Terminal/Core/ProcessRunner` and `PTYManager`, `Terminal/Parsing/CompilerErrorParser`
   - `Views/TerminalTabsView.swift`, `Views/FileIcons.swift`, `Panels/OutputState.swift`
   - `Preview/MarkdownRenderer` (Mermaid and MathJax already included), `MarkdownCore/*`

## Language and format matrix (pack data; T = tree-sitter grammar, L = lexer)
| Lang | LSP | DAP | Fmt / Lint | Run / REPL / Test | Hl |
|---|---|---|---|---|---|
| R | languageserver | vscDebugger | styler / lintr | Rscript, radian, testthat | T |
| Java | jdtls | java-debug | google-java-format | java, jshell, mvn/gradle + JUnit | T |
| Kotlin | kotlin-lsp → kotlin-language-server | kotlin-debug-adapter | ktlint | kotlinc, gradle | T |
| Swift | sourcekit-lsp | lldb-dap | swift-format | swift run/test/repl | T |
| Python | basedpyright / pyright | debugpy | ruff | python, ipython, pytest | T |
| HTML / CSS / SCSS / Less | vscode-html / css-language-server | – | prettier, stylelint | live preview | T |
| JS / TS / JSX / TSX | typescript-language-server + eslint LSP | js-debug | prettier / eslint | node, deno, bun, npm scripts, vitest/jest | T |
| C / C++ / ObjC / OpenCL | clangd (OpenCL `-x cl`) | lldb-dap / codelldb / gdb | clang-format / clang-tidy | cmake, make | T (OpenCL L) |
| C# / VB.NET | csharp-ls (Roslyn) | netcoredbg | dotnet format | dotnet run/test | T C#, L VB |
| Rust | rust-analyzer | codelldb | rustfmt / clippy | cargo | T |
| Go | gopls | dlv dap | gofmt / golangci-lint | go run/test | T |
| LaTeX / TeX / BibTeX | texlab | – | latexindent / chktex | latexmk + SyncTeX | T |
| Markdown / Rmd / Qmd | marksman | – | prettier / markdownlint | rmarkdown::render, quarto | prose (exists) |
| SQL | sqls | – | sqlfluff | sqlite3 / psql / mysql | T |
| Fortran | fortls | gdb `-i dap` | fprettify | gfortran | T |
| Pascal / Turbo / Object / Delphi | pasls | gdb | ptop | fpc `-Mtp` / `-Mobjfpc` / `-Mdelphi` | T |
| PHP | intelephense | php-debug | php-cs-fixer / phpstan | php, phpunit | T |
| Ruby | ruby-lsp | rdbg | rubocop | irb, rspec | T |
| sh/bash/zsh/ksh/fish, PowerShell, Batch | bash-language-server, PSES | bashdb | shfmt / shellcheck | interpreter | T bash, L others |
| Assembly | asm-lsp | gdb/lldb | – | nasm/as + ld | L |
| COBOL | Che4z COBOL LSP | gdb | – | cobc | L, column rulers 7/72 |
| MATLAB / Octave | matlab-language-server | – | – | matlab -batch / octave | T |
| Wolfram | LSPServer paclet | – | – | wolframscript | L |
| BASIC (FreeBASIC/QB64), VB6/VBA | – | gdb (fbc) | – | fbc, qb64 | L |
| ALGOL 60/68 | – | – | – | marst, a68g | L |
| AppleScript | – | – | – | osascript (mac) | L |
| Eiffel | – | – | – | ec | L |
| G-code | – | – | – | toolpath preview | L |
| **Config / infra** | Dockerfile (dockerfile-ls, hadolint), Compose (docker-compose-ls), YAML (yaml-ls + SchemaStore: GitHub Actions, k8s, Helm, Ansible, OpenAPI), JSON/JSONC/JSON5 (vscode-json-ls + schemas), XML (lemminx), TOML (taplo), CMake (neocmakelsp), Makefile, GraphQL, Vue (vue-ls), Svelte, Astro, Terraform/HCL (terraform-ls), Nix (nil), Protobuf (buf), INI/.env/properties, nginx/systemd conf, Jinja/Liquid/Handlebars, Prisma, Regex | | | | T where a grammar exists |
| **Extras** | Lua, Julia, Dart, Haskell, Scala, Elixir, Erlang, Zig, Perl, OCaml, F#, Clojure, Lisp/Scheme, Ada, D, Groovy, Prolog, Nim, Typst, AsciiDoc, rST, Org, Fountain | from their standard LSP | | | T where available |

## Phases (one session each; S = Sonnet, H = Haiku; commit `[skip ci]`; main first)
- **M0 – setup**
  - **P0 ✅ done (docs only):** write `CLAUDE.md` (below) and copy this plan to `docs/PLAN.md`, committed to `claude/intelligent-edison-vuvfey`. Without this the plan is lost with the container.
  - **P0a H (optional):** a cloud environment setup script that installs Swift 6.2 (plus the GTK dev packages for the Linux branch). Agents can then compile and test the Foundation-only targets and the whole Linux branch in the cloud, with no CI and no Mac.
- **M1 – foundation**
  - **P1 S – movable tabs (fix and unify):**
    - Merge `TabBarView` and `MacOSEditorChrome` into one tab bar using the `NSItemProvider` path, which also works on macOS 12.
    - Drag reorder with an insertion marker and `Motion` animation.
    - Drop into another window or split pane; drag out to a new window.
    - Window ▸ Move Tab Left/Right.
    - VoiceOver "Move Left/Right" actions.
    - Persist the order in the session.
    - Tests for the reorder logic.
  - **P2 S – LanguageKit core:** the target, generator, store, matchers and probe, plus the migration of the six tables above. Fix the CSS bug. Pack-validation tests: every pack decodes, ids and extensions are unique, every regex compiles.
  - **P3 H×3 – packs:**
    - A = programming-language rows
    - B = config/infra rows
    - C = extras + legacy
    - Method: copy the nearest sibling JSON, run `gen-packs.sh`. No Swift.
  - **P4 H – grammars:** `Scripts/vendor-grammar.sh <name> <repo> <tag>` copies `parser.c`, `scanner.c` and the queries, and regenerates the embedded queries. List: r, go, kotlin, php, ruby, sql, latex, matlab, lua, julia, dart, haskell, scala, elixir, zig, yaml, toml, dockerfile, make, cmake, hcl, graphql, vue, nix.
  - **P5 S – tooling runtime:**
    - ToolchainDoctor: Settings ▸ Languages table with a "copy install command" button.
    - Language-pack prompt when a file is opened whose tools are missing.
    - Run/Build/Test from packs (⌘R, ⌘B, ⌘U); ▶ run gutter on main functions and tests.
    - Problem matchers feed the Problems panel, with filters and severity.
    - Lint framework, format/fix-on-save, Error Lens inline diagnostics, file watchers.
    - CLI: `u-editor run|fmt|lint|doctor`.
  - **P6 S – LSP depth:**
    - semantic tokens, inlay hints, code lens
    - lightbulb quick fixes + organize imports + fix-all on save
    - peek definition/references, call/type hierarchy, workspace symbols (⌥⇧⌘O; ⌘T is the system Show Fonts shortcut)
    - bracket-pair colors, breadcrumbs
    - JetBrains-style refactors through LSP code actions
  - **P7 S – debugging:**
    - Pack DAP configs + VS Code `launch.json`.
    - Adapters: node, java, netcoredbg, gdb, codelldb, rdbg, php, R, bashdb.
    - Inline values, exception breakpoints, disassembly/register view.
- **M2 – IDE signatures**
  - **P8 S – REPL bridge:**
    - Per-language REPL tab; ⌘↩ sends the line, selection or chunk.
    - RStudio/Spyder/MATLAB-style Environment, Plots, Data viewer, Help and Packages panes, driven by helper scripts that write JSON/PNG to a temp dir.
    - Python interpreter picker (venv, conda, uv, poetry).
    - Scratch files and consoles.
  - **P9 S – notebooks:** `# %%`, Rmd and Qmd chunks with inline output, a Knit/Render button, and an `.ipynb` cell editor (run through the REPL, save valid JSON).
  - **P10 S – Overleaf/TeXstudio:**
    - latexmk on save, PDF pane, SyncTeX forward/inverse search, log → Problems
    - cite/label completion (texlab), symbol palette, magic comments, word count
    - comments/changes markup
  - **P11 S (+H tests and keymaps) – Vim:**
    - `VimEngine`: modes, operators/motions/text objects, counts, `.`, registers, marks, macros, ex commands `:w :q :s :g`, a `.vimrc` subset, surround, easymotion/flash, which-key hints. Mode shown in the status bar.
    - Keymap presets as JSON: VS Code, JetBrains, Xcode, Emacs, Sublime.
    - Non-Vim macro recording.
    - "Open in Vim/Neovim" terminal tab.
  - **P12 S – Docker:**
    - Panel: containers, images, volumes, networks and compose services through `docker … --format json`. Actions: start/stop/logs/exec in a terminal/remove, compose up/down with a service graph, build and run a Dockerfile.
    - Dev Containers: `devcontainer.json` → tasks and LSP through `docker exec`.
    - Remote SSH as a stretch goal.
  - **P13 S – data tools:**
    - SQL client: sqlite3, psql, mysql. Schema browser, query console, EXPLAIN, result grid (shared with CSV).
    - HTTP client for `.http` files with environments.
  - **P14 S – ecosystems:**
    - Maven/Gradle window; Xcode bridge (schemes, simctl, xcodebuild log parser, Open in Xcode)
    - .NET sln/csproj/NuGet; CMake presets + `compile_commands.json` + header/source switch
    - npm/pnpm/yarn scripts; live-reload browser preview + CSS color swatches
    - Cargo, go mod tidy, Composer/Bundler, Lazarus `.lpi`
    - Dependency panel with outdated packages
  - **P15 S – Git:** GitLens-style inline blame, file history, timeline (git + local history), and a 3-way merge editor. Interactive rebase as a stretch goal.
  - **P16 S – niche:**
    - G-code 2D/3D toolpath simulator
    - COBOL copybooks and column rulers; Fortran fixed-form columns
    - AppleScript dictionary browser (sdef)
    - MATLAB workspace through the REPL bridge
  - **P17 H – polish:**
    - snippets, live and postfix templates per language
    - Welcome templates, `FileIcons`, path completion, code-aware spell check
    - iCloud settings sync (Apple branches)
    - README/USAGE/`docs/SupportedLanguages.md`
- **M3 – documents (FormatKit)**
  - **F1 S – core:**
    - registry, `ZipArchive`, ExternalTool probe, importer/exporter port
    - text formats: JSON/JSONC/JSON5/NDJSON (tree view, pretty/minify, path filter), plist/XML, SRT/VTT, ICS/VCF, OPML, ipynb→md, HTML/MHTML/webarchive, BibTeX/RIS/CSL, EML/MBOX
  - **F2 S – office read:**
    - Portable SAX `DocxParser` (drops the AppKit dependency; textutil stays as a fallback). ODT/FODT.
    - XLSX/ODS → `TableModel`; PPTX/ODP outline + notes; EPUB.
    - iWork: Pages/Numbers/Keynote via the bundle's `preview.pdf` + text where possible (the current Pages.app automation stays as fallback).
    - Legacy doc/xls/ppt via textutil or `soffice --headless --convert-to`.
    - Google gdoc/gsheet/gslides pointer files → open in the browser; Takeout files are plain docx/xlsx.
    - CLI `u-editor convert`.
  - **F3 S – tables:**
    - CSV/TSV/PSV engine: streaming RFC 4180, dialect/header sniffing, column types, sort/filter by index, Excel-safe export (BOM, locale delimiter, formula-injection quoting).
    - Grid view: NSTableView or GtkColumnView, with sortable headers and Find.
    - Rainbow-columns text mode.
    - SQLite browser; Parquet/Arrow preview via duckdb; xlsx/ods cell edit.
  - **F4 S – write and long tail:**
    - docx/odt/xlsx/epub writers
    - PDF view/annotate/extract (PDFKit; poppler/pdf.js on Linux)
    - PlantUML/Graphviz/draw.io/SVG previews
    - AsciiDoc/rST/Org/Textile/DocBook/man/Typst preview via pandoc or typst
    - Fountain parser
    - `.log` viewer with level colors and tail -f
    - Google Drive export (OAuth, opt-in)
    - iWork IWA text as a stretch goal
- **Ports (S, after each milestone):**
  - **Monterey:** cherry-pick the LanguageKit/FormatKit commits unchanged. Adapt UI through the Compat layer and TCA 1.9.
  - **Linux:**
    - Copy `Targets/LanguageKit` and `Targets/FormatKit` verbatim and add them to `Package.swift` (tools 5.9, no unsafe flags).
    - Re-point `Targets/UEditorCore/LSP/Discovery/LanguageRegistry.swift`, `Services/RunPlan.swift` and the others.
    - Write the GTK UI:
      - GtkSourceView key controller for Vim
      - AdwTabView reorder/detach for tabs
      - VTE for the REPL and Docker exec
      - GtkColumnView grid
      - WebKitGTK + pdf.js for PDF/SyncTeX
      - sidebar panels for Docker/SQL
      - `adw_preferences` pages

## Execution mode (user decision 2026-10-15)
Claude orchestrates the whole plan autonomously on all branches. Every phase is implemented (strong tier), reviewed
(cheap tier, compile-style), documented (cheap tier), then committed `[skip ci]`. Order: M2 waves → M3 (FormatKit, same
branch/PR) → Monterey port (merge integration branch into claude/macos-12-monterey, adapt to macOS 12) → Linux port
(claude/kind-hamilton-qhhtfn: shared targets + GTK UI). All VERIFY tasks move to the end; the user debugs on the Mac and
Linux after Claude reports "finished". Merging PR #13 happens only after that.

## Multi-agent execution (Claude Code, Antigravity, Copilot)
- Rules for every tool: `AGENTS.md` (CLAUDE.md, GEMINI.md, .agent/rules/u-editor.md, .github/copilot-instructions.md point there).
- Task board: `docs/STATUS.md` (claim → done → verified). Task cards: `docs/tasks/<ID>.md` (template `_TEMPLATE.md`).
- Start prompt for any tool: `docs/AGENT-PROMPT.md`.
- No tool is preferred. Tasks carry tags: `needs-mac` (compile with Xcode → local agent on the Mac), `needs-linux`,
  `any-env` (no compiler needed, cloud ok), `tier:cheap` / `tier:strong` (model level). "S"/"H" in the phases below
  mean tier:strong / tier:cheap.
- Copilot coding agent (issue → PR) is not used while GitHub Actions minutes are exhausted.

## Run order (sessions)
| Step | Session / branch | Prompt | Then |
|---|---|---|---|
| 1 | A: `claude/intelligent-edison-vuvfey` | "Do P1…P7" | test on the Mac → "merge into main [skip ci]" |
| 2a | A (reused) | "Continue M2: P8…P17 from new main" | test → merge |
| 2b | B: `claude/macos-12-monterey` (new, parallel to 2a) | "Port M1" | test on macOS 12 |
| 2c | C: `claude/kind-hamilton-qhhtfn` (new, parallel to 2a) | "Port M1" | test on Linux |
| 3a | A | "Continue M3: F1…F4" | test → merge |
| 3b/3c | B, C (reused) | "Port M2" | test |
| 4 | B, C | "Port M3" | test → done |

Rule: ports always trail main by one milestone. Never port unmerged work.


## Token economy for execution (also in CLAUDE.md)
- **Orchestration:** a Sonnet orchestrator per session spawns Haiku for data work (JSON, keywords, tests, docs, keymaps) and Sonnet for Swift logic/UI. Never Opus. No Explore agents.
- **Subagent prompt template:** `Phase <id> from docs/PLAN.md. Files: <list>. Do: <bullets>. Done when: <tests>. Commit "[skip ci]". Reply ≤5 lines.`
- **Reading:** grep -n, then Read with offset/limit. Never read in full: `TreeSitterQueries.swift`, `*.generated.swift`, `parser.c`, `scanner.c`, `Package.resolved`.
- **Commits:** one phase = one commit batch = one push. Push only at the end of a phase.

## CLAUDE.md draft (P0, caveman)
```
# U-Editor
## Talk
Caveman mode. Few word. No filler/article/recap. Reply ≤5 line. Code, commit, docs = normal English.
## Map
Plan = docs/PLAN.md. Do only phase asked. Stop when done.
main: app Targets/U-EditorCore/Sources (UEditorKit), CLI Targets/U-Editor-CLI.
Shared Foundation-only: Targets/LanguageKit (packs Targets/LanguageKit/Packs/*.json), Targets/FormatKit.
New language = new JSON (copy sibling) + Scripts/gen-packs.sh. No Swift.
Grammars = Targets/TreeSitter/CTreeSitter<X>/ via Scripts/vendor-grammar.sh. Packages/* dead, no touch.
Branch: main=macOS26 TCA1.21. claude/macos-12-monterey=macOS12 TCA1.9, Compat layer, no macOS13+ API.
claude/kind-hamilton-qhhtfn=Linux GTK4/libadwaita, tools 5.9, no TCA, GTK main thread, ue_as_* casts.
## Token
No Explore agent. grep -n, Read offset/limit. Never Read whole: TreeSitterQueries.swift, *.generated.swift, parser.c, scanner.c, Package.resolved.
Haiku: JSON, keyword, test, doc, keymap. Sonnet: Swift logic/UI. Never Opus.
## Build
No CI minutes: commit msg end `[skip ci]`. Mac: swift build && swift test. Cloud: swift test --filter LanguageKitTests|FormatKitTests if toolchain.
Shared code: Swift 5.9 + Swift 6 strict concurrency safe. Sendable. No Regex literal. No AppKit/GTK.
XCTest per new type. Missing tool → hint, never crash. No new dependency w/o ask.
## UI
Apple: .claude/skills/macos-hig + docs/DESIGN.md, DesignSystem/. Native > custom. Keyboard, VoiceOver, Reduce Motion. Glass main only; Monterey via CompatibilityViews.
Linux: GNOME HIG, libadwaita widgets.
Tabs always movable (drag, other window/split, menu Move Tab Left/Right, VoiceOver). Never break.
Old rules (skills, DESIGN.md, MACOS12*.md, past commits) hold unless clash with plan.
```

## Decisions (defaults chosen; override when you review)
1. Linux follows the GNOME HIG (libadwaita). Apple HIG isn't native on GTK.
2. ZIP uses the shell `unzip`/`zip` behind a protocol, so no new dependency. ZIPFoundation is better quality but needs your OK.
3. Distribution is Developer ID, not the Mac App Store, because the sandbox would block spawning LSPs and tools.
4. Packs are embedded through a generator rather than SPM resources, so one approach works on all 3 branches.
5. Google files: open pointer files in the browser now; Drive API export (OAuth) comes last and is opt-in.

## Verification
- **Per phase on main:** `swift build && swift test`. Must include `LanguageKitTests`/`FormatKitTests` (pack/format validation, matchers, `VimEngine` key→buffer tables, CSV dialect cases) and `AppTests` for UI logic (tab reorder).
- **Manual on the Mac, for the matching phases:**
  - open `.py`, `.R`, `.rs`, `.tex` and `.csv` files
  - ⌘R / ⌘U, a breakpoint, ⌘↩ to the REPL
  - SyncTeX click, Vim `ciw` / `.` / `q`, the Docker panel
  - drag a tab into another window
  - VoiceOver on new panes
- **Monterey:** build on a macOS 12 target.
- **Linux:** `swift build && swift test` (cloud container if P0a works) plus an Xvfb smoke run with `UEDITOR_RUN`/`UEDITOR_EXPORT`.

## M4 — Linux GTK front ends (branch claude/kind-hamilton-qhhtfn, user decision 2026-10-16)
Services from M1–M3 are ported; GTK views are missing (see docs/PORT-STATUS.md on the Linux branch). M4 adds them.
All tasks: needs-linux (Docker on the Mac ok), GNOME HIG + libadwaita widgets, GTK main thread, `ue_as_*` casts,
shared targets stay Foundation-only. Order: L0 first (build must be green), then L1–L7 in any order, L8 last.

| ID | Scope |
|---|---|
| L0 | VERIFY-LINUX: build + test green (prerequisite) |
| L1 | LSP depth UI: code-action popover, peek (AdwDialog with GtkSourceView), call/type hierarchy sidebar, semantic tokens as GtkTextTags, code lens rows |
| L2 | Diagnostics UI: Error Lens inline tags, pack lint gutter markers (GtkSourceGutterRenderer) |
| L3 | Debug UI: launch.json editor (AdwPreferencesDialog form + raw toggle) |
| L4 | Missing-tools prompt: AdwAlertDialog with install command + copy button |
| L5 | SQL + HTTP clients: panels with GtkColumnView results / response view |
| L6 | Notebook panel + F2–F4 previews (G-code, others) via FormatKit models, GtkDrawingArea/WebKitWebView |
| L7 | Vim gaps: which-key popover, block-selection drawing, async `"+p` clipboard read |
| L8 | Docker: tasks + terminals inside dev container (VTE spawn via `docker exec`) |
| L9 | Linux-runnable replacements for AppKit-only tests; update PORT-STATUS.md |
