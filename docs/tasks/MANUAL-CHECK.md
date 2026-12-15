# MANUAL-CHECK — Click through the macOS 26 app (user)

Tags: needs-mac (person)   Deps: VERIFY-D   Branch: claude/intelligent-edison-vuvfey

Start the app: `swift run U-Editor` (or `./Scripts/build-macos-app.sh` and open `.build/App/U-Editor.app`).
Missing external tools are fine — the app must show an install hint, never crash. Note failures in docs/STATUS.md.

- [ ] Tabs: drag to reorder, drag into a second window, Window ▸ Move Tab Left/Right, VoiceOver Move Left/Right.
- [ ] Languages: Settings ▸ Languages lists tools; open .py/.R/.rs/.go/.yaml/.rb → highlighting; missing-tools bar.
- [ ] Run/Test: ⌘R and ⇧⌘U on a Python file and a Swift package; errors appear in Issues; Error Lens toggle.
- [ ] LSP: quick fix (light bulb), Organize Imports, Peek Definition (⌃⌘P), Call Hierarchy (⌃⌘H).
- [ ] Debug: breakpoint + step in Python (debugpy) and Swift (lldb-dap); Exception Breakpoints menu.
- [ ] Vim: Editor ▸ Vim Mode (⌃⌥⌘V): `ciw`, `.`, `u`, `:%s/a/b/g`, `qa…q @a`; keymap preset VS Code.
- [ ] Docker: sidebar Docker tab (start/stop/logs/shell); Dev Container reopen (if you have one).
- [ ] REPL: ⌘↩ in Python/R → REPL tab; Environment pane shows variables/plots.
- [ ] Notebooks: run a `# %%` cell; open an .ipynb.
- [ ] LaTeX: compile a .tex, error in Issues, Show Caret in PDF, ⌘-click in PDF → source.
- [ ] Git: inline blame, file history, 3-way merge on a conflict.
- [ ] SQL/HTTP: open a .sqlite and run a query; run a request in a .http file.
- [ ] Ecosystems: Run Task lists project tasks; ⌃⌘↑ header/source switch.
- [ ] Documents: open .csv (grid), .docx/.odt/.xlsx/.pptx/.epub (import), .pdf, .log; `u-editor convert in.docx out.md`.
- [ ] G-code preview, COBOL column rulers, AppleScript dictionary.
- [ ] HIG: keyboard-only navigation, VoiceOver labels, Reduce Motion, light/dark mode.
