# P3V — Validate the 134 language packs

Tags: any-env tier:cheap   Deps: P3   Branch: claude/intelligent-edison-vuvfey

## Scope
- Targets/LanguageKit/Packs/*.json, Targets/LanguageKit/Sources/Packs.generated.swift (regenerated only)

## Do
- Loop: `Scripts/gen-packs.sh` → fix the reported error → repeat until it succeeds. Known first error: plain-tex alias `tex` used by latex (drop it from plain-tex).
- Known issues: r.json lists "r" and "R" (dedupe if the script rejects it); assembly.json lists "s" twice; rmd/qmd are strong in markdown.json but rmarkdown/quarto expect them (move rmd→rmarkdown, qmd→quarto as strong, remove from markdown).
- Every JSON key must exist in Targets/LanguageKit/Sources/LanguagePack.swift (unknown keys are silently ignored = bug). Check with: `python3 -c "import json,glob;print(sorted({k for f in glob.glob('Targets/LanguageKit/Packs/*.json') for k in json.load(open(f))}))"`.
- Spot-check 10 packs for wrong tool names/args; fix only clear errors.

## Done when
- `Scripts/gen-packs.sh` succeeds, then `Scripts/gen-packs.sh --check` passes; Packs.generated.swift regenerated.

## Verify
- needs-mac follow-up in VERIFY-A: `swift test --filter LanguageKitTests`.
