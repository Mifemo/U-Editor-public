# PORT-LINUX — Bring M1–M3 to the GTK branch
Tags: any-env tier:strong (build needs-linux later)   Deps: F4   Branch: claude/kind-hamilton-qhhtfn
## Do
1. Separate worktree: git worktree add /home/user/wt-linux origin/claude/kind-hamilton-qhhtfn -B claude/kind-hamilton-qhhtfn. Read its docs/ARCHITECTURE.md + Package.swift first (tools 5.9, no TCA, GTK main thread, ue_as_* casts in Targets/CGtk/shim.h).
2. Copy verbatim from the integration branch: Targets/LanguageKit (incl. Packs, Keymaps, generated files, Vim, DockerCLI, LaunchConfiguration…), Targets/FormatKit, Scripts/gen-packs.sh, gen-keymaps.sh, vendor-grammar.sh, gen-ts-queries.py, the 16 new Targets/TreeSitter/CTreeSitter* grammar dirs, Tests/LanguageKitTests, Tests/FormatKitTests. Add targets to Package.swift (no unsafe flags). Make LanguageKit/FormatKit compile on Linux: FoundationXML imports, no Darwin-only APIs (#if canImport(Darwin) guards).
3. Re-point Linux UEditorCore: LSP/Discovery/LanguageRegistry.swift + ServerConfig, Services/RunPlan.swift, DAP adapter table, ExternalFormatter, highlighting (new grammars + vendored queries) to LanguageKit like main did (port the main-branch diffs of those files).
4. GTK UI (GNOME HIG, libadwaita), in priority order: tabs reorder/detach + Move Tab Left/Right (AdwTabView); Preferences ▸ Languages (doctor) page; Vim key controller on GtkSourceView feeding VimEngine + mode label; Docker sidebar panel; REPL send-to-terminal (VTE); CSV grid (GtkColumnView); LaTeX PDF + SyncTeX via WebKitGTK/pdf.js (defer if heavy); CLI commands (run/fmt/lint/doctor/convert) — CLI is shared code, port directly.
5. Update docs (README, docs/SupportedLanguages.md). Commit [skip ci] in logical chunks, push origin claude/kind-hamilton-qhhtfn.
## Done when
Shared targets + CLI + registry wiring ported; GTK UI items done or listed as deferred in README.
