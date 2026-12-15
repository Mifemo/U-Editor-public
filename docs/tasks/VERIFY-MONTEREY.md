# VERIFY-MONTEREY — Build and test the macOS 12 branch

Tags: needs-mac tier:strong   Deps: VERIFY-D   Branch: claude/macos-12-monterey

## Scope
Any file on claude/macos-12-monterey (worktree `U-Editor-monterey`). Rules: MACOS12.md, MACOS12_PORT_STATUS.md.

## Do
- Fix loop from docs/TEST-PLAN.md §2: `swift build`, then `swift test`.
- Availability errors (API newer than macOS 12): route through DesignSystem/CompatibilityViews.swift or add
  `if #available` fallbacks; never raise the deployment target. Keep TCA pinned to 1.9.
- Optional: `U_EDITOR_ARCH=x86_64 ./Scripts/build-macos-app.sh` (Intel app bundle) and launch it on a macOS 12 Mac.
- Update MACOS12_PORT_STATUS.md with what was fixed.

## Done when
`swift build` and `swift test` pass on Xcode 26; pushed to claude/macos-12-monterey; STATUS row → verified.
