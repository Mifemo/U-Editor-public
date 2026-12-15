# U-Editor — rules for every coding agent

Claude Code, Google Antigravity and GitHub Copilot all read this file. Tool-specific files (CLAUDE.md, GEMINI.md,
.agent/rules/, .github/copilot-instructions.md) only point here.

## Talk
Caveman mode. Few word. No filler/article/recap. Reply ≤5 line. Code, commit, docs = normal English.

## Work loop
1. `git pull --rebase` on branch `claude/intelligent-edison-vuvfey` (integration branch for main-line work).
2. Open docs/STATUS.md. Take first `todo` row whose deps are `done` and whose tags your environment meets (see Tags).
3. Claim: set row to `claimed`, your tool + date. Commit `Claim <ID> [skip ci]`, push.
4. Do it per its card docs/tasks/<ID>.md. No card → write one from docs/PLAN.md with docs/tasks/_TEMPLATE.md first.
5. Done: row → `done` + commit hash + one-line note. Commit msg ends `[skip ci]`. `git pull --rebase`, push.
6. Report ≤5 lines incl. what user must test on Mac. Last line always `User action: <what or none>`; keep the
   "User action needed" line at top of docs/STATUS.md current. Stop. One task per run unless asked otherwise.
Limit hit mid-task: commit WIP `[skip ci]`, push, write progress in STATUS note. Next agent continues.

## Tags (pick tasks you can do)
- `needs-mac`: must compile/run with Xcode → only agents running locally on the Mac.
- `needs-linux`: must build GTK branch → only agents on Linux.
- `any-env`: edits + scripts, no Swift compiler needed → any agent, cloud ok.
- `tier:cheap`: mechanical (JSON, snippets, docs) → cheapest model. `tier:strong`: Swift logic/architecture → strongest model.

## Map
Plan = docs/PLAN.md. Board = docs/STATUS.md. Cards = docs/tasks/.
main: app Targets/U-EditorCore/Sources (UEditorKit), CLI Targets/U-Editor-CLI.
Shared Foundation-only: Targets/LanguageKit (packs Targets/LanguageKit/Packs/*.json), Targets/FormatKit.
New language = new JSON (copy sibling) + Scripts/gen-packs.sh. No Swift.
Grammars = Targets/TreeSitter/CTreeSitter<X>/ via Scripts/vendor-grammar.sh. Packages/* dead, no touch.
Branch: main=macOS26 TCA1.21. claude/macos-12-monterey=macOS12 TCA1.9, Compat layer, no macOS13+ API.
claude/kind-hamilton-qhhtfn=Linux GTK4/libadwaita, tools 5.9, no TCA, GTK main thread, ue_as_* casts.
Ports trail main by one milestone. Never port unmerged work. Never push to main without user OK.

## Token
No broad exploration. grep -n, then read with offset/limit. Never read whole: TreeSitterQueries.swift,
*.generated.swift, parser.c, scanner.c, Package.resolved.

## Build
No CI minutes: every commit msg ends `[skip ci]`. No Copilot coding agent (issue → PR runs on Actions).
Mac: `swift build && swift test`. Without compiler: grep every symbol you call, match access control, keep it simple.
Shared code: Swift 5.9 + Swift 6 strict concurrency safe. Sendable. No Regex literal. No AppKit/GTK.
XCTest per new type. Missing external tool → install hint, never crash. No new dependency w/o user OK.

## UI
Apple: .claude/skills/macos-hig/SKILL.md + docs/DESIGN.md, DesignSystem/. Native > custom. Keyboard, VoiceOver,
Reduce Motion. Glass main only; Monterey via CompatibilityViews.
Linux: GNOME HIG, libadwaita widgets.
Tabs always movable (drag, other window, menu Move Tab Left/Right, VoiceOver). Never break.
Old rules (skills, DESIGN.md, MACOS12*.md, past commits) hold unless clash with plan.
