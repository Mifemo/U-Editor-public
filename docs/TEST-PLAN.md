# Test plan: build, test and fix all three branches

For any agent running **locally** (Antigravity `agy` with Gemini, Claude Code CLI, Copilot agent mode) or for you by hand.
Rules for agents: AGENTS.md. Board: docs/STATUS.md. Nothing was compiled before this plan — expect compile errors.

| Branch | What | Where it builds |
|---|---|---|
| `claude/intelligent-edison-vuvfey` (PR #13 → main) | macOS 26 app, M1–M3 | Mac (Xcode 26) |
| `claude/macos-12-monterey` | macOS 12 port | Mac (Xcode 26, 12.0 deployment target); run on macOS 12 if available |
| `claude/kind-hamilton-qhhtfn` | Linux GTK port | Linux, or Docker Desktop on the Mac |

## 1. One-time setup (Mac)
```bash
sudo xcode-select -s /Applications/Xcode.app      # Xcode 26
brew install gh && gh auth login                   # for the PR at the end
# optional for the Linux branch: install and start Docker Desktop
git clone https://github.com/Mifemo/U-Editor.git ~/Developer/U-Editor   # if not cloned yet
cd ~/Developer/U-Editor && git fetch origin && git checkout claude/intelligent-edison-vuvfey && git pull
./Scripts/test-all-branches.sh                     # creates the worktrees, builds, tests, PASS/FAIL table
```
Worktrees: the repo itself (or `~/Developer/U-Editor-macos26`), `~/Developer/U-Editor-monterey`,
`~/Developer/U-Editor-linux`. Logs: `~/Developer/U-Editor-logs/`.

**Antigravity:** open the worktree of the task as workspace (one window per branch). It loads GEMINI.md →
AGENTS.md and `.agent/rules/` automatically. Model: Gemini Pro for fixing code, Flash only for docs. Allow terminal
commands for `swift`, `git`, `gh`, `bash Scripts/*`, `python3 Scripts/*`, `docker`.

## 2. Fix loop (every VERIFY task)
1. `swift build 2>&1 | grep -E "error:" | head -40` → fix the errors of the **first file**, rebuild, repeat.
2. Then `swift test 2>&1 | grep -E "error|failed" | head -40` → fix, repeat.
3. Rules:
   - Smallest fix that keeps the feature. Grep the definition of every symbol you touch.
   - Never delete, skip or weaken a test to get green — unless the test itself is wrong; then say why in the commit.
   - No new dependencies. Keep Apple HIG (Monterey: via `DesignSystem/CompatibilityViews.swift`; Linux: GNOME HIG).
   - Generated files: run the script (`Scripts/gen-packs.sh`, `Scripts/gen-keymaps.sh`, `python3 Scripts/gen-ts-queries.py`), never edit by hand.
   - After each green step: `git commit -am "Fix <area>: <what> [skip ci]" && git push`.
4. When done: set the task row in docs/STATUS.md (on `claude/intelligent-edison-vuvfey`) to `verified`, commit `[skip ci]`, push.
5. Limit reached: commit + push what you have, write the next error to the STATUS note; another tool continues.

## 3. Order
| # | Task | Card | Workspace |
|---|---|---|---|
| 1 | VERIFY-A → B → C → D (macOS 26, one loop until build + tests are green) | docs/tasks/VERIFY-A…D.md | repo / `U-Editor-macos26` |
| 2 | VERIFY-MONTEREY | docs/tasks/VERIFY-MONTEREY.md | `U-Editor-monterey` |
| 3 | VERIFY-LINUX | docs/tasks/VERIFY-LINUX.md | `U-Editor-linux` |
| 4 | MANUAL-CHECK (you click through the app) | docs/tasks/MANUAL-CHECK.md | macOS 26 app |
| 5 | MERGE | below | — |

## 4. Prompts for agy (paste one per session)
**macOS 26:**
```
Read AGENTS.md and docs/TEST-PLAN.md. I run you locally on my Mac (macOS 26, Xcode 26).
Do VERIFY-A, then VERIFY-B, VERIFY-C, VERIFY-D (docs/tasks/) in this workspace (branch claude/intelligent-edison-vuvfey):
follow the fix loop in docs/TEST-PLAN.md §2 until `swift build` and `swift test` pass. Commit "[skip ci]" and push after
each green step, update docs/STATUS.md, report ≤5 lines + User action.
```
**Monterey:**
```
Read AGENTS.md, docs/TEST-PLAN.md and docs/tasks/VERIFY-MONTEREY.md. Workspace = branch claude/macos-12-monterey on my
Mac. Follow the fix loop until `swift build` and `swift test` pass; no macOS 13+ API without a Compat fallback, keep TCA 1.9.
Commit "[skip ci]", push to claude/macos-12-monterey. Report ≤5 lines + User action.
```
**Linux (Docker on the Mac):**
```
Read AGENTS.md, docs/TEST-PLAN.md and docs/tasks/VERIFY-LINUX.md. Workspace = branch claude/kind-hamilton-qhhtfn.
Build and test with the Docker command from the card, follow the fix loop until green. GTK on the main thread, ue_as_* casts,
GNOME HIG. Commit "[skip ci]", push to claude/kind-hamilton-qhhtfn. Report ≤5 lines + User action.
```

## 5. Merge (you)
When the macOS 26 build/tests are green and MANUAL-CHECK is acceptable:
```bash
gh pr ready 13
gh pr merge 13 --merge --subject "Merge IDE milestone work (M1–M3) [skip ci]"
```
Monterey and Linux have no PR — their fixes are pushed to their branches directly.
