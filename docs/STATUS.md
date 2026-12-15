# Task board

**User action needed:** Re-run Scripts/test-all-branches.sh (Linux needs Docker), fix with agy per docs/TEST-PLAN.md, then merge the new PR into main.

Rules: AGENTS.md › Work loop. Take the first `todo` row whose deps are `done` and whose tags you meet.
States: `todo` → `claimed` (tool, date) → `done` (commit) → `verified` (after a needs-mac VERIFY task).
Cards: docs/tasks/<ID>.md (missing card → write it from docs/PLAN.md with docs/tasks/_TEMPLATE.md).

| ID | Tags | Deps | State | Agent / date | Commit | Note |
|---|---|---|---|---|---|---|
| P0 | any-env tier:cheap | – | done | Claude 2026-10-13 | a4ead18 | CLAUDE.md + docs/PLAN.md |
| P1 | any-env tier:strong | – | done | Claude 2026-10-14 | a0a5f54 | Movable tabs; needs VERIFY-A |
| P2 | any-env tier:strong | – | done | Claude 2026-10-14 | c7026b1 | LanguageKit + 8 packs; needs VERIFY-A |
| P3 | any-env tier:cheap | P2 | done (WIP) | Claude 2026-10-14 | 663f0fc | 126 packs + shared-ext schema, unvalidated → P3V |
| P3V | any-env tier:cheap | P3 | done | Claude 2026-10-15 | d5c3495 | 134 packs embedded; gen-packs --check passes |
| VERIFY-A | needs-mac tier:strong | P3V | verified | Antigravity 2026-10-15 | dd35e9a | swift build/test passes, DocumentImporter/SQLClientTests fixed |
| P4 | any-env tier:strong | P3V | done | Claude 2026-10-15 | addb221 | 16 grammars; skipped kotlin/sql/haskell/scala/julia/latex (size), dockerfile, vue |
| P5 | any-env tier:strong | VERIFY-A | done | Claude 2026-10-15 (ahead of VERIFY-A by user request) | 71d2edb+392e808 | Doctor, Languages settings, Test ⇧⌘U, pack lint, Error Lens, CLI; run gutter (▶ mouse-only) + fix-on-save (Python ruff) done in Gap closing 2; deferred Run-at-Cursor keyboard/VO, non-Python fixers, test ids for swift/cargo |
| VERIFY-B | needs-mac tier:strong | P4, P5, P7 | verified | Antigravity 2026-10-15 | dd35e9a | AppShortcuts/c pack/keymaps fixed |
| P6 | any-env tier:strong | VERIFY-B | done | Claude 2026-10-15 (ahead of verify by user request) | 480aa03 | Code actions, peek, hierarchies, semantic tokens, code lens, bracket colors — Gap closing 5: clickable lens commands (unverified on Mac); deferred token deltas |
| P7 | any-env tier:strong | VERIFY-B | done | Claude 2026-10-15 (ahead of verify by user request) | 16204ff | launch.json, more adapters, exception breakpoints; deferred java-debug, js-debug child sessions, disassembly |
| VERIFY-C | needs-mac tier:strong | P6 | verified | Antigravity 2026-10-15 | dd35e9a | swift build/test passes |
| VERIFY-MONTEREY | needs-mac tier:strong | VERIFY-D | verified | Antigravity 2026-10-15 | 689de5a | swift build/test passes, macOS 12 availability & tests fixed |
| VERIFY-LINUX | needs-linux tier:strong | VERIFY-D | todo | user | 2026-10-15 | Skipped by user (no disk/Docker). Build/test claude/kind-hamilton-qhhtfn (Docker on Mac ok) |
| MANUAL-CHECK | needs-mac (person) | VERIFY-D | done | user | 2026-10-15 | Checked manually by user. Click-through checklist docs/tasks/MANUAL-CHECK.md |
| MERGE | user | all VERIFY + MANUAL-CHECK | done | user OK | 2026-10-15 | PR #13 merged. User merges PR #13 into main (M1–M3), see docs/TEST-PLAN.md §5 |
| M4-L1 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L1.md |
| M4-L2 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L2.md |
| M4-L3 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L3.md |
| M4-L4 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L4.md |
| M4-L5 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L5.md |
| M4-L6 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L6.md |
| M4-L7 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L7.md |
| M4-L8 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L8.md |
| M4-L9 | needs-linux tier:strong | VERIFY-LINUX | done | Claude 2026-10-15 | 913d029 | docs/tasks/M4-L9.md |
| PORT-MONTEREY | any-env tier:strong | F4 | done | Claude 2026-10-15 | 1e43db6 | Branch claude/macos-12-monterey |
| PORT-LINUX | any-env tier:strong | F4 | done | Claude 2026-10-15 | 5ddd269 | Branch claude/kind-hamilton-qhhtfn |
| P11 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 7557911+10dc4bb | Vim + keymap presets (wave 1) |
| P12 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 7557911+10dc4bb | Docker + Dev Containers (wave 1) |
| P8 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 8df39c9 | REPL bridge + RStudio panes (wave 2) — Help/Packages panes + Julia/Octave helpers added (unverified on Mac); deferred: Octave auto-sync after input, Julia/Octave plots |
| P10 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 8df39c9 | Overleaf-style LaTeX (wave 2) — Gap closing 3: latexmk on save, .bib/\label completion done; deferred: live-compile latexmk, stale-result guard, \input crawl |
| P9 | any-env tier:strong | P8 | done | Claude 2026-10-15 | 389c832 | Notebooks (wave 3) — REPL output capture (marker-delimited, Editor ▸ Run Notebook Cell in REPL) + one-line inline output after cells added, unverified on Mac; deferred: multi-line/image output blocks under cells |
| P15 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 389c832 | Git upgrades (wave 3) — Gap closing 5: status-bar blame click opens commit-details popover (unverified on Mac); deferred: blame hover, interactive rebase |
| P13 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 793ccd5 | SQL + HTTP clients (wave 4) — deferred: CSV viewer, UI tests |
| P14 | any-env tier:strong | P7 | done | Claude 2026-10-15 | 793ccd5 | Build ecosystems (wave 4) — Gap closing 3: dependency panel, outdated check, Xcode scheme picker, live reload done; deferred: Gradle/Lazarus lists, Maven/SwiftPM outdated, simulator/destination picker, swatches, CMake hint |
| P16 | any-env tier:strong | P8 | done | Claude 2026-10-15 | 6b672ee | Niche: G-code, COBOL/Fortran columns, sdef (wave 5) — MATLAB REPL + workspace helper added (ue_repl timer sync, unverified on Mac) — deferred: 3D G-code view |
| P17 | any-env tier:cheap | P8, P10, P11 | done | Claude 2026-10-15 | 6b672ee | Polish: snippets, templates, icons, docs (wave 5) — Starters category (15 templates) + postfix templates (PostfixTemplates.swift, `expr.if`) added; live templates = existing snippets |
| VERIFY-D | needs-mac tier:strong | P8–P17 | verified | Antigravity 2026-10-15 | dd35e9a | swift build/test passes, LanguageKitTests/Vim/DockerCLI fixed |
| F1 | any-env tier:strong | P17 | done | Claude 2026-10-15 | 6bff965 | FormatKit core + text formats — deferred: FormatExport wrapper (docx route in DocumentExporter, CLI export hook) done; tree UI, odt/epub menu entries open |
| F2 | any-env tier:strong | F1 | done | Claude 2026-10-15 | a140a6f | Office read (docx/odt/xlsx/ods/pptx/epub/iWork/Google) — deferred: iWork .iwa text, DOCX footnotes/text boxes, formulas, fods |
| F3 | any-env tier:strong | F1 | done | Claude 2026-10-15 | a140a6f | CSV grid, SQLite, Parquet, xlsx edit — deferred: streaming load UI (xlsx/ods save + rainbow done) |
| F4 | any-env tier:strong | F2, F3 | done | Claude 2026-10-15 | 4089c1a | Writers, PDF, diagrams, log viewer — deferred: Google Drive export, Mac test (PDF UI + preview wiring done, see Deferred)
| GAP-MAC | any-env tier:strong | F4 | done | Claude 2026-10-15 | ad7b55f | Gap closing 1–5 on claude/intelligent-edison-vuvfey (unverified on Mac) |

## Deferred items
Out of scope (not planned): Google Drive OAuth export, iWork .iwa text, interactive rebase, java-debug, js-debug child sessions, 3D G-code view, semantic-token deltas.
- P4: skipped kotlin/sql/haskell/scala/julia/latex (size), dockerfile, vue
- P5: Run-at-Cursor keyboard/VoiceOver route, non-Python fixers, test ids for swift/cargo
- P8: Octave auto-sync after input, Julia/Octave plots
- P9: multi-line / image inline output blocks under cells
- P10: live-compile latexmk, stale-result guard, \input crawl
- P13: CSV viewer, UI tests
- P14: Gradle/Lazarus lists, Maven/SwiftPM outdated, simulator/destination picker, color swatches, CMake hint
- P15: blame hover
- F1: tree UI, odt/epub Export menu entries, CLI export hook
- F2: DOCX footnotes/text boxes, formulas, fods
- F3: streaming load UI (CSVDocument.load(fileAt:rowLimit:) ready, no app UI)
- F4: Mac test of PDF UI and diagram/markup/log preview wiring
- GAP-MAC: all items unverified until Mac `swift build && swift test` and click-through
- M4-L1: lightbulb, organize imports, inline values, launch.json (PORT-STATUS deferred)
- M4-L6: .ipynb cell editor, inline output, sidebar notebook page, Knit/Render, in-dialog PDF
- M4-L7/L9: color swatches; `"+p` can read stale text if typed before async clipboard read finishes
- All M4-L*: built/tested only after VERIFY-LINUX (Docker)
