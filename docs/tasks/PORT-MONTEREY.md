# PORT-MONTEREY — Bring M1–M3 to the macOS 12 branch
Tags: any-env tier:strong (compile check needs-mac later)   Deps: F4   Branch: claude/macos-12-monterey
## Do
1. Work in a separate worktree: git worktree add /home/user/wt-monterey origin/claude/macos-12-monterey -B claude/macos-12-monterey.
2. git merge origin/claude/intelligent-edison-vuvfey (merge commit, message ends [skip ci]). Resolve conflicts keeping Monterey adaptations (Compat layer, TCA 1.9 pin, MACOS12*.md).
3. Scan all files changed by the merge for APIs newer than macOS 12 / TCA 1.9 (grep: Transferable, .draggable, .dropDestination, NavigationSplitView, .inspector, ContentUnavailableView, LabeledContent, Table(…) sortOrder on 12?, Regex literal, #Preview, @Observable, .onChange(of:initial:), glassEffect, Section(isExpanded:), Charts, AsyncAlgorithms, macOS 13+ String APIs). Route through DesignSystem/CompatibilityViews.swift or add availability fallbacks; TCA 1.21-only APIs → 1.9 equivalents.
4. Update MACOS12_PORT_STATUS.md (what was ported, known gaps). Commit [skip ci], push origin claude/macos-12-monterey.
## Done when
No macOS 13+ API used without a fallback (grep report in commit message).
