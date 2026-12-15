import XCTest
@testable import UEditorKit

/// Wire-type decoding and pure logic of the "LSP depth" features (code actions, peek, hierarchies, semantic tokens,
/// code lens, bracket colors).
final class LSPDepthDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String, as type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private let editJSON = """
    {"changes":{"file:///tmp/a.swift":[{"range":{"start":{"line":0,"character":0},"end":{"line":0,"character":0}},"newText":"import Foundation\\n"}]}}
    """

    // MARK: Code actions

    func testCodeActionLiteralWithEdit() throws {
        let json = "[{\"title\":\"Add import\",\"kind\":\"quickfix\",\"isPreferred\":true,\"edit\":\(editJSON)}]"
        let action = try XCTUnwrap(try decode(json, as: CodeActionResponse.self).actions.first)
        XCTAssertEqual(action.title, "Add import")
        XCTAssertEqual(action.kind, "quickfix")
        XCTAssertTrue(action.isPreferred)
        XCTAssertEqual(action.edit?.changes["file:///tmp/a.swift"]?.count, 1)
        XCTAssertNil(action.command)
        XCTAssertNil(action.disabledReason)
        XCTAssertTrue(action.isReady)
        XCTAssertTrue(action.isQuickFix)
    }

    func testCodeActionWithDocumentChanges() throws {
        let json = """
        [{"title":"Move","kind":"refactor.rewrite","edit":{"documentChanges":[
          {"textDocument":{"uri":"file:///tmp/a.swift","version":1},
           "edits":[{"range":{"start":{"line":1,"character":0},"end":{"line":1,"character":2}},"newText":"x"}]}]}}]
        """
        let action = try XCTUnwrap(try decode(json, as: CodeActionResponse.self).actions.first)
        XCTAssertEqual(action.edit?.changes["file:///tmp/a.swift"]?.first?.newText, "x")
        XCTAssertFalse(action.isQuickFix)
    }

    func testBareCommandAndNestedCommand() throws {
        let bare = """
        [{"title":"Organize Imports","command":"pyright.organizeimports","arguments":["file:///tmp/a.py"]}]
        """
        let bareAction = try XCTUnwrap(try decode(bare, as: CodeActionResponse.self).actions.first)
        XCTAssertNil(bareAction.edit)
        XCTAssertEqual(bareAction.command?.command, "pyright.organizeimports")
        XCTAssertEqual(bareAction.command?.title, "Organize Imports")
        XCTAssertEqual(bareAction.command?.arguments?.count, 1)
        XCTAssertTrue(bareAction.isReady)

        let nested = """
        [{"title":"Fix","kind":"quickfix","command":{"title":"Fix it","command":"ts.fix","arguments":[1,"x"]}}]
        """
        let nestedAction = try XCTUnwrap(try decode(nested, as: CodeActionResponse.self).actions.first)
        XCTAssertEqual(nestedAction.command?.command, "ts.fix")
        XCTAssertEqual(nestedAction.command?.arguments?.count, 2)
    }

    func testResolvableAndDisabledAndEmptyActions() throws {
        let json = """
        [{"title":"Extract function","kind":"refactor.extract","data":{"id":7}},
         {"title":"Inline","kind":"refactor.inline","disabled":{"reason":"Not here"},"data":1},
         {"title":"Nothing"}]
        """
        let actions = try decode(json, as: CodeActionResponse.self).actions
        XCTAssertEqual(actions.map(\.title), ["Extract function", "Inline"])
        XCTAssertFalse(actions[0].isReady)
        XCTAssertNotNil(actions[0].raw)
        XCTAssertEqual(actions[1].disabledReason, "Not here")
        XCTAssertTrue(try decode("null", as: CodeActionResponse.self).actions.isEmpty)
    }

    func testCodeActionResolveResponse() throws {
        let json = "{\"title\":\"Extract\",\"kind\":\"refactor\",\"edit\":\(editJSON)}"
        XCTAssertNotNil(try decode(json, as: CodeActionResolveResponse.self).action?.edit)
        XCTAssertNil(try decode("null", as: CodeActionResolveResponse.self).action)
    }

    func testApplyEditParams() throws {
        let json = "{\"label\":\"Organize Imports\",\"edit\":\(editJSON)}"
        let params = try decode(json, as: ApplyEditParams.self)
        XCTAssertEqual(params.label, "Organize Imports")
        XCTAssertEqual(params.edit.edit?.changes.count, 1)
    }

    // MARK: Definition targets

    func testDefinitionLocationsAcceptAllForms() throws {
        let range = "{\"start\":{\"line\":3,\"character\":4},\"end\":{\"line\":3,\"character\":9}}"
        let single = "{\"uri\":\"file:///tmp/a.swift\",\"range\":\(range)}"
        XCTAssertEqual(try decode(single, as: DefinitionLocationsResponse.self).locations,
                       [LocationTarget(path: "/tmp/a.swift", line: 3, startCharacter: 4, endCharacter: 9)])
        XCTAssertEqual(try decode("[\(single),\(single)]", as: DefinitionLocationsResponse.self).locations.count, 2)

        let link = """
        [{"targetUri":"file:///tmp/b.swift","targetRange":{"start":{"line":0,"character":0},"end":{"line":9,"character":1}},
          "targetSelectionRange":{"start":{"line":2,"character":6},"end":{"line":2,"character":10}}}]
        """
        XCTAssertEqual(try decode(link, as: DefinitionLocationsResponse.self).locations,
                       [LocationTarget(path: "/tmp/b.swift", line: 2, startCharacter: 6, endCharacter: 10)])
        XCTAssertTrue(try decode("null", as: DefinitionLocationsResponse.self).locations.isEmpty)
        XCTAssertTrue(try decode("[]", as: DefinitionLocationsResponse.self).locations.isEmpty)
    }

    // MARK: Hierarchies

    private func itemJSON(_ name: String, line: Int = 3, character: Int = 5) -> String {
        """
        {"name":"\(name)","kind":12,"detail":"App","uri":"file:///tmp/a.swift",
         "range":{"start":{"line":\(line),"character":0},"end":{"line":\(line + 6),"character":1}},
         "selectionRange":{"start":{"line":\(line),"character":\(character)},"end":{"line":\(line),"character":\(character + 3)}},
         "data":{"k":1}}
        """
    }

    func testHierarchyItemsKeepTheRawItem() throws {
        let items = try decode("[\(itemJSON("run()"))]", as: HierarchyItemsResponse.self).items
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.name, "run()")
        XCTAssertEqual(item.detail, "App")
        XCTAssertEqual(item.kind, .function)
        XCTAssertEqual(item.path, "/tmp/a.swift")
        XCTAssertEqual(item.line, 3)
        XCTAssertEqual(item.character, 5)
        XCTAssertEqual(item.locationText, "a.swift:4")
        XCTAssertEqual(item.id, "file:///tmp/a.swift#3:5#run()")
        XCTAssertEqual(item.raw.member("data")?.member("k")?.intValue, 1)
        XCTAssertTrue(try decode("null", as: HierarchyItemsResponse.self).items.isEmpty)
        XCTAssertTrue(try decode("[{\"name\":\"no uri\"}]", as: HierarchyItemsResponse.self).items.isEmpty)
    }

    func testIncomingAndOutgoingCalls() throws {
        let incoming = "[{\"from\":\(itemJSON("caller")),\"fromRanges\":[]}]"
        XCTAssertEqual(try decode(incoming, as: HierarchyCallsResponse.self).items.map(\.name), ["caller"])
        let outgoing = "[{\"to\":\(itemJSON("callee")),\"fromRanges\":[]},{\"fromRanges\":[]}]"
        XCTAssertEqual(try decode(outgoing, as: HierarchyCallsResponse.self).items.map(\.name), ["callee"])
        XCTAssertTrue(try decode("null", as: HierarchyCallsResponse.self).items.isEmpty)
    }

    func testHierarchyKindMethods() {
        XCTAssertEqual(HierarchyKind.callers.prepareMethod, "textDocument/prepareCallHierarchy")
        XCTAssertEqual(HierarchyKind.callees.expandMethod, "callHierarchy/outgoingCalls")
        XCTAssertEqual(HierarchyKind.supertypes.prepareMethod, "textDocument/prepareTypeHierarchy")
        XCTAssertEqual(HierarchyKind.subtypes.expandMethod, "typeHierarchy/subtypes")
        XCTAssertEqual(HierarchyKind.callers.directions, [.callers, .callees])
        XCTAssertEqual(HierarchyKind.subtypes.directions, [.supertypes, .subtypes])
    }

    // MARK: Semantic tokens

    private let legend = SemanticTokensLegend(
        tokenTypes: ["namespace", "type", "class", "function", "variable", "keyword"], tokenModifiers: ["static"])

    func testSemanticTokensMapToSpans() {
        let text = "let x = foo(1)\nclass A {}\n"
        let data = [0, 0, 3, 5, 0,   0, 4, 1, 4, 0,   0, 4, 3, 3, 0,   1, 0, 5, 5, 0,   0, 6, 1, 2, 0]
        let spans = SemanticTokenMapper.spans(data: data, legend: legend, text: text)
        XCTAssertEqual(spans, [
            HighlightSpan(NSRange(location: 0, length: 3), .keyword),
            HighlightSpan(NSRange(location: 8, length: 3), .function),
            HighlightSpan(NSRange(location: 15, length: 5), .keyword),
            HighlightSpan(NSRange(location: 21, length: 1), .type),
        ])
    }

    func testSemanticTokensStayInsideTheirLine() {
        let spans = SemanticTokenMapper.spans(data: [0, 1, 10, 5, 0], legend: legend, text: "ab\ncd")
        XCTAssertEqual(spans, [HighlightSpan(NSRange(location: 1, length: 1), .keyword)])
        // Unknown type index, a line past the end and a short array are skipped.
        XCTAssertTrue(SemanticTokenMapper.spans(data: [0, 0, 2, 99, 0], legend: legend, text: "ab").isEmpty)
        XCTAssertTrue(SemanticTokenMapper.spans(data: [5, 0, 2, 5, 0], legend: legend, text: "ab").isEmpty)
        XCTAssertTrue(SemanticTokenMapper.spans(data: [0, 0, 2], legend: legend, text: "ab").isEmpty)
    }

    func testSemanticTokensResponseAndTypeMapping() throws {
        XCTAssertEqual(try decode("{\"resultId\":\"1\",\"data\":[0,0,3,5,0]}", as: SemanticTokensResponse.self).data.count, 5)
        XCTAssertTrue(try decode("null", as: SemanticTokensResponse.self).data.isEmpty)
        XCTAssertEqual(SemanticTokenMapper.token(forType: "struct"), .type)
        XCTAssertEqual(SemanticTokenMapper.token(forType: "method"), .function)
        XCTAssertEqual(SemanticTokenMapper.token(forType: "decorator"), .attribute)
        XCTAssertNil(SemanticTokenMapper.token(forType: "variable"))
        XCTAssertNil(SemanticTokenMapper.token(forType: "parameter"))
        XCTAssertEqual(SemanticTokenMapper.lineStartOffsets(of: "a\nbc\n"), [0, 2, 5])
    }

    // MARK: Server features

    func testServerFeaturesFromInitializeResult() throws {
        let json = """
        {"capabilities":{"callHierarchyProvider":true,"typeHierarchyProvider":{},
          "inlayHintProvider":{"resolveProvider":false},
          "codeLensProvider":{"resolveProvider":true},
          "codeActionProvider":{"codeActionKinds":["quickfix"],"resolveProvider":true},
          "semanticTokensProvider":{"legend":{"tokenTypes":["type","function"],"tokenModifiers":["static"]},
                                    "full":{"delta":true},"range":false}},
         "serverInfo":{"name":"x"}}
        """
        let features = try decode(json, as: LSPServerFeatures.self)
        XCTAssertTrue(features.callHierarchy)
        XCTAssertTrue(features.typeHierarchy)
        XCTAssertTrue(features.inlayHints)
        XCTAssertTrue(features.codeLens)
        XCTAssertTrue(features.codeLensResolve)
        XCTAssertTrue(features.codeActionResolve)
        XCTAssertTrue(features.semanticTokensFull)
        XCTAssertEqual(features.semanticTokensLegend,
                       SemanticTokensLegend(tokenTypes: ["type", "function"], tokenModifiers: ["static"]))

        let minimal = try decode("{\"capabilities\":{\"codeActionProvider\":true,\"callHierarchyProvider\":false}}",
                                 as: LSPServerFeatures.self)
        XCTAssertEqual(minimal, LSPServerFeatures())
        XCTAssertEqual(try decode("{}", as: LSPServerFeatures.self), LSPServerFeatures())
    }

    func testClientCapabilitiesAdvertiseTheNewFeatures() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(LSPClientCapabilities())
        let json = String(decoding: data, as: UTF8.self)
        for expected in ["codeActionLiteralSupport", "source.organizeImports", "source.fixAll", "resolveSupport",
                         "semanticTokens", "callHierarchy", "typeHierarchy", "inlayHint", "\"applyEdit\":true"] {
            XCTAssertTrue(json.contains(expected), "missing \(expected)")
        }
    }

    // MARK: Code lens

    func testCodeLensDecodingAndSummary() throws {
        let range = "{\"start\":{\"line\":4,\"character\":0},\"end\":{\"line\":4,\"character\":3}}"
        let json = """
        [{"range":\(range),"command":{"title":"3 references","command":"x"}},
         {"range":\(range),"command":{"title":"Run Test","command":"y"}},
         {"range":\(range),"command":{"title":"Run Test","command":"y"}},
         {"range":{"start":{"line":9,"character":0},"end":{"line":9,"character":1}},"data":1}]
        """
        let lenses = try decode(json, as: CodeLensResponse.self).lenses
        XCTAssertEqual(lenses.count, 4)
        XCTAssertEqual(lenses.map(\.line), [4, 4, 4, 9])
        XCTAssertNil(lenses[3].title)
        XCTAssertEqual(CodeLensSummary.lineSummaries(lenses), [4: "3 references | Run Test"])
        XCTAssertEqual(CodeLensSummary.lineSummaries(lenses, limit: 6)[4], "3 ref…")
        let commands = CodeLensSummary.lineCommands(lenses)
        XCTAssertEqual(commands[4]?.map(\.command), ["x", "y"])
        XCTAssertNil(commands[9])

        let resolved = "{\"range\":\(range),\"command\":{\"title\":\"2 implementations\",\"command\":\"z\"}}"
        XCTAssertEqual(try decode(resolved, as: CodeLensResolveResponse.self).lens?.title, "2 implementations")
        XCTAssertNil(try decode("null", as: CodeLensResolveResponse.self).lens)
        XCTAssertTrue(try decode("null", as: CodeLensResponse.self).lenses.isEmpty)
    }

    // MARK: Workspace symbols and edits

    func testWorkspaceSymbolKindLabels() throws {
        let json = """
        [{"name":"Case","kind":22,"location":{"uri":"file:///tmp/a.swift","range":{"start":{"line":1,"character":2},"end":{"line":1,"character":6}}}},
         {"name":"Op","kind":25,"location":{"uri":"file:///tmp/a.swift"}}]
        """
        let symbols = try decode(json, as: WorkspaceSymbolResponse.self).symbols
        XCTAssertEqual(symbols.map(\.kindLabel), ["enum member", "operator"])
        XCTAssertEqual(symbols[0].line, 1)
        XCTAssertEqual(symbols[1].line, 0)
    }

    func testEditApplierCountsUTF16Units() {
        let range = { (line: Int, start: Int, end: Int) in
            LSPRangeShape(start: Position(line: line, character: start), end: Position(line: line, character: end))
        }
        // "😀" is two UTF-16 units: "b" starts at character 3.
        let edit = CodeActionTextEdit(range: range(0, 3, 4), newText: "c")
        XCTAssertEqual(LSPEditApplier.apply(edits: [edit], to: "a😀b = 1"), "a😀c = 1")

        let multiline = CodeActionTextEdit(
            range: LSPRangeShape(start: Position(line: 1, character: 2), end: Position(line: 2, character: 2)), newText: "-")
        XCTAssertEqual(LSPEditApplier.apply(edits: [multiline], to: "x\nhello\nworld"), "x\nhe-rld")
        // A range past the end of the line is clamped.
        let beyond = CodeActionTextEdit(range: range(0, 1, 50), newText: "!")
        XCTAssertEqual(LSPEditApplier.apply(edits: [beyond], to: "ab"), "a!")
    }
}

final class CodeActionListTests: XCTestCase {
    private func action(_ title: String, kind: String?, preferred: Bool = false, disabled: String? = nil) -> CodeAction {
        CodeAction(title: title, kind: kind, isPreferred: preferred, edit: nil, command: nil, raw: nil,
                   disabledReason: disabled)
    }

    func testOrdersQuickFixesBeforeRefactorsAndSourceActions() {
        let actions = [
            action("Organize", kind: "source.organizeImports"),
            action("Extract", kind: "refactor.extract"),
            action("Fix B", kind: "quickfix"),
            action("Fix A", kind: "quickfix", preferred: true),
            action("Off", kind: "quickfix", disabled: "No"),
            action("Other", kind: "custom"),
        ]
        XCTAssertEqual(CodeActionList.sorted(actions).map(\.title), ["Fix A", "Fix B", "Extract", "Organize", "Other", "Off"])
    }

    func testLightbulbNeedsAUsableQuickFix() {
        XCTAssertFalse(CodeActionList.showsLightbulb([]))
        XCTAssertFalse(CodeActionList.showsLightbulb([action("Extract", kind: "refactor.extract")]))
        XCTAssertFalse(CodeActionList.showsLightbulb([action("Fix", kind: "quickfix", disabled: "No")]))
        XCTAssertTrue(CodeActionList.showsLightbulb([action("Fix", kind: "quickfix")]))
        XCTAssertTrue(CodeActionList.showsLightbulb([action("Anything", kind: nil)]))
    }

    func testSelectionRangeFollowsTheSelectedText() {
        XCTAssertEqual(CodeActionList.selectionRange(line: 2, column: 3, selectedText: "ab"),
                       LSPRangeShape(start: Position(line: 2, character: 3), end: Position(line: 2, character: 5)))
        XCTAssertEqual(CodeActionList.selectionRange(line: 2, column: 3, selectedText: "a\nbcd"),
                       LSPRangeShape(start: Position(line: 2, character: 3), end: Position(line: 3, character: 3)))
        // UTF-16 units: the emoji counts twice.
        XCTAssertEqual(CodeActionList.selectionRange(line: 0, column: 0, selectedText: "😀").end, Position(line: 0, character: 2))
    }

    func testSourceActionPrefersTheExactKind() {
        let actions = [
            action("Off", kind: "source.organizeImports", disabled: "No"),
            action("Sort", kind: "source.organizeImports.sort"),
            action("Organize", kind: "source.organizeImports"),
        ]
        XCTAssertEqual(CodeActionList.sourceAction(in: actions, kind: "source.organizeImports")?.title, "Organize")
        XCTAssertEqual(CodeActionList.sourceAction(in: [actions[1]], kind: "source.organizeImports")?.title, "Sort")
        XCTAssertNil(CodeActionList.sourceAction(in: [actions[0]], kind: "source.organizeImports"))
    }
}

@MainActor
final class HierarchyModelTests: XCTestCase {
    private func item(_ name: String, line: Int = 0) throws -> HierarchyItem {
        let json = """
        {"name":"\(name)","kind":12,"uri":"file:///tmp/a.swift",
         "selectionRange":{"start":{"line":\(line),"character":0},"end":{"line":\(line),"character":1}}}
        """
        let raw = try JSONDecoder().decode(AnyCodable.self, from: Data(json.utf8))
        return try XCTUnwrap(HierarchyItem(raw: raw))
    }

    func testBranchesLoadWhenOpenedAndCollapse() async throws {
        let a = try item("a", line: 1), b = try item("b", line: 2), c = try item("c", line: 3)
        let d = try item("d", line: 4), x = try item("x", line: 5)
        let model = HierarchyModel(title: "t", direction: .callers, roots: [a]) { direction, parent in
            switch (direction, parent.name) {
            case (.callers, "a"): return [b, c]
            case (.callers, "b"): return [d]
            case (.callees, "a"): return [x]
            default: return []
            }
        }
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a"])

        await model.start()
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a", "b", "c"])
        XCTAssertEqual(model.rows.map { $0.depth }, [0, 1, 1])
        XCTAssertTrue(model.rows[0].isExpanded)

        await model.toggle(model.rows[1].id)
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a", "b", "d", "c"])

        await model.toggle(model.rows[3].id)
        XCTAssertTrue(model.rows[3].isLeaf)

        await model.toggle(model.rows[0].id)
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a"])
        await model.toggle(model.rows[0].id)
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a", "b", "d", "c"])

        await model.setDirection(.callees)
        XCTAssertEqual(model.direction, .callees)
        XCTAssertEqual(model.rows.map { $0.item.name }, ["a", "x"])
    }

    func testRepeatedItemsGetUniqueRowIds() async throws {
        let a = try item("a"), b = try item("b")
        let model = HierarchyModel(title: "t", direction: .subtypes, roots: [a]) { _, _ in [b, b] }
        await model.start()
        XCTAssertEqual(Set(model.rows.map { $0.id }).count, 3)
    }
}

final class BracketPairsTests: XCTestCase {
    func testNestedPairsShareADepth() {
        let found = BracketPairs.brackets(in: "(a[b]{c})" as NSString)
        XCTAssertEqual(found, [
            BracketPairs.Bracket(location: 0, depth: 0), BracketPairs.Bracket(location: 2, depth: 1),
            BracketPairs.Bracket(location: 4, depth: 1), BracketPairs.Bracket(location: 5, depth: 1),
            BracketPairs.Bracket(location: 7, depth: 1), BracketPairs.Bracket(location: 8, depth: 0),
        ])
    }

    func testBracketsInSkippedRangesAreIgnored() {
        let found = BracketPairs.brackets(in: "\"(\" foo(x)" as NSString, skipping: [NSRange(location: 0, length: 3)])
        XCTAssertEqual(found, [BracketPairs.Bracket(location: 7, depth: 0), BracketPairs.Bracket(location: 9, depth: 0)])
    }

    func testUnmatchedBracketsAreLeftOut() {
        XCTAssertEqual(BracketPairs.brackets(in: "((a)" as NSString),
                       [BracketPairs.Bracket(location: 1, depth: 1), BracketPairs.Bracket(location: 3, depth: 1)])
        XCTAssertTrue(BracketPairs.brackets(in: "(]" as NSString).isEmpty)
        XCTAssertTrue(BracketPairs.brackets(in: "" as NSString).isEmpty)
        XCTAssertTrue(BracketPairs.brackets(in: "no brackets" as NSString).isEmpty)
    }

    func testOverlappingSkippedRanges() {
        let text = "(a)(b)(c)" as NSString
        // The second range lies inside the first: the "(c)" after them must still be found.
        let found = BracketPairs.brackets(in: text, skipping: [NSRange(location: 3, length: 3), NSRange(location: 4, length: 1)])
        XCTAssertEqual(found.map(\.location), [0, 2, 6, 8])
    }
}

final class LineAnnotationsTests: XCTestCase {
    func testMergeJoinsLayersPerLine() {
        let merged = LineAnnotations.merge([[0: "a", 1: "b"], [1: "c"], [:], [2: "d", 0: ""]])
        XCTAssertEqual(merged, [0: "a", 1: "b   c", 2: "d"])
        XCTAssertEqual(LineAnnotations.merge([[3: "x"], [:]]), [3: "x"])
        XCTAssertEqual(LineAnnotations.merge([]), [:])
        XCTAssertEqual(LineAnnotations.merge([[1: "a"], [1: "b"]], separator: " | "), [1: "a | b"])
    }
}

final class PeekSnippetTests: XCTestCase {
    private let file = (0..<20).map { "line \($0)" }

    func testSnippetAroundALine() {
        let snippet = PeekSnippet.make(from: file, line: 10)
        XCTAssertEqual(snippet.lines.map(\.number), Array(7...19))
        XCTAssertEqual(snippet.focusLine, 10)
        XCTAssertEqual(snippet.lines.first?.text, "line 7")
        let top = PeekSnippet.make(from: file, line: 1)
        XCTAssertEqual(top.lines.first?.number, 0)
        XCTAssertEqual(PeekSnippet.make(from: file, line: 99).focusLine, 19)
        XCTAssertTrue(PeekSnippet.make(from: [], line: 0).lines.isEmpty)
    }

    func testSnippetCleansLines() {
        let snippet = PeekSnippet.make(from: ["\tindented\r", String(repeating: "x", count: 300)], line: 0, maxLineLength: 20)
        XCTAssertEqual(snippet.lines[0].text, "    indented")
        XCTAssertEqual(snippet.lines[1].text.count, 20)
        XCTAssertTrue(snippet.lines[1].text.hasSuffix("…"))
    }

    func testResultsReadFilesOnceAndPreferTheOpenText() throws {
        let path = NSTemporaryDirectory() + "peek-\(UUID().uuidString).txt"
        try "a\nb\nc".write(toFile: path, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: path) }
        let location = LocationTarget(path: path, line: 1, startCharacter: 0, endCharacter: 1)

        let fromDisk = PeekResults(title: "t", locations: [location, location], activePath: nil, activeText: "")
        XCTAssertEqual(fromDisk.items.count, 2)
        XCTAssertEqual(fromDisk.items[0].snippet.lines.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(fromDisk.items[0].fileName, URL(fileURLWithPath: path).lastPathComponent)

        let fromEditor = PeekResults(title: "t", locations: [location], activePath: path, activeText: "x\ny")
        XCTAssertEqual(fromEditor.items[0].snippet.lines.map(\.text), ["x", "y"])
    }
}

final class SymbolRankingTests: XCTestCase {
    private func symbol(_ name: String) -> WorkspaceSymbol {
        WorkspaceSymbol(name: name, containerName: nil, kindLabel: "function", path: "/tmp/a.swift", line: 0, character: 0)
    }

    func testRanks() {
        XCTAssertEqual(SymbolRanking.rank(name: "Bar", query: "bar"), 0)
        XCTAssertEqual(SymbolRanking.rank(name: "barista", query: "bar"), 1)
        XCTAssertEqual(SymbolRanking.rank(name: "fooBar", query: "bar"), 2)
        XCTAssertEqual(SymbolRanking.rank(name: "foo_bar", query: "bar"), 2)
        XCTAssertEqual(SymbolRanking.rank(name: "foobar", query: "bar"), 3)
        XCTAssertEqual(SymbolRanking.rank(name: "unrelated", query: "bar"), 4)
        XCTAssertEqual(SymbolRanking.rank(name: "anything", query: " "), 4)
    }

    func testSortedKeepsServerOrderInsideAGroup() {
        let names = ["unrelated", "xBar", "bar", "fooBar", "other"]
        let sorted = SymbolRanking.sorted(names.map(symbol), query: "bar").map(\.name)
        XCTAssertEqual(sorted, ["bar", "xBar", "fooBar", "unrelated", "other"])
        XCTAssertEqual(SymbolRanking.sorted(names.map(symbol), query: "bar", limit: 2).count, 2)
    }
}

final class LSPDepthShortcutTests: XCTestCase {
    func testShortcutsOfTheNewCommands() {
        XCTAssertEqual(AppShortcuts.searchSymbols.display, "⌥⇧⌘O")
        XCTAssertEqual(AppShortcuts.peekDefinition.display, "⌃⌘P")
        XCTAssertEqual(AppShortcuts.peekReferences.display, "⌃⇧⌘P")
        XCTAssertEqual(AppShortcuts.callHierarchy.display, "⌃⌘H")
        XCTAssertEqual(AppShortcuts.typeHierarchy.display, "⌃⇧⌘H")
        XCTAssertEqual(AppShortcuts.organizeImports.display, "⌃⇧⌘O")
        let added: [AppShortcut] = [AppShortcuts.peekDefinition, AppShortcuts.peekReferences, AppShortcuts.callHierarchy,
                                    AppShortcuts.typeHierarchy, AppShortcuts.organizeImports]
        for shortcut in added {
            XCTAssertTrue(AppShortcuts.all.contains(shortcut), "\(shortcut.title) is missing from AppShortcuts.all")
        }
    }

    func testLanguageServerCommandsRoundTrip() {
        for raw in ["peekDefinition", "peekReferences", "callHierarchy", "typeHierarchy", "organizeImports", "fixAll", "refactor"] {
            XCTAssertEqual(LanguageServerCommand(rawValue: raw)?.rawValue, raw)
        }
        XCTAssertNil(LanguageServerCommand(rawValue: "nope"))
    }
}
