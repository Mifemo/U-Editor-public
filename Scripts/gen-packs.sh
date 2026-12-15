#!/usr/bin/env bash
# Validates the language packs in Targets/LanguageKit/Packs/*.json and embeds them into
# Targets/LanguageKit/Sources/Packs.generated.swift (a raw string literal per pack, sorted by file name).
#
#   Scripts/gen-packs.sh           validate and (re)generate
#   Scripts/gen-packs.sh --check   validate; fail when the generated file is out of date (writes nothing)
#
# Needs bash and python3 only (both ship with macOS and every Linux distribution).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKS_DIR="$ROOT/Targets/LanguageKit/Packs"
OUTPUT="$ROOT/Targets/LanguageKit/Sources/Packs.generated.swift"
MODE="generate"
if [ "${1:-}" = "--check" ]; then MODE="check"; fi

command -v python3 >/dev/null 2>&1 || { echo "gen-packs: python3 not found" >&2; exit 1; }

python3 - "$PACKS_DIR" "$OUTPUT" "$MODE" <<'PYEOF'
import json, os, re, sys

packs_dir, output, mode = sys.argv[1], sys.argv[2], sys.argv[3]
errors, warnings = [], []

KNOWN_KEYS = {
    "id", "name", "aliases", "extensions", "filenames", "weakExtensions", "contentHints", "pathPatterns", "shebangs", "comment", "brackets", "treeSitter", "lexer",
    "lsp", "dap", "format", "lint", "fix", "run", "build", "test", "repl", "inspector", "docs", "snippets", "columns",
}
STRING_LISTS = ("aliases", "extensions", "filenames", "weakExtensions", "contentHints", "pathPatterns", "shebangs")
STRING_OR_NULL = ("treeSitter", "run", "build", "test", "inspector", "docs", "snippets")
ID_PATTERN = re.compile(r"^[a-z0-9][a-z0-9._+-]*$")
GROUP_PATTERN = re.compile(r"\(\?<(?![=!])")

def icu_to_python(pattern):
    # Python spells named groups (?P<name>...); the app uses ICU's (?<name>...).
    return GROUP_PATTERN.sub("(?P<", pattern)

def is_str_list(value):
    return isinstance(value, list) and all(isinstance(x, str) for x in value)

def check_tool(pack_id, key, tool, errors):
    if tool is None:
        return
    if not isinstance(tool, dict) or not isinstance(tool.get("cmd"), str) or not tool["cmd"]:
        errors.append(f"{pack_id}: '{key}' needs a non-empty string 'cmd'")
        return
    if "args" in tool and not is_str_list(tool["args"]):
        errors.append(f"{pack_id}: '{key}.args' must be a list of strings")
    install = tool.get("install")
    if install is not None and not (isinstance(install, dict) and all(isinstance(v, str) for v in install.values())):
        errors.append(f"{pack_id}: '{key}.install' must be an object of strings (mac, linux)")

files = sorted(f for f in os.listdir(packs_dir) if f.endswith(".json")) if os.path.isdir(packs_dir) else []
if not files:
    errors.append(f"no packs found in {packs_dir}")

seen_ids, seen_ext, seen_alias = {}, {}, {}
texts = []
for name in files:
    path = os.path.join(packs_dir, name)
    with open(path, encoding="utf-8") as handle:
        text = handle.read().replace("\r\n", "\n").strip("\n")
    try:
        pack = json.loads(text)
    except ValueError as error:
        errors.append(f"{name}: invalid JSON: {error}")
        continue
    if not isinstance(pack, dict):
        errors.append(f"{name}: top level must be an object")
        continue
    pack_id = pack.get("id")
    if not isinstance(pack_id, str) or not ID_PATTERN.match(pack_id):
        errors.append(f"{name}: 'id' must be a lowercase string like 'swift' or 'c++'")
        continue
    if name != pack_id + ".json":
        errors.append(f"{name}: file name must be '{pack_id}.json'")
    if not isinstance(pack.get("name"), str) or not pack["name"]:
        errors.append(f"{name}: 'name' must be a non-empty string")
    if "extensions" not in pack or not is_str_list(pack["extensions"]):
        errors.append(f"{name}: 'extensions' is required and must be a list of strings")
    for key in pack:
        if key not in KNOWN_KEYS:
            warnings.append(f"{name}: unknown key '{key}' (ignored by the app)")
    for key in STRING_LISTS:
        if key in pack and not is_str_list(pack[key]):
            errors.append(f"{name}: '{key}' must be a list of strings")
    for key in STRING_OR_NULL:
        if pack.get(key) is not None and not isinstance(pack[key], str):
            errors.append(f"{name}: '{key}' must be a string or null")
    if pack_id in seen_ids:
        errors.append(f"{name}: duplicate id '{pack_id}' (also in {seen_ids[pack_id]})")
    seen_ids[pack_id] = name

    # Strong extensions ("extensions") are unique across packs, ignoring case and a leading dot. Repeats inside one
    # pack are harmless. Other packs may share an extension only weakly ("weakExtensions", settled by contentHints).
    own = set()
    for ext in pack.get("extensions", []) if is_str_list(pack.get("extensions")) else []:
        key = ext.lstrip(".").lower()
        if not key:
            errors.append(f"{name}: empty extension")
        elif key not in own:
            own.add(key)
            if key in seen_ext:
                errors.append(f"{name}: extension '{key}' already used by '{seen_ext[key]}' "
                              f"(only one pack may list it in 'extensions'; others use 'weakExtensions')")
            else:
                seen_ext[key] = pack_id
    for ext in pack.get("weakExtensions", []) if is_str_list(pack.get("weakExtensions")) else []:
        key = ext.lstrip(".").lower()
        if not key:
            errors.append(f"{name}: empty weak extension")
        elif key in own:
            errors.append(f"{name}: extension '{key}' is listed in both 'extensions' and 'weakExtensions'")
    for hint in pack.get("contentHints", []) if is_str_list(pack.get("contentHints")) else []:
        if not hint.strip():
            errors.append(f"{name}: empty contentHints entry")
            continue
        try:
            re.compile(icu_to_python(hint))
        except re.error as error:
            errors.append(f"{name}: contentHints entry {hint!r} does not compile: {error}")
    for glob in pack.get("pathPatterns", []) if is_str_list(pack.get("pathPatterns")) else []:
        if not glob.strip():
            errors.append(f"{name}: empty pathPatterns entry")
    for alias in pack.get("aliases", []) if is_str_list(pack.get("aliases")) else []:
        key = alias.lower()
        if key in seen_alias and seen_alias[key] != pack_id:
            errors.append(f"{name}: alias '{alias}' already used by '{seen_alias[key]}'")
        seen_alias[key] = pack_id

    lexer = pack.get("lexer")
    if lexer is not None:
        if not isinstance(lexer, dict):
            errors.append(f"{name}: 'lexer' must be an object")
        else:
            for key in ("keywords", "types", "builtins", "constants", "strings"):
                if key in lexer and not is_str_list(lexer[key]):
                    errors.append(f"{name}: 'lexer.{key}' must be a list of strings")
    for key in ("lsp", "dap", "format", "lint", "fix"):
        check_tool(pack_id, key, pack.get(key), errors)
    lint = pack.get("lint")
    if isinstance(lint, dict) and lint.get("matcher") is not None:
        pattern = icu_to_python(str(lint["matcher"]))
        try:
            re.compile(pattern)
        except re.error as error:
            errors.append(f"{name}: lint.matcher does not compile: {error}")
    repl = pack.get("repl")
    if repl is not None and not (isinstance(repl, dict) and isinstance(repl.get("cmd"), str)):
        errors.append(f"{name}: 'repl' needs a string 'cmd'")
    texts.append((name, text))

for warning in warnings:
    print(f"gen-packs: warning: {warning}", file=sys.stderr)
if errors:
    for error in errors:
        print(f"gen-packs: error: {error}", file=sys.stderr)
    sys.exit(1)

def literal(text):
    # Use more '#' than any '"#...' or '\#...' run inside the text (e.g. CoffeeScript's "###" comments), so the
    # literal is unambiguous for the compiler and for tools that parse Swift.
    hashes = 3
    while ('"' + "#" * hashes) in text or ("\\" + "#" * hashes) in text:
        hashes += 1
    h = "#" * hashes
    return f'{h}"""\n{text}\n"""{h}'

lines = [
    "// Generated by Scripts/gen-packs.sh – do not edit.",
    "// Source of truth: Targets/LanguageKit/Packs/*.json",
    "",
    "/// The language packs embedded at build time, one JSON text per pack, sorted by file name.",
    "public enum EmbeddedPacks {",
    "    public static let all: [String] = [",
]
for name, text in texts:
    lines.append(f"        // {name}")
    lines.append(literal(text) + ",")
lines += ["    ]", "}", ""]
generated = "\n".join(lines)

current = None
if os.path.exists(output):
    with open(output, encoding="utf-8") as handle:
        current = handle.read()
if mode == "check":
    if current != generated:
        print("gen-packs: Packs.generated.swift is out of date; run Scripts/gen-packs.sh", file=sys.stderr)
        sys.exit(2)
    print(f"gen-packs: ok ({len(texts)} packs)")
elif current == generated:
    print(f"gen-packs: up to date ({len(texts)} packs)")
else:
    with open(output, "w", encoding="utf-8") as handle:
        handle.write(generated)
    print(f"gen-packs: wrote {os.path.relpath(output)} ({len(texts)} packs)")
PYEOF
