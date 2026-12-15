#!/usr/bin/env bash
# Vendors one tree-sitter grammar into Targets/TreeSitter/CTreeSitter<Suffix>/ (the layout SwiftPM and
# TreeSitterHighlighter expect, same as CTreeSitterPython):
#
#   parser.c, scanner.c            the generated parser and its external scanner (C only)
#   tree_sitter/{alloc,array,parser}.h   the headers parser.c / scanner.c include
#   include/tree-sitter-<name>/tree-sitter-<name>.h   declares `const TSLanguage *tree_sitter_<name>(void)`
#   queries/highlights.scm         excluded from the build; Scripts/gen-ts-queries.py embeds it
#
# Usage:
#   Scripts/vendor-grammar.sh <Suffix> <source> [--src DIR] [--queries FILE] [--symbol NAME] [--force]
#
#   <Suffix>   CamelCase target suffix: Go -> Targets/TreeSitter/CTreeSitterGo (grammar name "go")
#   <source>   npm:<package>[@version]     npm registry tarball (`npm pack --ignore-scripts`, nothing is run)
#              pypi:<name>[==version]      PyPI sdist (downloaded and unpacked, setup.py is never run)
#              dir:<path>                  an already unpacked package
#   --src DIR       directory holding parser.c, relative to the package root (default: src)
#   --queries FILE  highlights query, relative to the package root (default: queries/highlights.scm)
#   --symbol NAME   the tree_sitter_<name> constructor when parser.c defines several
#   --force         replace an existing CTreeSitter<Suffix> directory
#
# Refuses grammars with LANGUAGE_VERSION outside 13...15 (the runtime in Targets/TreeSitter/CTreeSitter is 0.25),
# with a parser.c bigger than MAX_PARSER_BYTES (default 15 MiB) or with a C++ scanner (the target is C only).
# Afterwards: add the suffix to `treeSitterGrammars` and to the UEditorKit dependencies in Package.swift, map the
# language ids in TreeSitterHighlighter.swift, then run Scripts/gen-ts-queries.py.
#
# Needs bash, tar, sed, python3 (PyPI lookup) and, for npm sources, npm. Works on macOS and Linux.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAX_PARSER_BYTES="${MAX_PARSER_BYTES:-15728640}"

die() { echo "vendor-grammar: $*" >&2; exit 1; }

[ $# -ge 2 ] || { sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
SUFFIX="$1"; SOURCE="$2"; shift 2
SRC_DIR="src"; QUERIES="queries/highlights.scm"; SYMBOL=""; FORCE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC_DIR="${2:?--src needs a value}"; shift 2 ;;
        --queries) QUERIES="${2:?--queries needs a value}"; shift 2 ;;
        --symbol) SYMBOL="${2:?--symbol needs a value}"; shift 2 ;;
        --force) FORCE=1; shift ;;
        *) die "unknown option $1" ;;
    esac
done
case "$SUFFIX" in
    [A-Z]*) ;;
    *) die "suffix must start with an upper-case letter (CamelCase), got '$SUFFIX'" ;;
esac
case "$SUFFIX" in
    *[!A-Za-z0-9]*) die "suffix may only contain letters and digits, got '$SUFFIX'" ;;
esac

DEST="$ROOT/Targets/TreeSitter/CTreeSitter$SUFFIX"
if [ -e "$DEST" ] && [ "$FORCE" -ne 1 ]; then die "$DEST exists (use --force to replace it)"; fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vendor-grammar.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# --- fetch ------------------------------------------------------------------------------------------------------
PKG_ROOT=""
case "$SOURCE" in
    npm:*)
        command -v npm >/dev/null 2>&1 || die "npm not found (needed for $SOURCE)"
        (cd "$WORK" && npm pack "${SOURCE#npm:}" --silent --ignore-scripts >pack.log 2>&1) \
            || { cat "$WORK/pack.log" >&2; die "npm pack ${SOURCE#npm:} failed"; }
        TARBALL="$(ls "$WORK"/*.tgz 2>/dev/null | head -n 1)"
        [ -n "$TARBALL" ] || die "npm pack produced no tarball"
        mkdir "$WORK/unpacked"
        tar xzf "$TARBALL" -C "$WORK/unpacked"
        PKG_ROOT="$WORK/unpacked/package"
        ;;
    pypi:*)
        command -v python3 >/dev/null 2>&1 || die "python3 not found (needed for $SOURCE)"
        SPEC="${SOURCE#pypi:}"
        NAME="${SPEC%%==*}"
        VERSION=""
        case "$SPEC" in *==*) VERSION="${SPEC#*==}" ;; esac
        URL="$(python3 - "$NAME" "$VERSION" <<'PYEOF'
import json, sys, urllib.request
name, version = sys.argv[1], sys.argv[2]
path = f"https://pypi.org/pypi/{name}/{version}/json" if version else f"https://pypi.org/pypi/{name}/json"
data = json.load(urllib.request.urlopen(path, timeout=60))
sdists = [u["url"] for u in data["urls"] if u["packagetype"] == "sdist"]
if not sdists:
    sys.exit("no sdist published for %s" % name)
print(sdists[0])
PYEOF
)" || die "PyPI lookup for $SPEC failed"
        mkdir "$WORK/unpacked"
        curl -fsSL -o "$WORK/sdist.tgz" "$URL" || die "download of $URL failed"
        tar xzf "$WORK/sdist.tgz" -C "$WORK/unpacked"
        PKG_ROOT="$(ls -d "$WORK"/unpacked/*/ | head -n 1)"
        PKG_ROOT="${PKG_ROOT%/}"
        ;;
    dir:*)
        PKG_ROOT="${SOURCE#dir:}"
        ;;
    *) die "source must start with npm:, pypi: or dir:" ;;
esac
[ -d "$PKG_ROOT" ] || die "package directory not found: $PKG_ROOT"
SRC="$PKG_ROOT/$SRC_DIR"
[ -f "$SRC/parser.c" ] || die "$SRC/parser.c not found (try --src)"

# --- validate ---------------------------------------------------------------------------------------------------
ABI="$(grep -E '^#define LANGUAGE_VERSION ' "$SRC/parser.c" | head -n 1 | awk '{print $3}')"
[ -n "$ABI" ] || die "no LANGUAGE_VERSION in parser.c"
if [ "$ABI" -lt 13 ] || [ "$ABI" -gt 15 ]; then die "LANGUAGE_VERSION $ABI is outside 13...15"; fi
SIZE="$(wc -c < "$SRC/parser.c" | tr -d ' ')"
if [ "$SIZE" -gt "$MAX_PARSER_BYTES" ]; then die "parser.c is $SIZE bytes (limit $MAX_PARSER_BYTES, MAX_PARSER_BYTES overrides)"; fi
if [ ! -f "$SRC/scanner.c" ] && { [ -f "$SRC/scanner.cc" ] || [ -f "$SRC/scanner.cpp" ]; }; then
    die "the grammar has a C++ scanner; the vendored targets are C only"
fi
if [ -z "$SYMBOL" ]; then
    SYMBOLS="$(grep -Eo 'const TSLanguage \*tree_sitter_[A-Za-z0-9_]+\(void\)' "$SRC/parser.c" | sed -E 's/.*\*(tree_sitter_[A-Za-z0-9_]+)\(void\)/\1/' | sort -u)"
    [ -n "$SYMBOLS" ] || die "no tree_sitter_<name>(void) constructor in parser.c"
    [ "$(echo "$SYMBOLS" | wc -l | tr -d ' ')" -eq 1 ] || die "several constructors ($(echo $SYMBOLS)); pick one with --symbol"
    SYMBOL="$SYMBOLS"
fi
case "$SYMBOL" in tree_sitter_*) ;; *) die "symbol must start with tree_sitter_" ;; esac
[ -f "$SRC/tree_sitter/parser.h" ] || die "$SRC/tree_sitter/parser.h not found"

# --- copy -------------------------------------------------------------------------------------------------------
# A query written by hand for a grammar whose package ships none (first line "; U-Editor: ...") survives a re-vendor.
HANDWRITTEN=""
if [ -f "$DEST/queries/highlights.scm" ] && head -n 1 "$DEST/queries/highlights.scm" | grep -q '^; U-Editor:'; then
    HANDWRITTEN="$WORK/handwritten-highlights.scm"
    cp "$DEST/queries/highlights.scm" "$HANDWRITTEN"
fi
rm -rf "$DEST"
mkdir -p "$DEST/tree_sitter" "$DEST/queries"
cp "$SRC/parser.c" "$DEST/parser.c"
[ -f "$SRC/scanner.c" ] && cp "$SRC/scanner.c" "$DEST/scanner.c"
for header in parser.h alloc.h array.h; do
    [ -f "$SRC/tree_sitter/$header" ] && cp "$SRC/tree_sitter/$header" "$DEST/tree_sitter/$header"
done
# Files the scanner includes next to it (unicode.h, YAML's schema.core.c, ...).
for extra in "$SRC"/*.h "$SRC"/schema.core.c; do
    [ -f "$extra" ] && cp "$extra" "$DEST/$(basename "$extra")"
done
# PHP: scanner.c includes ../../common/scanner.h; vendor it next to the scanner.
if [ -f "$DEST/scanner.c" ] && grep -q '#include "../../common/scanner.h"' "$DEST/scanner.c"; then
    COMMON="$PKG_ROOT/common/scanner.h"
    [ -f "$COMMON" ] || die "scanner.c includes ../../common/scanner.h but $COMMON is missing"
    cp "$COMMON" "$DEST/scanner.h"
    sed 's|#include "../../common/scanner.h"|#include "scanner.h"|' "$DEST/scanner.c" > "$DEST/scanner.c.tmp"
    mv "$DEST/scanner.c.tmp" "$DEST/scanner.c"
fi

NAME_PART="${SYMBOL#tree_sitter_}"
KEBAB="$(echo "$NAME_PART" | tr '_' '-')"
GUARD="TREE_SITTER_$(echo "$NAME_PART" | tr '[:lower:]' '[:upper:]')_H"
mkdir -p "$DEST/include/tree-sitter-$KEBAB"
cat > "$DEST/include/tree-sitter-$KEBAB/tree-sitter-$KEBAB.h" <<EOF
#ifndef $GUARD
#define $GUARD
typedef struct TSLanguage TSLanguage;
#ifdef __cplusplus
extern "C" {
#endif
const TSLanguage *$SYMBOL(void);
#ifdef __cplusplus
}
#endif
#endif
EOF

HAS_QUERIES="no"
if [ -f "$PKG_ROOT/$QUERIES" ]; then
    cp "$PKG_ROOT/$QUERIES" "$DEST/queries/highlights.scm"
    HAS_QUERIES="yes"
elif [ -n "$HANDWRITTEN" ]; then
    cp "$HANDWRITTEN" "$DEST/queries/highlights.scm"
    HAS_QUERIES="yes"
    echo "vendor-grammar: kept the hand-written highlights query (the package ships none)" >&2
else
    rmdir "$DEST/queries"
    echo "vendor-grammar: warning: $QUERIES not found; no highlighting for this grammar (hasQueries: false)" >&2
fi

# --- report -----------------------------------------------------------------------------------------------------
LICENSE_NAME="$(ls "$PKG_ROOT" 2>/dev/null | grep -iE '^licen[cs]e' | head -n 1 || true)"
echo "vendored CTreeSitter$SUFFIX: $SYMBOL, LANGUAGE_VERSION $ABI, parser.c $SIZE bytes," \
    "scanner $([ -f "$DEST/scanner.c" ] && echo yes || echo no), highlights $HAS_QUERIES"
[ -n "$LICENSE_NAME" ] && echo "  upstream license file: $LICENSE_NAME (check it before committing)"
echo "  Package.swift: add (\"$SUFFIX\", $([ "$HAS_QUERIES" = yes ] && echo true || echo false)) to treeSitterGrammars and \"CTreeSitter$SUFFIX\" to UEditorKit"
