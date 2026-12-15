#!/usr/bin/env python3
"""Embeds the tree-sitter highlights queries of the grammars vendored with Scripts/vendor-grammar.sh.

Reads Targets/TreeSitter/CTreeSitter<Suffix>/queries/highlights.scm and writes
Targets/U-EditorCore/Sources/Highlighting/TreeSitterQueries+Vendored.generated.swift:

    extension TreeSitterQueries {
        static let vendoredLanguages: [String]
        static let vendoredHighlights: [String: String]   // grammar name -> query
    }

The grammar name is the lower-cased target suffix (CTreeSitterGo -> "go", CTreeSitterCMake -> "cmake"). Grammars
whose query is already embedded in TreeSitterQueries.swift (the first array of `TreeSitterQueries.languages`) are
skipped. Some upstream queries are adjusted (ADJUSTMENTS below; each one is listed in the generated file's header).

  Scripts/gen-ts-queries.py             write the generated file
  Scripts/gen-ts-queries.py --check     fail when the file is out of date (writes nothing)
  Scripts/gen-ts-queries.py --validate  also compile every grammar with `cc` and every adjusted query with
                                        py-tree-sitter (pip install tree-sitter); needs a C compiler

Also checks that Package.swift (`treeSitterGrammars` and the UEditorKit dependencies) lists exactly the vendored
directories. Needs python3 only (macOS and Linux).
"""
import argparse
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GRAMMARS_DIR = os.path.join(ROOT, "Targets", "TreeSitter")
HIGHLIGHTING_DIR = os.path.join(ROOT, "Targets", "U-EditorCore", "Sources", "Highlighting")
QUERIES_SWIFT = os.path.join(HIGHLIGHTING_DIR, "TreeSitterQueries.swift")
OUTPUT = os.path.join(HIGHLIGHTING_DIR, "TreeSitterQueries+Vendored.generated.swift")
PACKAGE_SWIFT = os.path.join(ROOT, "Package.swift")
RUNTIME_DIR = "CTreeSitter"  # the tree-sitter C runtime, not a grammar


class Adjustment:
    """Changes to an upstream query. `replace` pairs apply first (each `old` must occur exactly once), then
    `reverse` flips the order of the top-level patterns."""

    def __init__(self, why, replace=(), reverse=False):
        self.why = why
        self.replace = list(replace)
        self.reverse = reverse


ADJUSTMENTS = {
    "go": Adjustment(
        "the upstream query lists specific patterns before the generic `(identifier) @variable` / "
        "`(field_identifier) @property` (the order of tree-sitter's own highlighter, where the first pattern wins); "
        "the pattern order is reversed so that the specific captures win here.",
        reverse=True,
    ),
    "nix": Adjustment(
        "the upstream query ends with the generic `(identifier) @variable` (first pattern wins in tree-sitter's own "
        "highlighter); the pattern order is reversed so that the specific captures win here.",
        reverse=True,
    ),
    "ruby": Adjustment(
        "the pattern `((identifier) @function.method (#is-not? local))` is removed: without locals support it would "
        "color every identifier as a method call.",
        replace=[("((identifier) @function.method\n (#is-not? local))\n\n", "")],
    ),
    "toml": Adjustment(
        "`(pair (bare_key)) @property` captured the whole `key = value` pair; the capture now sits on the key.",
        replace=[("(pair\n  (bare_key)) @property", "(pair\n  (bare_key) @property)")],
    ),
}


# MARK: - Query text helpers

def split_top_level(query):
    """Splits `query` into its top-level patterns. Leading comments and blank lines stay with the following
    pattern; trailing captures (`@name`) and quantifiers stay with the preceding one. `"".join(result) == query`."""
    chunks = []
    current = ""
    has_body = False  # the current chunk already holds a group or string
    i, n = 0, len(query)
    while i < n:
        c = query[i]
        if c in " \t\r\n":
            current += c
            i += 1
        elif c == ";":
            j = query.find("\n", i)
            j = n if j < 0 else j
            if has_body:  # a comment after a pattern belongs to what follows
                chunks.append(current)
                current, has_body = "", False
            current += query[i:j]
            i = j
        elif c in "([":
            if has_body:
                # `has_body` is True: the previous pattern ended; split before this group (keeping the whitespace
                # run between them with the new chunk).
                stripped = current.rstrip(" \t\r\n")
                chunks.append(stripped)
                current, has_body = current[len(stripped):], False
            start = i
            depth = 0
            while i < n:
                ch = query[i]
                if ch == '"':
                    i += 1
                    while i < n and query[i] != '"':
                        i += 2 if query[i] == "\\" else 1
                    i += 1
                    continue
                if ch == ";":
                    j = query.find("\n", i)
                    i = n if j < 0 else j
                    continue
                if ch in "([":
                    depth += 1
                elif ch in ")]":
                    depth -= 1
                    if depth == 0:
                        i += 1
                        break
                i += 1
            if depth != 0:
                raise ValueError("unbalanced parentheses in query")
            current += query[start:i]
            has_body = True
        elif c == '"':
            if has_body:
                stripped = current.rstrip(" \t\r\n")
                chunks.append(stripped)
                current, has_body = current[len(stripped):], False
            start = i
            i += 1
            while i < n and query[i] != '"':
                i += 2 if query[i] == "\\" else 1
            i += 1
            current += query[start:i]
            has_body = True
        else:  # captures (@x), quantifiers (? * +), anonymous node names, ...
            start = i
            while i < n and query[i] not in " \t\r\n([;\"":
                i += 1
            current += query[start:i]
    if current:
        chunks.append(current)
    return chunks


def reverse_patterns(query):
    chunks = [chunk for chunk in split_top_level(query)]
    body = [chunk.strip("\n") for chunk in chunks if chunk.strip()]
    return "\n\n".join(reversed(body)) + "\n"


def adjust(name, text):
    adjustment = ADJUSTMENTS.get(name)
    text = text.replace("\r\n", "\n")
    if adjustment is None:
        return text
    for old, new in adjustment.replace:
        if text.count(old) != 1:
            raise ValueError(f"{name}: adjustment text occurs {text.count(old)} times (expected once): {old!r}")
        text = text.replace(old, new)
    if adjustment.reverse:
        if "".join(split_top_level(text)) != text:
            raise ValueError(f"{name}: pattern splitter did not round-trip")
        text = reverse_patterns(text)
    return text


def raw_literal(text):
    """A Swift raw multi-line string literal for `text`."""
    hashes = 1
    # A quote or backslash followed by that many `#` could end or escape the literal (Swift only needs `"""#`,
    # but a plain `"#` is avoided too so that every Swift parser agrees).
    while ('"' + "#" * hashes) in text or ("\\" + "#" * hashes) in text:
        hashes += 1
    mark = "#" * hashes
    body = text if text.endswith("\n") else text + "\n"
    return mark + '"""\n' + body + '"""' + mark


# MARK: - Project files

def embedded_languages():
    """Grammar names embedded in TreeSitterQueries.swift (the array literal before ` + vendoredLanguages`)."""
    with open(QUERIES_SWIFT, encoding="utf-8") as handle:
        for line in handle:
            match = re.search(r"static let languages: \[String\] = \[([^\]]*)\]", line)
            if match:
                return set(re.findall(r'"([^"]+)"', match.group(1)))
    raise ValueError("`static let languages: [String] = [...]` not found in TreeSitterQueries.swift")


def vendored_directories():
    """{suffix: path of highlights.scm or None} for every CTreeSitter<Suffix> directory."""
    result = {}
    for entry in sorted(os.listdir(GRAMMARS_DIR)):
        path = os.path.join(GRAMMARS_DIR, entry)
        if not (os.path.isdir(path) and entry.startswith("CTreeSitter")) or entry == RUNTIME_DIR:
            continue
        query = os.path.join(path, "queries", "highlights.scm")
        result[entry[len("CTreeSitter"):]] = query if os.path.isfile(query) else None
    return result


def check_package_swift(directories):
    """Errors when Package.swift does not list exactly the vendored directories."""
    with open(PACKAGE_SWIFT, encoding="utf-8") as handle:
        source = handle.read()
    errors = []
    block = re.search(r"let treeSitterGrammars[^=]*=\s*\[(.*?)\n\]", source, re.S)
    if not block:
        return ["treeSitterGrammars not found in Package.swift"]
    listed = dict((suffix, flag == "true") for suffix, flag in re.findall(r'\("([A-Za-z0-9]+)",\s*(true|false)\)', block.group(1)))
    for suffix in sorted(set(directories) - set(listed)):
        errors.append(f"CTreeSitter{suffix} is vendored but missing from treeSitterGrammars")
    for suffix in sorted(set(listed) - set(directories)):
        errors.append(f"treeSitterGrammars lists {suffix} but Targets/TreeSitter/CTreeSitter{suffix} does not exist")
    for suffix in sorted(set(listed) & set(directories)):
        if listed[suffix] != (directories[suffix] is not None):
            errors.append(f"{suffix}: hasQueries is {listed[suffix]} but queries/highlights.scm "
                          f"{'exists' if directories[suffix] else 'is missing'}")
    kit = re.search(r'name: "UEditorKit",\s*dependencies: \[(.*?)\n            \],', source, re.S)
    if not kit:
        errors.append("UEditorKit dependencies not found in Package.swift")
    else:
        deps = set(re.findall(r'"CTreeSitter([A-Za-z0-9]+)"', kit.group(1)))
        for suffix in sorted(set(directories) - deps):
            errors.append(f"UEditorKit does not depend on CTreeSitter{suffix}")
        for suffix in sorted(deps - set(directories)):
            errors.append(f"UEditorKit depends on CTreeSitter{suffix}, which is not vendored")
    return errors


def render(entries):
    """The generated Swift source for [(name, suffix, query text)] sorted by name."""
    out = []
    out.append("// GENERATED FILE - do not edit by hand.")
    out.append("// Generated by Scripts/gen-ts-queries.py from Targets/TreeSitter/CTreeSitter*/queries/highlights.scm.")
    out.append("// The grammars are vendored with Scripts/vendor-grammar.sh; the queries embedded in TreeSitterQueries.swift")
    out.append("// are not repeated here.")
    adjusted = [(name, ADJUSTMENTS[name]) for name, _, _ in entries if name in ADJUSTMENTS]
    if adjusted:
        out.append("//")
        out.append("// Adjustments to the upstream queries:")
        for name, adjustment in adjusted:
            words = adjustment.why.split()
            line = f"// - {name}:"
            for word in words:
                if len(line) + 1 + len(word) > 116:
                    out.append(line)
                    line = "//   " + word
                else:
                    line += " " + word
            out.append(line)
    out.append("")
    out.append("// swiftlint:disable file_length type_body_length line_length")
    out.append("")
    out.append("extension TreeSitterQueries {")
    out.append("    /// Grammar names that have a query in `vendoredHighlights`.")
    names = ", ".join(f'"{name}"' for name, _, _ in entries)
    out.append(f"    static let vendoredLanguages: [String] = [{names}]")
    out.append("")
    out.append("    /// The highlights query of every grammar vendored with Scripts/vendor-grammar.sh, keyed by grammar name.")
    out.append("    static let vendoredHighlights: [String: String] = [")
    for name, _, _ in entries:
        out.append(f'        "{name}": {name}VendoredHighlights,')
    out.append("    ]")
    for name, suffix, text in entries:
        out.append("")
        out.append(f"    // MARK: {name} (from CTreeSitter{suffix}/queries/highlights.scm)")
        out.append("")
        out.append(f"    private static let {name}VendoredHighlights: String = {raw_literal(text)}")
    out.append("}")
    return "\n".join(out) + "\n"


# MARK: - Validation with py-tree-sitter

def validate(entries):
    import ctypes
    import subprocess
    import tempfile
    import warnings
    try:
        from tree_sitter import Language, Query
    except ImportError:
        sys.exit("--validate needs py-tree-sitter: pip install tree-sitter")
    warnings.simplefilter("ignore")
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, suffix, text in entries:
            directory = os.path.join(GRAMMARS_DIR, "CTreeSitter" + suffix)
            sources = [os.path.join(directory, "parser.c")]
            scanner = os.path.join(directory, "scanner.c")
            if os.path.isfile(scanner):
                sources.append(scanner)
            library = os.path.join(tmp, f"lib{name}.so")
            compiled = subprocess.run(["cc", "-shared", "-fPIC", "-w", "-I", directory] + sources + ["-o", library],
                                      capture_output=True, text=True)
            if compiled.returncode != 0:
                print(f"FAIL {name}: C compile failed\n{compiled.stderr[:400]}")
                failures += 1
                continue
            include = os.path.join(directory, "include")
            header = os.path.join(include, os.listdir(include)[0])
            with open(os.path.join(header, os.listdir(header)[0]), encoding="utf-8") as handle:
                symbol = re.search(r"tree_sitter_\w+(?=\(void\))", handle.read()).group(0)
            function = getattr(ctypes.CDLL(library), symbol)
            function.restype = ctypes.c_void_p
            language = Language(function())
            try:
                try:
                    query = Query(language, text)
                except TypeError:  # py-tree-sitter before 0.23
                    query = language.query(text)
            except Exception as error:  # noqa: BLE001 - report whatever py-tree-sitter raises
                print(f"FAIL {name}: query does not compile: {error}")
                failures += 1
                continue
            print(f"ok   {name}: {query.pattern_count} patterns")
    if failures:
        sys.exit(f"{failures} grammar(s) failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="fail when the generated file is out of date")
    parser.add_argument("--validate", action="store_true", help="compile grammars and queries with py-tree-sitter")
    args = parser.parse_args()

    directories = vendored_directories()
    errors = check_package_swift(directories)
    skip = embedded_languages()
    entries = []
    for suffix, query_path in directories.items():
        name = suffix.lower()
        if name in skip or query_path is None:
            continue
        with open(query_path, encoding="utf-8") as handle:
            entries.append((name, suffix, adjust(name, handle.read())))
    entries.sort()
    for name in ADJUSTMENTS:
        if name not in {entry[0] for entry in entries}:
            errors.append(f"ADJUSTMENTS has an entry for {name}, which is not a vendored grammar with a query")
    if errors:
        for error in errors:
            print(f"gen-ts-queries: {error}", file=sys.stderr)
        sys.exit(1)

    rendered = render(entries)
    if args.validate:
        validate(entries)
    if args.check:
        current = open(OUTPUT, encoding="utf-8").read() if os.path.exists(OUTPUT) else ""
        if current != rendered:
            sys.exit("gen-ts-queries: TreeSitterQueries+Vendored.generated.swift is out of date "
                     "(run Scripts/gen-ts-queries.py)")
        print(f"up to date: {len(entries)} vendored queries")
        return
    with open(OUTPUT, "w", encoding="utf-8") as handle:
        handle.write(rendered)
    print(f"wrote {os.path.relpath(OUTPUT, ROOT)}: {len(entries)} queries ({', '.join(name for name, _, _ in entries)})")


if __name__ == "__main__":
    main()
