import Foundation
import XCTest
@testable import UEditorKit

final class TreeSitterHighlighterTests: XCTestCase {
    private let highlighter = TreeSitterHighlighter.shared

    /// One sample per grammar (app language id, text).
    private let samples: [(languageId: String, text: String)] = [
        ("bash", "#!/bin/bash\nif [ -n \"$x\" ]; then echo \"hi\"; fi\n"),
        ("c", "#include <stdio.h>\nint main(void) { return 0; } // c\n"),
        ("cpp", "#include <vector>\nnamespace n { class A { public: int f() const { return 1; } }; }\n"),
        ("csharp", "using System;\nclass A { static void Main() { Console.WriteLine(\"hi\"); } }\n"),
        ("css", "body { color: #fff; margin: 0 auto; }\n"),
        ("fortran", "program hello\n  print *, \"Hello\"\nend program hello\n"),
        ("html", "<!DOCTYPE html>\n<p class=\"x\">Hi</p>\n"),
        ("java", "public class A { public static void main(String[] args) { System.out.println(\"hi\"); } }\n"),
        ("javascript", "const x = require(\"y\"); function f(a) { return a + 1; }\n"),
        ("json", "{\"key\": \"value\", \"n\": 1}\n"),
        ("objc", "#import <Foundation/Foundation.h>\n@interface A : NSObject\n- (void)run;\n@end\n"),
        ("pascal", "program Hello;\nbegin\n  writeln('Hello');\nend.\n"),
        ("python", "def f(): pass\n"),
        ("rust", "fn main() { let x = 1; println!(\"{}\", x); }\n"),
        ("swift", "let x = \"hi\" // c\n"),
        ("typescript", "let x: number = 1;\ninterface A { b: string }\n"),
        ("tsx", "const a = <div className=\"x\">hi</div>;\n"),
        ("cmake", "cmake_minimum_required(VERSION 3.10)\nproject(Foo)\nif(WIN32)\n  add_executable(foo main.c)\nendif()\n"),
        ("dart", "import 'dart:io';\nclass A { final int x = 1; void f() { print(\"hi\"); } }\n"),
        ("elixir", "defmodule A do\n  def f(x), do: x + 1\nend\n"),
        ("go", "package main\n\nimport \"fmt\"\n\nfunc main() { fmt.Println(\"hi\") }\n"),
        ("graphql", "query Q($id: ID!) { user(id: $id) { name } }\ntype T { a: Int! }\n"),
        ("hcl", "resource \"aws_instance\" \"web\" {\n  ami = \"abc\"\n  count = 1\n}\n"),
        ("lua", "local function f(x) return x + 1 end\nprint(\"hi\", f(2))\n"),
        ("make", "CC = gcc\nall: main.o\n\t$(CC) -o main main.o\n.PHONY: all\n"),
        ("matlab", "function y = f(x)\n  y = x + 1;\nend\n"),
        ("nix", "{ pkgs ? import <nixpkgs> {} }:\nlet x = 1; in pkgs.mkShell { name = \"hi\"; }\n"),
        ("php", "<?php\nclass B { public function f(int $x): string { return \"a\"; } }\n"),
        ("r", "f <- function(x) { if (x > 1) TRUE else NULL }\nprint(\"hi\")\n"),
        ("ruby", "class Foo < Bar\n  def hi(x)\n    puts \"hi\" if x > 1\n  end\nend\n"),
        ("toml", "[table]\nkey = \"value\"\nn = 1\nb = true\n"),
        ("yaml", "key: value\nlist:\n  - a\n  - 1\n  - true\n"),
        ("zig", "const std = @import(\"std\");\npub fn main() void {\n    std.debug.print(\"hi\", .{});\n}\n"),
    ]

    // MARK: - Helpers

    /// The token that ends up on `location` when the spans are applied in order (later spans override earlier ones).
    private func token(at location: Int, in spans: [HighlightSpan]) -> HighlightToken? {
        var result: HighlightToken?
        for span in spans where NSLocationInRange(location, span.range) {
            result = span.token
        }
        return result
    }

    /// Asserts that every UTF-16 unit of the first occurrence of `substring` ends up as `expected`.
    private func assertToken(_ expected: HighlightToken, for substring: String, in text: String, spans: [HighlightSpan],
                             file: StaticString = #filePath, line: UInt = #line) {
        let range = (text as NSString).range(of: substring)
        XCTAssertNotEqual(range.location, NSNotFound, "\(substring) not in text", file: file, line: line)
        guard range.location != NSNotFound else { return }
        for location in range.location..<NSMaxRange(range) {
            XCTAssertEqual(token(at: location, in: spans), expected,
                           "token at \(location) of \(substring)", file: file, line: line)
        }
    }

    // MARK: - Every grammar

    /// The most important test: every embedded highlights query compiles against its grammar, the grammar loads
    /// (ABI compatible with the runtime), and parsing + querying produce spans.
    func testEveryGrammarQueryCompilesAndHighlights() {
        let covered = Set(samples.compactMap { TreeSitterHighlighter.languageName(for: $0.languageId) })
        XCTAssertEqual(covered, Set(TreeSitterQueries.languages), "every grammar needs a sample")
        for sample in samples {
            XCTAssertNotNil(TreeSitterQueries.highlights(for: sample.languageId), sample.languageId)
            let spans = highlighter.spans(for: sample.text, languageId: sample.languageId)
            XCTAssertNotNil(spans, "tree-sitter failed for \(sample.languageId)")
            XCTAssertFalse(spans?.isEmpty ?? true, "no spans for \(sample.languageId)")
            let length = (sample.text as NSString).length
            for span in spans ?? [] {
                XCTAssertGreaterThan(span.range.length, 0, sample.languageId)
                XCTAssertLessThanOrEqual(NSMaxRange(span.range), length, sample.languageId)
            }
        }
    }

    func testEmptyTextGivesNoSpans() {
        XCTAssertEqual(highlighter.spans(for: "", languageId: "swift"), [])
    }

    // MARK: - Content

    func testSwiftKeywordStringComment() throws {
        let text = "let x = \"hi\" // c"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "swift"))
        assertToken(.keyword, for: "let", in: text, spans: spans)
        assertToken(.string, for: "\"hi\"", in: text, spans: spans)
        assertToken(.comment, for: "// c", in: text, spans: spans)
        XCTAssertTrue(spans.contains(HighlightSpan(NSRange(location: 0, length: 3), .keyword)))
    }

    func testJSONKeysAndStrings() throws {
        let text = "{\"key\": \"value\", \"n\": 1, \"b\": true}"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "json"))
        assertToken(.property, for: "\"key\"", in: text, spans: spans)
        assertToken(.string, for: "\"value\"", in: text, spans: spans)
        assertToken(.number, for: "1", in: text, spans: spans)
        assertToken(.builtin, for: "true", in: text, spans: spans)
    }

    func testPythonKeywordsAndPredicates() throws {
        let text = "def f(): pass\nMAX_SIZE = 1\nprint(x)\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "py"))
        assertToken(.keyword, for: "def", in: text, spans: spans)
        assertToken(.keyword, for: "pass", in: text, spans: spans)
        // `#match? @constant "^[A-Z][A-Z_]*$"` holds for MAX_SIZE ...
        assertToken(.constant, for: "MAX_SIZE", in: text, spans: spans)
        // ... and `#match? @function.builtin "^(abs|...|print|...)$"` for print.
        assertToken(.function, for: "print", in: text, spans: spans)
        // `x` fails the constant/constructor predicates and stays a variable.
        let xLocation = (text as NSString).range(of: "(x)").location + 1
        XCTAssertEqual(token(at: xLocation, in: spans), .variable)
    }

    func testJavaScriptEqPredicate() throws {
        let text = "const x = require(\"y\");"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "js"))
        assertToken(.keyword, for: "const", in: text, spans: spans)
        assertToken(.function, for: "require", in: text, spans: spans)
        assertToken(.string, for: "\"y\"", in: text, spans: spans)
    }

    func testInnermostCaptureWins() throws {
        let text = "fn main() { let s = \"a\\n\"; }"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "rust"))
        assertToken(.keyword, for: "fn", in: text, spans: spans)
        assertToken(.escape, for: "\\n", in: text, spans: spans)
        assertToken(.string, for: "\"a", in: text, spans: spans)
    }

    func testCDefineAndConstant() throws {
        let text = "int main(void) {\n#define MAX 10\n  return MAX;\n}\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "c"))
        assertToken(.type, for: "int", in: text, spans: spans)
        assertToken(.function, for: "main", in: text, spans: spans)
        assertToken(.keyword, for: "return", in: text, spans: spans)
        assertToken(.constant, for: "MAX", in: text, spans: spans)
    }

    func testNonASCIIRangesAreUTF16() throws {
        let text = "let ü = \"äö\" // é"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "swift"))
        let commentRange = (text as NSString).range(of: "// é")
        XCTAssertTrue(spans.contains { $0.token == .comment && $0.range == commentRange }, "\(spans)")
        assertToken(.string, for: "\"äö\"", in: text, spans: spans)

        let emoji = "let s = \"😀\" /* x */ // é"
        let emojiSpans = try XCTUnwrap(highlighter.spans(for: emoji, languageId: "swift"))
        let block = (emoji as NSString).range(of: "/* x */")
        let line = (emoji as NSString).range(of: "// é")
        XCTAssertTrue(emojiSpans.contains { $0.token == .comment && $0.range == block }, "\(emojiSpans)")
        XCTAssertTrue(emojiSpans.contains { $0.token == .comment && $0.range == line }, "\(emojiSpans)")
        assertToken(.string, for: "\"😀\"", in: emoji, spans: emojiSpans)
    }

    func testSpansAreOrderedOuterFirst() throws {
        let text = "fn main() { let s = \"a\\n\"; println!(\"{}\", s); }"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "rust"))
        for (previous, next) in zip(spans, spans.dropFirst()) {
            XCTAssertLessThanOrEqual(previous.range.location, next.range.location)
            if previous.range.location == next.range.location {
                XCTAssertGreaterThanOrEqual(previous.range.length, next.range.length)
            }
        }
    }

    // MARK: - Vendored grammars (Scripts/vendor-grammar.sh)

    func testGoFunctionsAndMethods() throws {
        let text = "package p\n\nfunc main() {\n\tfmt.Println(\"hi\")\n}\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "go"))
        assertToken(.keyword, for: "package", in: text, spans: spans)
        assertToken(.keyword, for: "func", in: text, spans: spans)
        // Scripts/gen-ts-queries.py reverses the upstream order (generic identifiers first), so the specific
        // captures win: `main` is not overridden by `(identifier) @variable`, `Println` not by `@property`.
        assertToken(.function, for: "main", in: text, spans: spans)
        assertToken(.function, for: "Println", in: text, spans: spans)
        assertToken(.string, for: "\"hi\"", in: text, spans: spans)
    }

    func testRubyBareIdentifiersAreNotMethodCalls() throws {
        let text = "def greet(name)\n  puts name\nend\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "rb"))
        assertToken(.keyword, for: "def", in: text, spans: spans)
        assertToken(.function, for: "greet", in: text, spans: spans)
        assertToken(.function, for: "puts", in: text, spans: spans)
        // The upstream `((identifier) @function.method (#is-not? local))` is removed: a variable stays a variable.
        let argument = (text as NSString).range(of: "puts name").location + 5
        XCTAssertEqual(token(at: argument, in: spans), .variable)
    }

    func testYAMLKeysAndScalars() throws {
        let text = "name: demo\ncount: 3\nok: true\n# c\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "yml"))
        assertToken(.property, for: "name", in: text, spans: spans)
        assertToken(.string, for: "demo", in: text, spans: spans)
        assertToken(.number, for: "3", in: text, spans: spans)
        assertToken(.constant, for: "true", in: text, spans: spans)
        assertToken(.comment, for: "# c", in: text, spans: spans)
    }

    func testTOMLKeysAreProperties() throws {
        let text = "title = \"x\"\n[owner]\nname = 1\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "toml"))
        // Upstream captured the whole `key = value` pair as @property; the key itself is the property now.
        assertToken(.property, for: "title", in: text, spans: spans)
        assertToken(.string, for: "\"x\"", in: text, spans: spans)
        assertToken(.type, for: "owner", in: text, spans: spans)
        assertToken(.number, for: "1", in: text, spans: spans)
    }

    func testTerraformUsesTheHCLQuery() throws {
        let text = "resource \"aws_instance\" \"web\" {\n  ami = \"abc\"\n  count = var.n\n}\n"
        let spans = try XCTUnwrap(highlighter.spans(for: text, languageId: "terraform"))
        assertToken(.keyword, for: "resource", in: text, spans: spans)
        assertToken(.property, for: "ami", in: text, spans: spans)
        assertToken(.string, for: "\"abc\"", in: text, spans: spans)
        assertToken(.builtin, for: "var", in: text, spans: spans)
    }

    func testVendoredQueriesAreEmbedded() {
        XCTAssertFalse(TreeSitterQueries.vendoredLanguages.isEmpty)
        XCTAssertEqual(Set(TreeSitterQueries.vendoredHighlights.keys), Set(TreeSitterQueries.vendoredLanguages))
        for name in TreeSitterQueries.vendoredLanguages {
            XCTAssertFalse(TreeSitterQueries.vendoredHighlights[name]?.isEmpty ?? true, name)
            XCTAssertEqual(TreeSitterQueries.highlights(for: name), TreeSitterQueries.vendoredHighlights[name], name)
        }
    }

    // MARK: - Fallbacks

    func testUnsupportedLanguageReturnsNil() {
        XCTAssertNil(highlighter.spans(for: "IDENTIFICATION DIVISION.", languageId: "cobol"))
        XCTAssertNil(highlighter.spans(for: "let x = 1", languageId: nil))
        XCTAssertNil(highlighter.spans(for: "let x = 1", languageId: ""))
        XCTAssertNil(TreeSitterHighlighter.languageName(for: "markdown"))
    }

    func testHugeTextReturnsNil() {
        let huge = String(repeating: "a", count: TreeSitterHighlighter.maximumLength + 1)
        XCTAssertNil(highlighter.spans(for: huge, languageId: "swift"))
    }

    // MARK: - Mapping

    func testLanguageNames() {
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "Swift"), "swift")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "python"), "python")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "js"), "javascript")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "ts"), "typescript")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "tsx"), "tsx")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "c++"), "cpp")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "objective-c"), "objc")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "cs"), "csharp")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "rs"), "rust")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "shell"), "bash")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "zsh"), "bash")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "htm"), "html")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "f90"), "fortran")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "pas"), "pascal")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "json"), "json")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "css"), "css")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "java"), "java")
    }

    func testVendoredLanguageNames() {
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "golang"), "go")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "rb"), "ruby")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "phtml"), "php")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "R"), "r")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "exs"), "elixir")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "yml"), "yaml")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "github-actions"), "yaml")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "makefile"), "make")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "terraform"), "hcl")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "gql"), "graphql")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "cmake"), "cmake")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "toml"), "toml")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "zig"), "zig")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "lua"), "lua")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "nix"), "nix")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "matlab"), "matlab")
        XCTAssertEqual(TreeSitterHighlighter.languageName(for: "dart"), "dart")
    }

    func testCaptureNameMapping() {
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "keyword"), .keyword)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "keyword.function"), .keyword)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "conditional"), .keyword)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "include"), .keyword)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "string"), .string)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "string.special"), .string)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "string.escape"), .escape)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "string.regexp"), .regex)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "character"), .string)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "comment.documentation"), .comment)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "number"), .number)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "float"), .number)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "boolean"), .constant)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "function.method"), .function)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "function.builtin"), .function)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "method"), .function)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "constructor"), .type)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "type.builtin"), .type)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "namespace"), .type)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "module"), .type)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "constant"), .constant)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "constant.builtin"), .builtin)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "property"), .property)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "field"), .property)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "variable"), .variable)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "variable.parameter"), .variable)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "variable.builtin"), .builtin)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "attribute"), .attribute)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "tag"), .tag)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "label"), .label)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "operator"), .operator)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "punctuation.bracket"), .punctuation)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "escape"), .escape)
        XCTAssertEqual(TreeSitterHighlighter.token(forCapture: "preproc"), .preprocessor)
        XCTAssertNil(TreeSitterHighlighter.token(forCapture: "spell"))
        XCTAssertNil(TreeSitterHighlighter.token(forCapture: "embedded"))
        XCTAssertNil(TreeSitterHighlighter.token(forCapture: "none"))
        XCTAssertNil(TreeSitterHighlighter.token(forCapture: "_parent"))
        XCTAssertNil(TreeSitterHighlighter.token(forCapture: "something.unknown"))
    }

    func testLuaPatternConversion() throws {
        func matches(_ lua: String, _ text: String) throws -> Bool {
            let pattern = try XCTUnwrap(TreeSitterHighlighter.icuPattern(fromLuaPattern: lua), lua)
            let regex = try NSRegularExpression(pattern: pattern)
            return regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
        }
        XCTAssertTrue(try matches("^%u[%w_]*$", "Foo_1"))
        XCTAssertFalse(try matches("^%u[%w_]*$", "foo"))
        XCTAssertTrue(try matches("^%d+%.%d+$", "3.14"))
        XCTAssertFalse(try matches("^%d+%.%d+$", "3x14"))
        XCTAssertTrue(try matches("^a.-b$", "axxb"))
        XCTAssertTrue(try matches("^[^%s]+$", "abc"))
        XCTAssertFalse(try matches("^[^%s]+$", "a c"))
        XCTAssertTrue(try matches("^{|}$", "{|}"))
        XCTAssertNil(TreeSitterHighlighter.icuPattern(fromLuaPattern: "%b()"))
        XCTAssertNil(TreeSitterHighlighter.icuPattern(fromLuaPattern: "%f[%w]"))
        XCTAssertNil(TreeSitterHighlighter.icuPattern(fromLuaPattern: "[abc"))
    }

    // MARK: - Threads

    func testConcurrentCallsGiveTheSameResult() {
        let text = "def f(x):\n    return x + 1  # one\n"
        let expected = highlighter.spans(for: text, languageId: "python")
        XCTAssertNotNil(expected)
        let lock = NSLock()
        var results: [[HighlightSpan]?] = []
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            let language = index % 2 == 0 ? "python" : "swift"
            let source = language == "python" ? text : "let x = 1 // c\n"
            let spans = TreeSitterHighlighter.shared.spans(for: source, languageId: language)
            if language == "python" {
                lock.lock()
                results.append(spans)
                lock.unlock()
            } else {
                XCTAssertNotNil(spans)
            }
        }
        XCTAssertEqual(results.count, 8)
        for result in results {
            XCTAssertEqual(result, expected)
        }
    }
}
