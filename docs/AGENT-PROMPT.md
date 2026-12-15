# Universal start prompt (paste into any agent: Claude Code, Antigravity, Copilot agent mode)

```
Read AGENTS.md first and follow it. Branch claude/intelligent-edison-vuvfey.
Take the first "todo" task in docs/STATUS.md whose deps are done and whose tags my environment meets
(I am running: <cloud | locally on my Mac | on Linux>). Claim it, do it per its card in docs/tasks/,
update docs/STATUS.md, commit "[skip ci]", push. Report ≤5 lines + what I must test on my Mac.
```

Variants:
- Specific task: replace the second sentence with `Do task <ID> from docs/STATUS.md.`
- Several tasks: append `Then continue with the next eligible task until <N> tasks are done or limits are near.`
- Claude Code only: append `Subagents: Sonnet/Haiku only.`

## Testing (Antigravity agy, Claude Code CLI, Copilot — locally)
Use the prompts in docs/TEST-PLAN.md §4 (one per branch). Order and rules: docs/TEST-PLAN.md.
