# VERIFY-A — Compile and test P1–P3 on the Mac

Tags: needs-mac tier:strong   Deps: P3V   Branch: claude/intelligent-edison-vuvfey

## Scope
- Any file touched by P1 (a0a5f54), P2 (c7026b1), P3/P3V — fix compile errors there only.

## Do
- `swift build 2>&1 | grep -E "error|warning: .*(Sendable|isolat)" | head -50` → fix → repeat until clean.
- `swift test --filter "LanguageKitTests|TabReorderTests|RunPlanTests|EditorHelpersTests|TestDiscoveryTests"` → fix.
- Then full `swift test`; fix regressions caused by P1–P3 only.
- Manual: drag tab within a window and into a second window; Window ▸ Move Tab Left/Right; VoiceOver Move Left/Right; open .py/.R/.css/.html → language server starts or shows an install hint.

## Done when
- Build clean, tests green, manual checks noted in STATUS (rows P1–P3 → verified).
