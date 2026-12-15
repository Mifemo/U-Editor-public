# U-Editor – Usage Guide

## Welcome window and modes

The **Welcome window** (Window ▸ Welcome to U-Editor, ⇧⌘1) opens files, folders, templates and recent items
(double-click or Return opens the selected one); drop files on it. Its checkbox (also Settings › General) decides
whether it appears at launch. It closes as soon as something opens in an editor window.

- **Document mode** (⌃⌥⌘1): a lean writing view with the outline, the editor and the preview.
- **Project mode** (⌃⌥⌘2): the IDE with navigator, console, terminal, Git, build and run.

Layouts per tab: **Source** ⌃⌘1, **Source and Preview** ⌃⌘2, **Preview** ⌃⌘3 and, for Markdown, **Visual** ⌃⌘4
(edit formatted text; Markdown is written back). Focus mode ⌥⌘↩, preview window ⌥⇧⌘P, split editor ⌃⌘\.

## Window layout

| Area | What it is |
|---|---|
| Toolbar (title bar) | Sidebar button, Run / Stop (Build is optional), Document/Project switch, layout switch, calculations, find, console, Preview and AI Chat. Customize it with View ▸ Customize Toolbar… (New, Open, Save, Focus and Welcome can be added); hide it with View ▸ Hide Toolbar (⌥⌘T) |
| Sidebar (left) | Files, Search (find and replace in the project), Outline, Issues, TODOs, Tests — show or hide it with ⌃⌘S |
| Editor (center) | Tabs, jump bar (folders › file › symbols), find bar, merge-conflict bar, the editor (optional minimap) |
| Inspector (right) | Preview and AI Chat — show or hide it with ⌃⌘I |
| Bottom area | Console, Terminal (tabs, a full terminal emulator), Git (Changes and Pull Requests), Debug |
| Status bar (bottom) | `Ln, Col`, selection, counts, blame for the current line, problems, LSP status, indentation, encoding and line endings (menus), language |

Drag the sidebar, inspector and bottom-area dividers to resize them; the sizes are remembered. The window title
shows the document (with its proxy icon), the subtitle the project. Open Quickly, Search Symbols, Command Palette
and Go to Line appear as floating panels at the top of the window; Escape closes them.

## Calculations

Turn them on or off with the **ƒ** toolbar button or ⌥⌘= (Settings › Editor › Calculations has per-feature
switches).

- End a line with `=`: `(12 + 8) * 1.19 =` shows `23.8`; in code files this works inside comments. Click the result
  or press Tab to insert it.
- `price = 120` defines a variable for later lines (Markdown and text).
- ```` ```calc ```` blocks and `.calc` files evaluate every line; `total` sums the results above, `ans` is the last one.
- Markdown table cells: `=SUM(above)`, `=AVG(B)`, `=SUM(B1:B4)`, `=B2*C2`.

## Projects and files

- **Open Folder…** (⌥⌘O) shows the folder in the sidebar. `.git`, `node_modules`, `.build`, … are not scanned
  (Settings › General › *Hide these folders and files*); hidden files can be shown there too.
- **New File** / **New Folder** (the + menu in the sidebar's project header) create the item in the selected folder (or the folder of the
  selected file, or the project root) and ask for a name. Without an open folder, New File opens an untitled document.
- Right-click a file or folder for **New File/Folder here, Rename, Duplicate, Copy Path, Copy Relative Path,
  Show in Finder, Open in Terminal** and **Move to Trash**. Renaming an open file keeps its tab and unsaved edits.
- The sidebar's filter field narrows the tree to matching file names. The tree works with the keyboard: arrow keys,
  type-select, Return opens.
- Images, PDFs, Word, Pages and Office files open in a viewer tab (with **Edit as Markdown** for documents); CSV, TSV and
  PSV files open as a table, and SQLite and Parquet files as read-only tables (see Tables below). Archives and
  other binaries open in their default app.

## Tabs and documents

- Every open file and untitled document has a tab. Unsaved text survives tab switches (a dot marks it, and the
  status bar says "Edited"). Hover a tab to show its close button.
- Right-click a tab for **Close Tab, Close Other Tabs, Close Tabs to the Right, Close All Tabs, Copy Path, Show in
  Finder** and **Move to New Window**. Drag tabs to reorder them.
- File ▸ New Window (⌥⇧⌘N) opens another window. ⌘W closes the tab (or the window when no tab is open), ⇧⌘W closes
  the window; closing a window or quitting asks about unsaved documents (Save, Don’t Save, Cancel).
- Saving an untitled document asks for a location; the tab then belongs to the new file.
- Settings › General: auto-save (with delay), restore the last project and tabs on launch.

## Editing

- Auto-indent, auto-closing brackets/quotes (type over the closer, Backspace removes an empty pair), Tab/⇧Tab to
  indent or outdent the selected lines, spaces or tabs per setting.
- ⌘/ toggles comments (`//`, `#`, `--`, `%`, `<!-- -->` by language), ⇧⌘D duplicates the line, ⌥⌘↑/↓ moves lines.
- Click a line number to toggle a breakpoint. Start Debugging (⌥⇧⌘D) uses lldb-dap (Swift, C, C++, Objective-C, Rust),
  debugpy (Python) or Delve (Go); the Debug panel has Continue, Pause, Step Over/Into/Out, call stack and variables.
- ⌘F find bar: Match Case / Whole Words / Regular Expression, ⏎ = next match (⇧⏎ previous), match counter,
  Replace / Replace All, Done or Esc closes.
  ⌘G / ⇧⌘G jump to the next / previous match, ⌘E searches for the selection.
- ⌘L go to line (also by clicking `Ln …` in the status bar), ⇧⌘O Open Quickly, ⌥⇧⌘O workspace symbols,
  ⌘-click go to definition, hover for documentation, ⇧⌘A code actions (with a language server installed).
- Edit ▸ Spelling and Grammar, Substitutions, Transformations and Speech work as in other Mac apps.
- On save (Settings › Editor): trim trailing whitespace, ensure a final newline.

### Several cursors

- ⌘D adds the next occurrence of the selection, ⌃⌘G selects all occurrences, ⌃⇧↑ / ⌃⇧↓ add a cursor above or
  below, ⌥-drag makes a column selection.
- Typing, Delete, Return (with each line's indentation), Tab and Paste apply to every cursor as one undo step; when
  the clipboard has as many lines as there are cursors, each cursor gets one line. The arrow keys move all cursors;
  Esc or a click goes back to one.

### Lines, case and selection

- Editor ▸ Lines: Sort, Sort Descending, Reverse, Remove Duplicate Lines, Shuffle, Trim Trailing Whitespace (the
  selected lines, or all lines without a selection).
- Edit ▸ Transformations: Title Case, camelCase, snake_case, kebab-case (the selection or the word at the caret).
- Editor ▸ Expand Selection (⌃⇧⌘→) grows the selection: word, string, brackets, line, paragraph, everything;
  Shrink Selection (⌃⇧⌘←) steps back.

### Code navigation and refactoring (with a language server)

- Navigate ▸ Jump to Definition (⌃⌘J, or ⌘-click), Find References (⌃⇧⌘F) lists every use grouped by file, Editor ▸
  Rename Symbol… (⌃⌘E) renames across the project (open tabs are changed in memory, other files on disk).
- **Peek:** Navigate ▸ Peek Definition (⌃⌘P) and Peek References (⌃⇧⌘P) show the code around the place in a panel;
  Return opens it, Escape closes the panel.
- **Call and type hierarchy:** Navigate ▸ Show Call Hierarchy (⌃⌘H) lists the callers or callees of the function at
  the caret, Show Type Hierarchy (⌃⇧⌘H) the supertypes or subtypes of a type; open a branch to load the next level.
- **Code actions:** a light bulb in the gutter marks a line with quick fixes (click it, or press ⇧⌘A). Editor ▸ Organize
  Imports (⌃⇧⌘O) and Fix All Problems run the language server's source actions; Settings › Editor › When Saving can
  run them on ⌘S.
- The **jump bar** above the editor shows the folders, the file and the symbols around the caret; each symbol is a
  menu of its neighbours. Markdown, LaTeX and HTML show their headings. Settings › Editor turns it off.
- **Bookmarks:** ⌃⌘B toggles one on the caret line (a purple ribbon in the gutter), ⌃⌥⌘↓ / ⌃⌥⌘↑ jump to the next
  or previous one, Navigate ▸ Show Bookmarks… lists all of them.

### Display

- COBOL (`.cbl`, `.cob`, `.cpy`) files get fixed-form rulers at columns 7 and 72, with columns 1–6 and the area past the end of the code shaded. Fortran (`.f`, `.f77`, `.f90`) files get a ruler at column 132.
- Settings › Editor › Display: indentation guides, column rulers (e.g. `80, 120`), shaded trailing spaces, Git blame
  after the current line, the jump bar, sticky scroll (the enclosing type and function headers, or headings, stay at
  the top; click one to jump there).
- Typing `(` or `,` in code shows the signature of the call with the current parameter in bold (with a language
  server); hovers show the server's documentation with formatting.
- Inlay hints: the language server's inferred types and parameter names appear in a faint pill after each line
  (Settings › Editor › Display › Inlay hints).
- Code lens: the language server's "3 references" or "Run Test" titles appear in the same pill (Settings › Editor ›
  Display › Code lens). While a program is paused in the debugger, the values of the variables used on the lines above
  the current one appear there too.
- Bracket pair colors (Editor ▸ Bracket Pair Colors, or Settings › Editor › Display) color matching `()`, `[]` and `{}`
  by nesting level in code. Semantic highlighting (Settings › Editor › Display, experimental) colors identifiers by the
  language server's classification.
- Each tab has its own undo history. Files over 20 MB open after asking, as plain text without highlighting.
- File ▸ Print… without a visible preview prints the source with its colors and line numbers.

### Snippets and Emmet

- Editor ▸ Edit User Snippets… opens your snippets for the current language in VS Code's format
  (`~/Library/Application Support/U-Editor/Snippets/<language>.json`; `*.code-snippets` files with a `scope` work too).
  They appear in the completion list before the built-in ones.
- Built-in snippets cover Markdown, LaTeX, HTML, Swift, Python, JavaScript, TypeScript, C, C++, Go, Rust, Java,
  Shell, Ruby, PHP, Kotlin, C#, Dart and Lua. Every language's pack and file names are listed in
  [docs/SupportedLanguages.md](docs/SupportedLanguages.md) (regenerate with `Scripts/gen-supported-languages.sh`).
- In HTML, Tab after an Emmet abbreviation expands it: `ul>li.item$*3`, `nav>a[href=#]{Link $}*4`,
  `(header>h1)+main+footer`, `.card>h2+p`. Tab then moves through the empty attributes and elements.

### Files

- **Encoding and line endings:** files are opened in their encoding (UTF-8, UTF-16 with byte order mark, Windows
  Latin 1, …) and saved in it again. The status bar menus convert to another encoding or line ending (LF, CRLF, CR),
  or reopen the file in another encoding.
- **Local History:** every save keeps a version (up to 50 per file, 30 days). File ▸ Local History… shows what changed
  since each version and restores one.
- **Compare:** File ▸ Compare with Saved (and Revert to Saved), with Clipboard (the selection or the document) or with
  File… — side by side.
- **Single changes:** click a change bar at the right edge of the line numbers: Show Change…, Stage Change (just that
  part of the file) or Revert Change… (back to the last commit).
- **Merge conflicts:** a document with `<<<<<<<` blocks shows a bar with Accept Current, Accept Incoming and Accept
  Both for the conflict at the caret, and previous/next. The two sides are tinted.
- **File History…:** File ▸ File History… lists the Git commits of the file, following renames, and its
  Local History versions in one list, newest first. Select an entry to see a side-by-side diff with the current text,
  then Restore. Hover a commit for its full SHA, author and subject. Local History… is still available for saves only.
- **Resolve Merge Conflicts…:** File ▸ Resolve Merge Conflicts… opens a 3-way sheet for a file in a conflicted merge:
  ours, theirs and the result, with base when the file has diff3 markers. Choose Accept Ours, Theirs or Both per
  conflict (More has Theirs Then Ours, Base, and bulk choices for the unresolved ones). Apply Result replaces the
  document once every conflict is resolved.
- **Import as Markdown…:** File ▸ Import as Markdown… (also in the command palette) opens a file as a new Markdown document. Word (`.docx`, and `.doc` with `textutil` on macOS), OpenDocument text (`.odt`, `.fodt`), Excel (`.xlsx`, `.ods` as tables or one section per sheet), PowerPoint (`.pptx`, `.odp`: one `## Slide N` section per slide, notes as quotes), EPUB, Pages and Keynote previews (`.pages`, `.key`, `.numbers`), Google Docs, Sheets and Slides links (open link plus export link), RTF, HTML and LaTeX are supported, plus OPML outlines, Jupyter notebooks (`.ipynb`, cells as Markdown and code blocks), SRT/VTT subtitles (cue list), iCalendar and vCard (`.ics`, `.vcf`), BibTeX and RIS bibliographies, email (`.eml`, `.mbox`), Fountain screenplays (`.fountain`, `.spmd`; scenes, dialogue and transitions kept), MHTML and Safari web archives (`.mhtml`, `.webarchive`). No extra tools are needed for these. Legacy `.xls` and `.ppt` (and `.doc` off macOS) need LibreOffice: `brew install --cask libreoffice`. Without it, U-Editor shows an install hint. Other text files open as plain text.
- **From Terminal:** `u-editor convert in out` picks the format from the extension. Output is Markdown or text, CSV, TSV or PSV for tables, or PDF for iWork previews. Example: `u-editor convert a.docx a.md`, `u-editor convert b.xlsx b.csv`.
- The file tree follows changes made outside the editor (Git, builds, the Finder).

## AI chat

Open it with the sparkles button or ⇧⌘I.

- Pick the provider and model from the header menu (Apple Intelligence, Claude, OpenAI, Gemini, Ollama). A green
  checkmark means an API key is stored; the key button opens the API key setup (Keychain). Ollama runs locally and
  needs no key. **Apple Intelligence** runs on device, needs no key and is listed only on Macs where it is turned on
  (Settings › AI shows why it is unavailable otherwise).
- The paperclip chip shows what is sent with your question: the selection, else the open file, else the project.
  Click it to leave the context out.
- Return sends, ⇧Return adds a line (or ⌘Return to send — Settings › AI).
- Answers render Markdown. Code blocks have **Copy** and **Insert** (inserts at the editor caret, replacing the
  selection). Hover a message to copy, regenerate or delete it. The stop button cancels a running answer.
- Settings › AI: default models, temperature (for providers that use it), answer length, custom instructions that
  are added to every conversation, the Ollama server address.
- **Inline suggestions** (Settings › AI, off by default): after a pause while typing, the chosen provider proposes
  the rest of the line or statement as gray text. Tab inserts it, Esc dismisses it.

### AI actions (Editor › AI)

- **Edit Selection with AI…** (⌥⇧⌘E): describe the change ("make this async", "shorter and friendlier"). The
  proposed result opens side by side with the original; **Replace Selection** applies it, Cancel discards it.
- **Explain Selection**, **Fix Problem at Caret** (the error or warning on the caret line), **Add Documentation** and
  **Summarize Document** answer in the AI Chat.
- All actions are also in the command palette. They use the chat's provider.

## Writing Tools, translation and dictation

- **Writing Tools** (Apple Intelligence; Edit menu, context menu or the Writing Tools button in the selection) work
  inline in Markdown, text and LaTeX documents and in the visual editor. Front matter, code blocks and math are left
  untouched. In source code Writing Tools are off, so a rewrite can never break a program.
- **Edit › Translate Selection…** shows the system translation; **Replace with Translation** puts it into the document.
- **Edit › Transcribe Audio File…** turns a recording (m4a, mp3, wav, aiff…) into text at the caret, on device. The
  language model downloads on first use.
- Dictation (press the Fn/🌐 key twice) works in every editor.

## macOS integration

- **Spotlight** finds your recent documents and projects (Settings › General › Show recent documents and projects in
  Spotlight). Choosing a result opens it in U-Editor.
- **Handoff:** the open document is offered to your other Macs.
- **Services** (any app's app menu › Services): *Open in U-Editor* opens selected files or a selected file path,
  *New U-Editor Document with Selection* starts a document with the selected text.
- **File › Share…** shares the file (or the text of an untitled document).
- **Shortcuts, Siri and Spotlight actions** (app bundle built with Xcode): Open Document, Open File, Open Project, New
  Document (with text) and Append to Document.
- **Control Center / menu bar:** add the *New U-Editor Document* control.
- **Quick Look:** press Space on a `.md` or `.tex` file in Finder to see it rendered.

## Git and pull requests

The History section draws the branch graph of all branches (as `git log --graph` does).

The Git panel (bottom) has two tabs. **Changes**: stage, unstage, discard, commit, diff, fetch, pull, push (to the
upstream), stash and branches. **Generate Message** writes the commit message for the staged changes with AI. **Pull Requests**: the open pull requests of a GitHub `origin`, or merge requests of a
GitLab one (the host for self-hosted GitLab is set in Settings › Accounts); **Check Out** fetches one into a local
branch (`pr/123`, `mr/45`). Store a personal access token in Settings › Accounts for private repositories and higher
rate limits; it is kept in the Keychain.

## Notes and writing

- **Wiki-links:** `[[Note]]`, `[[Note#Heading]]`, `[[Note|shown text]]` link notes (Markdown files in the project, or
  in the folder of the open note). Typing `[[` suggests note names. ⌘-click a link to open the note — at the heading
  if there is one; a missing note can be created on the spot. In the preview, wiki-links are clickable.
- **Sidebar ▸ Notes:** *Links* shows the backlinks of the open note (with the line that links), its outgoing links and
  unlinked mentions of its title; *Tags* lists every `#tag` and front-matter `tags:` with their notes.
- **Daily notes:** File ▸ Open Today's Note (⌃⌘T) opens `Daily/<date>.md` (folder and template in Settings › Editor ›
  Writing), also as a Shortcuts/Siri action and a Control Center control.
- **Templates:** put files into `.templates` in the project or into `~/Library/Application Support/U-Editor/Templates`
  (Command Palette ▸ Show Templates Folder); they appear first in File ▸ New From Template… `{{date}}`, `{{time}}`,
  `{{weekday}}`, `{{title}}` and `{{date:FORMAT}}` are filled in.
- **Tables:** Format ▸ Table ▸ Insert Table, Format Table (aligns the columns), Insert Row / Column. Inside a table Tab
  and ⇧Tab move between cells (and align the table); Tab in the last cell adds a row.
- **Footnotes:** Format ▸ Insert Footnote adds `[^n]` at the caret and its definition at the end; Go to Footnote jumps
  between reference and definition.
- **Writing goal:** `goal: 1000` in the front matter shows the progress in the status bar.
- **Style check** (Editor ▸ Style Check): filler words, weak adverbs, clichés and repeated words (English and German)
  are underlined as hints and listed under Issues.
- **Focus:** View ▸ Focus On ▸ Current Sentence / Current Paragraph fades the rest of the text in Focus mode (⌥⌘↩);
  View ▸ Typewriter Scrolling keeps the current line in the middle of the window.
- **Paste as Markdown** (Edit menu): rich text from a browser, Pages, Word or Mail becomes Markdown.
- **Mermaid:** a ```` ```mermaid ```` block is drawn as a diagram in the preview.

## LaTeX

Compiling and SyncTeX need a TeX distribution (MacTeX or TeX Live). `texcount` (optional) gives exact word counts.

- **Compile:** the PDF preview recompiles about 0.7 s after you stop typing. It makes one pass (no biber, no second run).
  An included file is read from disk, so save it to show its edits.
- **Root file:** magic comments set the engine and the root: `% !TEX program = lualatex`, `% !TEX root = ../main.tex`.
  Without one, a file with `\documentclass` is its own root. A child file that a `.tex` file in the same or parent
  folder `\input`s or `\include`s compiles through that file.
- **Issues:** errors and warnings from the TeX log (file and line, over/underfull boxes, package warnings) are listed
  under Navigator ▸ Issues with the source LaTeX. Click one to open the line.
- **SyncTeX:** Format ▸ LaTeX ▸ Show Caret in PDF scrolls the PDF to the caret. ⌘-click in the PDF opens the source line.
- **Insert Symbol** (Format ▸ LaTeX): Greek letters, operators, relations and arrows.
- **Mark Up Selection** (Format ▸ LaTeX) wraps the selection in `\todo`, `\comment`, `\added`, `\deleted` or `\hl`.
  Load the packages yourself (todonotes, comment, changes, soul); the command does not add `\usepackage`.
- **Word Count…** (Format ▸ LaTeX) uses `texcount` on a saved file when it is installed, otherwise a built-in counter.

## REPL and Environment

Python needs `python3`, R needs `R`. IPython (Python) and radian (R) are optional and give a better prompt.

- **Send code:** ⌘↩ sends the line or selection to the REPL; ⇧⌘↩ sends the chunk, a `# %%` cell, a fenced code block or
  a paragraph. Editor ▸ Send File sends the whole file. The first send starts a terminal tab called "Python REPL" or
  "R REPL"; later sends reuse it. Editor ▸ Start REPL and Show Environment start it without sending.
- **Environment pane:** the bottom panel's Environment tab has Variables, Plots and Data. The Python and R helpers load
  when the REPL starts and update the pane after each command. Plots shows matplotlib and R plots; Data shows pandas and
  R data frames.
- **Interpreter:** the menu in the Environment pane lists the project's `.venv`, `venv` or `env`, uv, Poetry, conda and
  the system Python. The choice is saved per project and used by Run and the Python REPL. The language server does not
  use it yet.
- **Scratch files:** File ▸ New Scratch File creates a file for Python, R, Julia, JavaScript, Swift, shell, Octave, Ruby
  or Lua in `~/Library/Application Support/U-Editor/Scratches/`. The Environment helpers exist for Python and R only.

## Data: SQL and HTTP

SQL needs the command line tool of each database: `sqlite3` (`brew install sqlite`), `psql` (`brew install libpq`) or
`mysql` (`brew install mysql-client`). A missing tool shows the install hint instead of failing. HTTP needs nothing extra.

- **Connections:** Navigator ▸ Data ▸ New Connection… adds a SQLite file, PostgreSQL or MySQL connection. Passwords are
  stored in the Keychain. Edit… and Remove Connection are in the row's menu. The Tables list has Select First 100 Rows,
  Copy Name and Refresh Tables.
- **Run SQL:** in a `.sql` file, ⌘↩ runs the statement at the caret (or the selection) on the active connection and shows
  the rows in the bottom panel's Results tab. Product ▸ Data ▸ Run SQL Statement and Explain SQL Statement do the same.
  Without an active connection, ⌘↩ sends the line to the REPL as before.
- **Parquet:** `.parquet` files need `duckdb` (`brew install duckdb`); a missing tool shows the install hint.
- **HTTP requests:** in a `.http` or `.rest` file, ⌘↩ sends the request under the caret. Separate requests with `###`;
  name one with `### name` or `# @name`. Use `{{variable}}` and `@name = value` lines, plus built-ins such as `{{$uuid}}`
  and `{{$timestamp}}`. The Environment picker in Navigator ▸ Data reads `http-client.env.json` and
  `http-client.private.env.json` next to the file (the `$shared` block applies to every environment).
- **Responses:** the Results tab shows status, headers and the body, pretty-printed when it is JSON. Product ▸ Data ▸
  Show Results and Show Data open the tabs; Send HTTP Request sends the request under the caret.

## Notebook

Editor ▸ Show Notebook opens the Notebook tab of the bottom panel. It runs cells for Python, R and Julia, through a
one-shot interpreter run (`python3`, `Rscript`, `julia`). Variables are shared by the cells of one run, but not kept
between runs; use the REPL when you need state.

- **Cells:** a `# %%` script is split at its markers (`# %% [markdown]` cells are text). An `.Rmd` or `.qmd` file has its
  `{r}`, `{python}` and `{julia}` chunks as code cells. Run Notebook Cell, Run All Notebook Cells and Run Through Here
  (the buttons in the tab) run the cells you choose. Output shows under each cell: text, and PNG images for `.ipynb`.
- **Jupyter notebooks:** an `.ipynb` file is an editable cell list: add, delete, move, convert between code and
  Markdown, run, and clear outputs. It is saved as nbformat 4 JSON; metadata and outputs you do not edit are kept.
  Images from a run are not captured; only images already stored in the file are shown.
- **Knit and Render:** Editor ▸ Knit or Render Document runs `rmarkdown::render` for `.Rmd` (needs `Rscript` with the
  rmarkdown package) and `quarto render` for `.qmd` (needs the Quarto CLI). The result opens in the default app.
- **Install:** `python3`, `R` and `julia` for their cells; `Rscript` and `quarto` for Knit and Render. A missing tool
  shows an install hint instead of an error.
- Output is shown in the panel, not inside the editor text. There are no keyboard shortcuts for notebook commands.

## Build, run, tasks, tests and debugging

- **Product ▸ Test** (⇧⌘U) runs the project's tests (Swift package, Cargo, Go, a `package.json` `test` script) or the
  `test` command of the open file's language pack.
- **Settings ▸ Languages** lists the tools of every language pack (language server, formatter, linter, debugger, run
  and build programs) with Installed/Missing and a button that copies the install command. Opening a file whose tools
  are missing shows a bar with the same offer (Not Now, or Don't Ask Again per language).
- **Linter and Issues:** when a language's linter is installed (ruff, eslint, shellcheck, …) it checks the saved file and
  its findings are underlined like language-server diagnostics. The Issues sidebar tab also lists the errors and
  warnings found in the output of Build, Run and Test (click one to open the file) and can be filtered by severity
  and text. Editor ▸ Inline Problems (Error Lens) shows each problem at the end of its line.
- **Product ▸ Run Task…** (⌃⌥⌘R) lists the tasks of `.ueditor/tasks.json`, `.vscode/tasks.json`, `package.json`
  scripts and Makefile targets; the chosen one runs in the console. Edit Tasks File… creates `.ueditor/tasks.json`:

  ```json
  { "tasks": [ { "name": "Serve docs", "command": "python3 -m http.server", "cwd": "docs" } ] }
  ```

- **Tests** (sidebar): finds the tests of Swift packages, pytest, Cargo and Go; Run All or double-click one test;
  passed / failed / skipped per test, the output on request.
- **Debugging:** Debug ▸ Edit Breakpoint… adds a condition, a hit count or a log message (a logpoint, shown orange
  with a diamond). The Debug panel has watch expressions (re-evaluated at every pause) and an Evaluate field; the
  line where the program paused is highlighted.
- **Terminal:** a full terminal emulator — colors, vim, htop, less, mouse — with several terminals as tabs (+).

## Tables: CSV, SQLite and Parquet

- **Show as Table:** Editor ▸ Show as Table (also in the command palette) opens a `.csv`, `.tsv` or `.psv` file as a grid in a sheet. Click a header to sort, type in the filter to narrow rows, and double-click a cell to edit. Find searches all columns or one. The delimiter picker and the header toggle fix misdetected files.
- **Add Row, Delete Selected Rows:** buttons in the sheet. ⌘C copies the selected rows as tab-separated text.
- **Apply to Document** writes the grid back to the text (undo works). **Save Excel-Safe Copy…** writes a copy that Excel opens without changing numbers, dates or leading zeros.
- **SQLite and Parquet:** `.sqlite`, `.sqlite3`, `.db3` and `.parquet` files open read-only in a viewer tab with a table picker. The first 5000 rows show, with the total count. SQLite uses `sqlite3`; Parquet uses `duckdb`.

## Specialty tools

Product ▸ Specialty Tools (also in the command palette) has three commands. They need no extra installs.

- **Preview G-code Toolpath…** on a `.gcode`, `.nc` or `.ngc` file: a top view of the moves. G0 (rapid) and G1 (feed) lines, G2/G3 arcs (I/J or R), G20/G21 units, G90/G91 absolute or relative, G92 offsets and comments are read. A layer slider steps through Z heights, a toggle shows or hides rapid moves, and the sheet reports bounds, cutting length and warnings for unsupported codes.
- **Browse AppleScript Dictionary…**: reads an open `.sdef` file, or runs the system `sdef` tool on an app you choose (Finder, Mail, Music…). Filter by name; suites, commands, classes and enumerations are listed.
- **Open COBOL Copybook**: put the cursor on a `COPY NAME.` line and run it. U-Editor looks for `NAME.cbl`, `NAME.cpy` and similar next to the file, in `copy/` and `copybooks/` folders, and in the project root. An alert appears if none is found.

## Settings (⌘,)

| Pane | Options |
|---|---|
| General | Welcome window at launch, startup restore, auto-save + delay, default extension for new files, trash confirmation, hidden files, excluded names |
| Appearance | System / Light / Dark (applies to the whole app), editor theme (Automatic, Xcode Light/Dark, Dracula, Nord, Solarized, GitHub, One Dark, imported VS Code or TextMate themes; also View ▸ Editor Theme), status bar, compact tabs |
| Editor | font, line spacing, tabs, auto-indent, bracket pairs, wrap, line numbers, invisibles, minimap, syntax engine, heading sizes, snippets, list continuation, smart typography, checks, formatter + format on save, calculations, completion, spell checking, on-save cleanups |
| Preview | font size, math, code highlighting, scroll sync, pages (paper, margins, header, footer, page numbers) |
| AI | default provider, models, temperature, answer length, send key, context default, custom instructions, inline suggestions, Ollama URL and model downloads, API keys |
| Accounts | GitHub and GitLab tokens (Keychain), GitLab host |
| Console | font size, clear before build/run |

Each pane has **Restore Defaults**. Changes apply immediately. The toolbar is customized with View ▸ Customize
Toolbar….

## Keyboard shortcuts

U-Editor uses the standard macOS shortcuts and, for IDE commands, Xcode's. Help ▸ Keyboard Shortcuts (⌃⌘K) lists
every one and can be searched.

| Action | Shortcut | Action | Shortcut |
|---|---|---|---|
| New File / From Template | ⌘N / ⌥⌘N | New Folder / Project | ⇧⌘N / ⌃⌘N |
| Open / Open Folder | ⌘O / ⌥⌘O | Welcome Window | ⇧⌘1 |
| Save / Save All | ⌘S / ⌥⌘S | Duplicate / Save As | ⇧⌘S / ⌥⇧⌘S |
| Close Tab / Window | ⌘W / ⇧⌘W | New Window | ⌥⇧⌘N |
| Page Setup / Print | ⇧⌘P / ⌘P | Export as PDF | ⇧⌘E |
| Find / Find and Replace | ⌘F / ⌥⌘F | Find in Project | ⇧⌘F |
| Find Next / Previous / Selection | ⌘G / ⇧⌘G / ⌘E | Spelling / Check Document | ⌘: / ⌘; |
| Comment or Uncomment | ⌘/ | Duplicate / Delete Line | ⇧⌘D / ⇧⌘K |
| Move Line Up / Down | ⌥⌘↑ / ⌥⌘↓ | Select Next Occurrence | ⌘D |
| Bold / Italic / Underline | ⌘B / ⌘I / ⌘U | Add Link / Strikethrough | ⌘K / ⇧⌘X |
| Show Sidebar / Inspector | ⌃⌘S / ⌃⌘I | Show Toolbar | ⌥⌘T |
| Document / Project Mode | ⌃⌥⌘1 / ⌃⌥⌘2 | Source / Split / Preview / Visual | ⌃⌘1 … ⌃⌘4 |
| Outline / Console | ⌃⌘O / ⌃` | Preview / AI Chat | ⌥⌘P / ⇧⌘I |
| Focus Mode | ⌥⌘↩ | Command Palette | ⌥⇧⌘A |
| Open Quickly / Symbols | ⇧⌘O / ⌘T | Go to Line / Code Actions | ⌘L / ⇧⌘A |
| Tabs | ⌘1…⌘9, ⌃Tab, ⇧⌘T | Split Editor | ⌃⌘\ / ⌃⇧⌘\ |
| Calculations | ⌥⌘= | Text Statistics | ⌥⌘I |
| Fold / Fold All / Unfold All | ⌥⌘← / ⌥⇧⌘← / ⌥⇧⌘→ | Format Document | ⌥⇧⌘F |
| Build / Run / Stop | ⇧⌘B / ⌘R / ⌘. | Add or Remove Breakpoint | ⌘\ |
| Start Debugging / Continue | ⌥⇧⌘D / ⌃⌘Y | Step Over / Into / Out | F6 / F7 / F8 |
| Preview Zoom | ⌃⌘= / ⌃⌘- / ⌃⌘0 | Preview Window | ⌥⇧⌘P |
| Text Size | ⌘+ / ⌘- / ⌘0 | Help / Shortcuts | ⌘? / ⌃⌘K |
| Edit Selection with AI | ⌥⇧⌘E | Rename Symbol | ⌃⌘E |
| Select All Occurrences | ⌃⌘G | Add Cursor Above / Below | ⌃⇧↑ / ⌃⇧↓ |
| Expand / Shrink Selection | ⌃⇧⌘→ / ⌃⇧⌘← | Jump to Definition | ⌃⌘J |
| Find References | ⌃⇧⌘F | Toggle Bookmark | ⌃⌘B |
| Next / Previous Bookmark | ⌃⌥⌘↓ / ⌃⌥⌘↑ | Run Task | ⌃⌥⌘R |
| Open Today's Note | ⌃⌘T | Send Line or Selection to REPL | ⌘↩ |
| Send Chunk to REPL | ⇧⌘↩ | Switch Header / Source | ⌃⌘↑ |

⌘↩ and ⇧⌘↩ run the SQL statement or HTTP request when the file is `.sql`, `.http` or `.rest` (see Data above).

The Format commands apply to Markdown, LaTeX and HTML (they are unavailable for code).

## Building

```bash
unset GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_COUNT   # these can break SwiftPM dependency fetches
swift build
swift run U-Editor
```

The GitHub Actions workflow `.github/workflows/build.yml` builds and tests on a macOS runner for every push.

The full app bundle (App Intents, Quick Look preview, Control Center control) is built with Xcode:

```bash
brew install xcodegen
./Scripts/generate-xcode-project.sh     # creates Xcode/U-Editor.xcodeproj
open Xcode/U-Editor.xcodeproj           # choose your team under Signing, then Run
./Scripts/build-xcode-app.sh            # or build a Release bundle from the command line
```

Extensions only load from a signed app, so sign it with your team for Quick Look and the control.

## Troubleshooting

- **The chat says the API key was rejected**: open the key button in the chat header and store a valid key.
- **Ollama: "Could not reach Ollama"**: start it with `ollama serve`, pull a model (`ollama pull llama3.2`) and
  check the address in Settings › AI.
- **A folder is missing in the sidebar**: it may be in the excluded names or hidden (Settings › General).
- **Files changed on disk**: unchanged documents reload automatically; with unsaved edits you are asked.
