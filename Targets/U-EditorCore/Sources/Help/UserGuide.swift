extension HelpGuides {
    /// Help ▸ U-Editor Guide: what the app does and how to use it.
    static let userGuide = Guide(id: "UEditorGuide", title: "U-Editor Guide", markdown: ##"""
# U-Editor Guide

U-Editor is a Markdown, LaTeX and code editor with a live preview, calculations, and a full IDE for project folders.

## Welcome window and modes

The **Welcome window** (Window ▸ Welcome to U-Editor, ⇧⌘1) opens files, folders, templates and recent items; double-click a recent item or press Return to open it. Drop files or folders onto it. Its checkbox decides whether it appears when U-Editor launches.

| Mode | For | Shows |
|------|-----|-------|
| **Document** | writing a single file | outline, editor and preview side by side |
| **Project** | a folder | sidebar (files, search, outline, issues, TODOs), console, terminal, Git, build & run |

Switch with the Document/Project control in the toolbar or ⌃⌥⌘1 / ⌃⌥⌘2. Show or hide the sidebar with ⌃⌘S and the inspector (Preview and AI Chat) with ⌃⌘I. Choose the toolbar buttons with View ▸ Customize Toolbar…. Opening a folder starts Project mode; opening a file on its own starts Document mode.

**Layouts** (per tab): Source ⌃⌘1, Source and Preview ⌃⌘2, Preview ⌃⌘3, and for Markdown the **Visual** editor ⌃⌘4. **Focus mode** (⌥⌘↩) hides everything but the text. **Preview in a separate window**: ⌥⇧⌘P. **Split editor**: ⌃⌘\ (side by side) or ⌃⇧⌘\ (stacked).

## Writing Markdown, LaTeX and HTML

- **Formatting:** ⌘B bold, ⌘I italic, ⌘U underline, ⌘K link, ⇧⌘X strikethrough (Format menu). The Format menu and the context menu have headings, lists, task lists, quotes, code blocks, math and highlight. The same commands work in LaTeX (`\textbf{}`, `itemize`, …) and HTML (`<strong>`, `<ul>`, …).
- **Lists:** Return continues bulleted, numbered and task lists and quotes. Return on an empty item ends the list; numbered lists are renumbered.
- **Snippets:** type a trigger such as `table`, `code`, `fig`, `\frac`, `itemize` or `\usepackage{ams` and press Tab (or Return in code) to insert it. Tab moves to the next field.
- **Smart typography** (Settings ▸ Editor): curly quotes, en/em dashes and ellipses in prose.
- **Images:** paste an image to save it in `assets/` next to the document and insert a link.
- **Embeds:** `![[other.md]]` shows another file inside the preview. Use Copy Reference in the file tree.
- **Find:** ⌘F find bar, ⌘G / ⇧⌘G next and previous match, ⌘E searches for the selection.
- **Outline:** ⌃⌘O. Fold a section with ⌥⌘←, fold all sections with ⌥⇧⌘←, unfold all with ⌥⇧⌘→.
- **Insert Table of Contents**, **Tidy Markdown** and **Show Text Statistics** (⌥⌘I) are in the Editor menu.
- **Spelling:** Edit ▸ Spelling and Grammar (⌘: and ⌘;) and Check Spelling While Typing.
- **LaTeX tools:** `% !TEX root = ../main.tex` and `% !TEX program = …` magic comments set the root file and engine; a child file compiles through its root. TeX log errors and warnings are listed under Issues. ⌘-click in the PDF opens the source line (Format ▸ LaTeX ▸ Show Caret in PDF goes the other way). Insert Symbol, Mark Up Selection and Word Count… are in Format ▸ LaTeX. Compiling needs MacTeX or TeX Live; `texcount` is optional.

## Visual editor

For Markdown, the Visual layout (⌃⌘4) edits the document as formatted text: a toolbar for paragraph styles, bold, italic, underline, strikethrough, code, links and lists; ⌘B, ⌘I, ⌘U and ⌘K work too. Click a task box to check it. Your Markdown is kept: only the paragraphs you change are rewritten, and copy and paste use Markdown. Tables, HTML and math are shown as source.

## Preview

The preview supports GitHub-flavored Markdown (tables, task lists, footnotes), admonitions, front matter, `==mark==`, `~sub~`, `^sup^`, emoji and math via MathJax, and it highlights code. It follows the editor's scrolling and keeps its position while you type.

- **Find in Preview:** use the search field in the preview bar (⇧Return searches backwards).
- **Pages view:** the page button shows the document as A4, A5, US Letter or US Legal pages. Set the margins, header, footer and page numbers in Settings ▸ Preview.
- **LaTeX:** compiled to PDF when a TeX distribution is installed. Without one you get an approximate HTML preview, and the compiler log is one click away.

## Exports and imports

File ▸ Export As writes PDF (the printed preview, or the compiled PDF for LaTeX), HTML, Markdown, LaTeX, RTF, plain text, Word and Pages. Calculation results and embeds are included. **File ▸ Import as Markdown** converts Word, OpenDocument, Excel and PowerPoint files (spreadsheets become tables, slides become sections), EPUB, Pages, Keynote and Numbers previews, Google Docs links, RTF, HTML, LaTeX, OPML outlines, Jupyter notebooks, SRT/VTT subtitles, iCalendar and vCard files, BibTeX and RIS bibliographies, email (EML, MBOX), Fountain screenplays (.fountain), MHTML and Safari web archives. Legacy .xls and .ppt files need LibreOffice. Image, PDF and Office files open in a viewer tab with **Edit as Markdown**. CSV, TSV and PSV files open as a table with **Editor ▸ Show as Table**.

## Calculations

Turn calculations on or off with the **ƒ** toolbar button or ⌥⌘=.

- **Inline:** end a line with `=` to see the result, e.g. `(12 + 8) * 1.19 =`. In code files this works inside comments. Click the result or press Tab to insert it.
- **Variables** (Markdown and text): `price = 120` on its own line; later lines can use `price`.
- **Calc blocks:** a ```` ```calc ```` block (or a whole `.calc` file) evaluates every line. `total` adds the results above it; `ans` is the previous result.
- **Table formulas** in Markdown tables: `=SUM(above)`, `=AVG(B)`, `=SUM(B1:B4)`, `=B2*C2`. Columns are A, B, C…; rows count from the first row below the header.
- **Functions:** sqrt, cbrt, abs, round(x, n), floor, ceil, sin, cos, tan, asin, acos, atan, log, ln, exp, pow, min, max, sum, avg, median, count, hypot, fact, deg, rad. Constants: pi, e, tau. `200 + 10%` is 220; `5!` is 120.

## Projects

- **Sidebar:** Files, Search (⇧⌘F, with replace, regular expressions, whole word and file filters), Outline, Issues and TODOs. The file tree works with the keyboard (arrow keys, type-select, Return).
- **Navigate:** Open Quickly (⇧⌘O), Search Symbols (⌥⇧⌘O), Go to Line (⌘L) and Show Code Actions (⇧⌘A) open as floating panels; Escape closes them.
- **Command palette:** ⌥⇧⌘A runs any command by name.
- **Tabs:** ⌘1…⌘8, ⌘9 for the last tab, ⌃Tab / ⌃⇧Tab, ⇧⌘T reopens a closed tab, drag tabs to reorder them.
- **Build, Run & Test** (⇧⌘B / ⌘R / ⇧⌘U, Stop ⌘.) detect Swift packages, Cargo, Go, npm/yarn/pnpm scripts, CMake, Make, Maven, Gradle, .NET, Xcode and latexmk. Run also handles single files in about 30 languages. Set your own commands in Product ▸ Run Configuration….
- **Git panel:** stage, commit, diff, fetch, pull, push, stash, discard, and switch or create branches. The status bar shows who last changed the current line.
- **Pull requests:** the Git panel's Pull Requests tab lists the open pull requests (GitHub) or merge requests (GitLab, also self-hosted) of the `origin` remote and checks one out as a local branch. Add a token in Settings ▸ Accounts for private repositories.
- **Debugging:** Start Debugging (⌥⇧⌘D) runs the open file under lldb-dap (Swift, C, C++, Objective-C, Rust), debugpy (Python) or Delve (Go). Click line numbers for breakpoints; the Debug panel has Continue (⌃⌘Y), Pause, Step Over / Into / Out (F6 / F7 / F8), the call stack and variables.
- **Windows:** File ▸ New Window (⌥⇧⌘N) opens another window; right-click a tab ▸ Move to New Window. ⌘W closes the tab (or the window when no tab is open), ⇧⌘W the window. Closing a window or quitting asks about unsaved documents.
- **Several cursors:** ⌘D (next occurrence), ⌃⌘G (all occurrences), ⌃⇧↑ / ⌃⇧↓ (cursor above/below), ⌥-drag (column). Typing, Delete, Return, Tab and Paste act on every cursor; Esc returns to one.
- **Lines and case:** Editor ▸ Lines (sort, reverse, remove duplicates, shuffle, trim), Edit ▸ Transformations (Title Case, camelCase, snake_case, kebab-case), Expand/Shrink Selection (⌃⇧⌘→ / ⌃⇧⌘←).
- **Refactoring:** Jump to Definition (⌃⌘J), Find References (⌃⇧⌘F), Rename Symbol… (⌃⌘E) with a language server, which also shows signature help after `(` and inlay hints (inferred types, parameter names) after each line. Peek Definition (⌃⌘P) and Peek References (⌃⇧⌘P) open a panel with the code; Show Call Hierarchy (⌃⌘H) and Show Type Hierarchy (⌃⇧⌘H) show a tree; a light bulb in the gutter marks quick fixes (⇧⌘A), Organize Imports is ⌃⇧⌘O. The jump bar above the editor shows the symbol path; bookmarks: ⌃⌘B, ⌃⌥⌘↓ / ⌃⌥⌘↑.
- **Files:** the status bar's encoding and line-ending menus; File ▸ Local History… (a version per save); File ▸ File History… (Git commits and saved versions in one list, with diff and Restore); File ▸ Compare; a bar resolves Git merge conflicts, and File ▸ Resolve Merge Conflicts… opens a 3-way sheet.
- **Snippets and Emmet:** Editor ▸ Edit User Snippets… (VS Code format). In HTML, Tab expands Emmet abbreviations such as `ul>li*3`.
- **Tasks and tests:** Product ▸ Run Task… (⌃⌥⌘R); the Tests sidebar tab runs Swift, pytest, Cargo and Go tests. Product ▸ Test (⇧⌘U) runs the project's tests, or the language's test command.
- **Languages and tools:** Settings ▸ Languages lists the language servers, formatters, linters and debuggers each language uses, and copies the install command for missing ones; a bar above the editor offers the same when you open a file whose tools are missing. The language's linter and the output of Build, Run and Test feed the Issues sidebar tab (filter by severity or text); Editor ▸ Inline Problems shows each problem at the end of its line.
- **REPL and Environment:** ⌘↩ sends the line or selection to a Python or R REPL, ⇧⌘↩ sends the chunk (a `# %%` cell, fenced block or paragraph), and Editor ▸ Send File sends the file. The bottom panel's Environment tab shows variables, plots and data frames. Its menu picks the Python interpreter (.venv, venv, env, uv, Poetry, conda or system) for Run and the REPL. Needs `python3` or `R`; IPython and radian are optional. File ▸ New Scratch File creates scratch files.
- **Notebook:** Editor ▸ Show Notebook runs `# %%` cells, `.Rmd` / `.qmd` chunks and `.ipynb` cells for Python, R and Julia, with text and image output under each cell. Each run is a one-shot interpreter run, so variables do not carry over (use the REPL for that). Editor ▸ Knit or Render Document needs `Rscript` (rmarkdown) or `quarto`.
- **Docker:** the Docker sidebar tab lists containers, images, volumes, networks and Compose projects (needs the docker command line: Docker Desktop, OrbStack or Colima). Start, stop, restart and remove from the row or its context menu; logs, a shell in a container, builds and Compose Up open a terminal tab. Product ▸ Docker builds the open Dockerfile and starts or stops its compose file. With a `.devcontainer/devcontainer.json`, Reopen in Container starts it and runs Run Task and new terminals inside it; Reopen Locally goes back.
- **Debugging:** Debug ▸ Edit Breakpoint… (condition, hit count, log message); watch expressions and Evaluate in the Debug panel.
- **Format Document** (⌥⇧⌘F) uses the installed formatter (prettier, swift-format, black/ruff, gofmt, rustfmt, clang-format, …). Optionally it runs when you save with ⌘S.
- **Checks:** language servers report errors where installed. Markdown, LaTeX, HTML, JSON, XML and YAML get built-in structure checks.

## Data: SQL and HTTP

Navigator ▸ Data connects to SQLite, PostgreSQL and MySQL. It needs the `sqlite3`, `psql` or `mysql` command line tool (`brew install sqlite`, `brew install libpq` or `brew install mysql-client`). Passwords are kept in the Keychain. SQLite and Parquet files open read-only as tables; Parquet needs `duckdb` (`brew install duckdb`).

- **Run SQL:** in a `.sql` file, ⌘↩ runs the statement at the caret or the selection and shows the rows in the Results tab. Without an active connection, ⌘↩ sends the line to the REPL.
- **HTTP requests:** in a `.http` or `.rest` file, ⌘↩ sends the request under the caret. Separate requests with `###`. Use `{{variable}}` and built-ins such as `{{$uuid}}`; environments come from `http-client.env.json` next to the file. The Results tab shows status, headers and pretty-printed JSON.
- **Product ▸ Data** has Show Data, Show Results, Run SQL Statement, Explain SQL Statement and Send HTTP Request.

## Build ecosystems

Maven, Gradle, Swift Package, Xcode, .NET, CMake, npm, Cargo, Go, Composer, Bundler and Lazarus projects add build and run tasks to Product ▸ Run Task…. Navigate ▸ Switch Between Header and Source (⌃⌘↑) opens the matching header or source file.

## Specialty tools

Product ▸ Specialty Tools (also in the command palette) has three commands; none needs an extra install.

- **Preview G-code Toolpath…** opens a top view of a `.gcode`, `.nc` or `.ngc` file: rapid and feed moves, G2/G3 arcs, a layer slider by Z height, a toggle for rapid moves, and the bounds, cutting length and warnings.
- **Browse AppleScript Dictionary…** reads an open `.sdef` file, or runs the system `sdef` tool on an app you choose, and lists its suites, commands, classes and enumerations.
- **Open COBOL Copybook** opens the copybook named on the `COPY` line under the caret. It looks next to the file, in `copy/` and `copybooks/` folders, and in the project root.

COBOL files show rulers at columns 7 and 72, with columns 1–6 and the area past the code shaded. Fortran files get a ruler at column 132.

## Vim mode and keymaps

**Editor ▸ Vim Mode** (⌃⌥⌘V, or Settings ▸ Editor) edits with Vim keys. The mode (NORMAL, INSERT, VISUAL, V-LINE, V-BLOCK, REPLACE), pending keys such as `2d`, macro recording and command-line text show at the left of the status bar; normal mode has a block caret.

- **Motions and operators:** `h j k l`, `w b e W B E ge`, `0 ^ $ _ |`, `gg G`, `f t F T ; ,`, `%`, `{ }`, `H M L`, marks (`m a`, `'a`, `` `a ``), `/ ? n N * #`; operators `d c y > < = g~ gu gU` with counts, motions and text objects (`iw aw i( a( i{ a{ i" a" it at ip ap`).
- **More:** `.` repeats the last change, `u` and `⌃R` undo and redo, registers (`"a`, `"+` is the clipboard, `"0`–`"9`), macros (`qa` … `q`, `@a`, `@@`), visual modes (`v V ⌃V`, block `I` and `A`), `J`, `~`, `⌃A` and `⌃X` on numbers.
- **Ex commands:** `:w :q :wq :x`, `:s/old/new/g` with ranges (`%`, `1,5`, `'<,'>`), `:g/pattern/command`, `:d :y :m :t :j :> :<`, `:normal`, `:sort`, `:set` (ignorecase, smartcase, tabstop, shiftwidth, expandtab, number, wrap, …), `:map` and `:noremap` families, `:noh`.
- **Surround:** `ys{motion}{char}`, `yss{char}`, `cs{old}{new}`, `ds{char}` and `S{char}` in visual mode. **Jump labels:** `gs` then `w b e j k` or `f{char}`, then the letter shown.
- **Hints:** pausing after an unfinished command (`d`, `g`, `"`, …) shows the keys that can follow.
- **.vimrc:** paste or load one in Settings ▸ Editor; `set`, `let mapleader` and the mapping commands are applied, other lines are ignored.
- **Open in Vim / Neovim:** Editor ▸ Open in Vim opens the file in a terminal tab.

**Keymap presets:** Settings ▸ Editor ▸ Keymap changes menu shortcuts to those of VS Code, JetBrains, Xcode (the default), Emacs or Sublime Text where the editors differ. Help ▸ Keyboard Shortcuts shows the keys in use.

## Highlighting

Syntax highlighting combines **tree-sitter** (exact parsing for Swift, C, C++, Objective-C, C#, Java, JavaScript, TypeScript, TSX, Python, Rust, Bash, CSS, JSON, Fortran and Pascal) with a fast **lexer** for about 40 more languages (Go, Ruby, PHP, Kotlin, SQL, YAML, TOML, Lua, Haskell, Elixir, …). Markdown, LaTeX and HTML get rich prose highlighting: heading sizes, bold and italic, links, math, environments. Code blocks in Markdown and `<script>`/`<style>` in HTML are highlighted in their own language, and TODO, FIXME and HACK stand out in comments. Choose the engine in Settings ▸ Editor.

**Minimap:** Settings ▸ Editor ▸ Show minimap (or the command palette) replaces the scroll bar with a miniature of the document; click or drag it to scroll.

## AI chat

⇧⌘I opens the chat in the inspector (Apple Intelligence on device, Claude, OpenAI, Gemini, Ollama). Code blocks in answers have Copy and Insert buttons. Manage API keys and download Ollama models in Settings ▸ AI.

**AI actions** (Editor ▸ AI and the command palette): **Edit Selection with AI…** (⌥⇧⌘E) shows the proposed change side by side before **Replace Selection** applies it. **Explain Selection**, **Fix Problem at Caret**, **Add Documentation** and **Summarize Document** answer in the chat. In the Git panel, **Generate Message** writes the commit message for the staged changes.

**Inline suggestions** (Settings ▸ AI ▸ Inline suggestions, off by default): after a short pause the chosen provider proposes how the line or statement continues, shown as gray text at the caret. Tab inserts it, Esc or typing on dismisses it.

## Writing Tools, translation and dictation

- **Writing Tools** (Apple Intelligence) work inline in Markdown, text and LaTeX documents and in the visual editor; front matter, code and math stay untouched. They are off in source code.
- **Edit ▸ Translate Selection…** shows the system translation and can replace the selection.
- **Edit ▸ Transcribe Audio File…** inserts the text of a recording at the caret, transcribed on device.

## Notes and writing

- **Wiki-links:** `[[Note]]`, `[[Note#Heading]]`, `[[Note|text]]`. Typing `[[` suggests notes; ⌘-click opens (or creates) the note; links work in the preview too.
- **Sidebar ▸ Notes:** backlinks, outgoing links and unlinked mentions of the open note, and all tags with their notes.
- **Daily notes:** File ▸ Open Today's Note (⌃⌘T); folder and template in Settings ▸ Editor ▸ Writing.
- **Templates:** files in the project's `.templates` folder or in Application Support ▸ U-Editor ▸ Templates appear in New From Template.
- **Tables and footnotes:** Format ▸ Table (Tab and ⇧Tab move between cells), Format ▸ Insert Footnote.
- **Goal, style and focus:** `goal: 1000` in the front matter; Editor ▸ Style Check; View ▸ Focus On and Typewriter Scrolling.
- **Paste as Markdown** converts rich text; ```` ```mermaid ```` blocks become diagrams in the preview.

## macOS integration

- **Spotlight** finds recent documents and projects (Settings ▸ General). **Handoff** offers the open document to your other Macs.
- **Services:** Open in U-Editor, New U-Editor Document with Selection. **File ▸ Share…** shares the document.
- **Shortcuts and Siri:** Open Document, Open File, Open Project, New Document and Append to Document. Add the **New U-Editor Document** control to Control Center or the menu bar. Press Space on a Markdown or LaTeX file in Finder for a rendered Quick Look preview.
"""##)
}
