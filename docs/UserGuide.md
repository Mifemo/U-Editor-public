# User Guide

## Main Areas

- **Editor area**: Document editing and visual content views
- **Sidebar/panels**: Project, Git, terminal, and output panels
- **Data**: Navigator ▸ Data connects to SQLite, PostgreSQL and MySQL (install `sqlite3`, `psql` or `mysql`) and runs `.sql` files with ⌘↩; `.http` and `.rest` files send requests with ⌘↩.
- **AI tools**: Chat and inline completion functionality
- **Preview**: Markdown/LaTeX preview integrations

## Typical Workflow

1. Open a project/workspace.
2. Edit files in the main editor panel.
3. Use language tooling (LSP) for diagnostics/completion.
4. Use integrated Git views for diffs and change review.
5. Use AI chat for assistance and inline completion suggestions.
6. Use terminal/build panels for compile and command output.

## Importing Files

- **File ▸ Import as Markdown…** converts Word (`.docx`), OpenDocument text, sheets and slides, EPUB, Pages/Keynote/Numbers previews, Google Docs links, RTF, HTML, LaTeX, OPML, Jupyter notebooks (`.ipynb`), SRT/VTT subtitles, ICS/VCF, BibTeX, RIS, EML/MBOX, Fountain screenplays (`.fountain`), MHTML and webarchive files into a new Markdown document.
- Spreadsheets become tables; slides become `## Slide N` sections with notes as quotes.
- Most formats need no extra tools. Legacy `.xls`, `.ppt` and (off macOS) `.doc` need LibreOffice (`brew install --cask libreoffice`).
- Terminal: `u-editor convert in out` uses the same converters (Markdown, text, CSV/TSV/PSV, PDF for iWork previews).

## Tables

- **Editor ▸ Show as Table** opens CSV, TSV and PSV files as a sortable, filterable grid. Edit cells, add or delete rows, then **Apply to Document**, or save an Excel-safe copy.
- SQLite (`.sqlite`, `.db3`) and Parquet files open read-only. SQLite needs `sqlite3`; Parquet needs `duckdb` (`brew install duckdb`).

## Specialty Tools

- **Product ▸ Specialty Tools** has a G-code toolpath preview (top view, layer slider), an AppleScript dictionary browser (`.sdef` files or any app, via the system `sdef` tool) and Open COBOL Copybook (COPY lines).
- COBOL and Fortran files show fixed-form rulers and shading. No extra installs are needed.

## LaTeX and REPL

- **LaTeX:** the PDF preview needs MacTeX or TeX Live. Magic comments set the root file and engine; errors appear under Issues; SyncTeX links PDF and source. `texcount` is optional for word counts.
- **REPL:** ⌘↩ sends a line or selection to a Python or R REPL; the Environment pane shows variables, plots and data frames. Needs `python3` or `R`; IPython and radian are optional.

## AI Usage

- Configure provider credentials in settings/UI prompts.
- Choose provider/context depending on your task.
- Use AI chat for explanation, refactoring ideas, and generation.

## Git Usage

- Inspect changes using diff views.
- Review conflict and merge support panels when available.
- File ▸ File History… shows the Git commits and saved versions of the current file with diffs and Restore.
- File ▸ Resolve Merge Conflicts… picks ours, theirs or both for each conflict in a 3-way sheet.
- Use PR/MR related UI components where configured.

## Preferences

Use Settings (macOS) for general behavior, appearance, and editor options.
