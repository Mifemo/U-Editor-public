import XCTest
@testable import LanguageKit

/// Behaviour of `VimEngine` beyond the key tables: modes, registers, mappings, ex commands, effects, surround,
/// jump labels, hints.
final class VimEngineTests: XCTestCase {
    /// An engine on a marked text (`|` is the caret).
    private func make(_ marked: String) -> (engine: VimEngine, buffer: VimLineBuffer) {
        let (text, position) = VimTableTests.parse(marked)
        let buffer = VimLineBuffer(text)
        let engine = VimEngine(buffer: buffer)
        if let position { engine.moveCursor(to: position) }
        return (engine, buffer)
    }

    private func run(_ marked: String, _ keys: String) -> String {
        let (engine, buffer) = make(marked)
        engine.handle(keys: keys)
        return VimTableTests.render(buffer.text, caret: engine.cursor)
    }

    // MARK: Keys and buffer

    func testKeyNotation() {
        XCTAssertEqual(VimKeys.parse("ciw<Esc>"), ["c", "i", "w", "<Esc>"])
        XCTAssertEqual(VimKeys.parse("<C-R>x"), ["<C-r>", "x"])
        XCTAssertEqual(VimKeys.parse("a<lt>b"), ["a", "<", "b"])
        XCTAssertEqual(VimKeys.parse("a<b"), ["a", "<", "b"])
        XCTAssertEqual(VimKeys.parse("<cr><Enter><Return>"), ["<CR>", "<CR>", "<CR>"])
        XCTAssertEqual(VimKeys.parse("<Space>"), [" "])
        XCTAssertEqual(VimKeys.parse("<F5><leader>w"), ["<F5>", "<leader>", "w"])
        XCTAssertEqual(VimKeys.parse("<C-[>"), ["<Esc>"])
        XCTAssertEqual(VimKeys.parse("<>"), ["<", ">"])
        XCTAssertEqual(VimKeys.notation(["a", "<", "<Esc>"]), "a<lt><Esc>")
    }

    func testBufferKeepsTrailingNewline() {
        let buffer = VimLineBuffer("a\nb\n")
        XCTAssertEqual(buffer.lineCount, 2)
        XCTAssertEqual(buffer.text, "a\nb\n")
        buffer.replace(from: VimPosition(line: 1, column: 1), to: VimPosition(line: 1, column: 1), with: "x\ny")
        XCTAssertEqual(buffer.text, "a\nbx\ny\n")
        buffer.setText("")
        XCTAssertEqual(buffer.lineCount, 1)
        XCTAssertEqual(buffer.text, "")
        let two = VimLineBuffer("one\ntwo")
        XCTAssertEqual(two.text(from: VimPosition(line: 0, column: 1), to: VimPosition(line: 1, column: 2)), "ne\ntw")
    }

    func testEditsDescribeTheChange() {
        var (engine, _) = make("one\n|two\nthree")
        var output = engine.handle(keys: "dd")
        XCTAssertEqual(output.edits, [VimEdit(start: VimPosition(line: 1, column: 0), end: VimPosition(line: 2, column: 0),
                                              removed: "two\n", inserted: "")])
        (engine, _) = make("|abc")
        output = engine.handle(keys: "x")
        XCTAssertEqual(output.edits, [VimEdit(start: VimPosition(line: 0, column: 0), end: VimPosition(line: 0, column: 1),
                                              removed: "a", inserted: "")])
        (engine, _) = make("|one")
        output = engine.handle(keys: "ox<Esc>")
        XCTAssertEqual(output.edits.count, 2)
        XCTAssertEqual(output.edits.first, VimEdit(start: VimPosition(line: 0, column: 3), end: VimPosition(line: 0, column: 3),
                                                   removed: "", inserted: "\n"))
    }

    // MARK: Modes

    func testModesAndPendingKeys() {
        let (engine, _) = make("|hello world")
        XCTAssertEqual(engine.mode, .normal)
        engine.handle(key: "2")
        engine.handle(key: "d")
        XCTAssertEqual(engine.pendingKeys, "2d")
        engine.handle(key: "<Esc>")
        XCTAssertEqual(engine.pendingKeys, "")
        engine.handle(key: "\"")
        engine.handle(key: "a")
        XCTAssertEqual(engine.pendingKeys, "\"a")
        engine.handle(key: "<Esc>")
        engine.handle(key: "i")
        XCTAssertEqual(engine.mode, .insert)
        engine.handle(key: "<Esc>")
        XCTAssertEqual(engine.mode, .normal)
        engine.handle(key: "v")
        XCTAssertEqual(engine.mode, .visual)
        engine.handle(key: "V")
        XCTAssertEqual(engine.mode, .visualLine)
        engine.handle(key: "<C-v>")
        XCTAssertEqual(engine.mode, .visualBlock)
        engine.handle(key: "<Esc>")
        XCTAssertEqual(engine.mode, .normal)
        engine.handle(key: ":")
        XCTAssertEqual(engine.mode, .commandLine)
        XCTAssertEqual(engine.commandPrompt, ":")
        engine.handle(keys: "set<Esc>")
        XCTAssertEqual(engine.mode, .normal)
        engine.handle(key: "/")
        XCTAssertEqual(engine.commandPrompt, "/")
        engine.handle(key: "<Esc>")
        XCTAssertEqual(VimMode.visualBlock.label, "V-BLOCK")
        XCTAssertEqual(VimMode.insert.label, "INSERT")
    }

    func testSelectionReporting() {
        var (engine, _) = make("|hello world")
        engine.handle(keys: "ve")
        XCTAssertEqual(engine.selection, VimSelection(kind: .characters, start: VimPosition(line: 0, column: 0),
                                                      end: VimPosition(line: 0, column: 4)))
        engine.handle(key: "<Esc>")
        XCTAssertNil(engine.selection)
        engine.handle(key: "V")
        XCTAssertEqual(engine.selection?.kind, .lines)
        (engine, _) = make("|abc\ndef")
        engine.handle(keys: "<C-v>jl")
        let selection = engine.selection
        XCTAssertEqual(selection?.kind, .block)
        XCTAssertEqual(selection?.start.line, 0)
        XCTAssertEqual(selection?.end.line, 1)
        XCTAssertEqual(selection?.left, 0)
        XCTAssertEqual(selection?.right, 2)
    }

    func testUnknownInsertKeysAreLeftToTheHost() {
        let (engine, _) = make("|abc")
        engine.handle(key: "i")
        XCTAssertFalse(engine.handle(key: "<F5>").handled)
        XCTAssertTrue(engine.handle(key: "x").handled)
        engine.handle(key: "<Esc>")
        XCTAssertTrue(engine.handle(key: "<F5>").handled)
        XCTAssertEqual(engine.pendingKeys, "")
    }

    // MARK: Registers and clipboard

    func testClipboardRegister() {
        let (engine, buffer) = make("|hello world")
        var written = ""
        engine.clipboardWrite = { written = $0 }
        engine.options.clipboard = "unnamed"
        engine.handle(keys: "yw")
        XCTAssertEqual(written, "hello ")
        engine.clipboardRead = { "ABC\n" }
        engine.handle(keys: "p")
        XCTAssertEqual(buffer.text, "hello world\nABC")
    }

    func testPlusRegisterWritesTheClipboard() {
        let (engine, _) = make("|hello world")
        var written = ""
        engine.clipboardWrite = { written = $0 }
        let output = engine.handle(keys: "\"+yy")
        XCTAssertEqual(written, "hello world\n")
        XCTAssertTrue(output.effects.contains(.clipboard("hello world\n")))
    }

    func testNumberedRegistersShift() {
        let (engine, buffer) = make("|a\nb\nc\nd")
        engine.handle(keys: "dddddd")
        XCTAssertEqual(buffer.text, "d")
        XCTAssertEqual(engine.registerText("1"), "c")
        XCTAssertEqual(engine.registerText("2"), "b")
        XCTAssertEqual(engine.registerText("3"), "a")
    }

    func testUppercaseRegisterAppends() {
        let (engine, buffer) = make("|one two")
        engine.handle(keys: "\"ayw\"Ayw")
        XCTAssertEqual(engine.registerText("a"), "one one ")
        engine.handle(keys: "$\"ap")
        XCTAssertEqual(buffer.text, "one twoone one ")
    }

    // MARK: Search

    func testSearchStateAndHighlight() {
        let (engine, _) = make("|foo bar foo")
        engine.handle(keys: "/foo<CR>")
        XCTAssertEqual(engine.searchPattern, "foo")
        XCTAssertEqual(engine.cursor, VimPosition(line: 0, column: 8))
        XCTAssertFalse(engine.highlightSearch)
        engine.handle(keys: ":set hlsearch<CR>")
        XCTAssertTrue(engine.highlightSearch)
        engine.handle(keys: ":noh<CR>")
        XCTAssertFalse(engine.highlightSearch)
    }

    func testFailedSearchReportsAnError() {
        let (engine, _) = make("|foo")
        let output = engine.handle(keys: "/xyz<CR>")
        XCTAssertTrue(output.effects.contains(.error("E486: Pattern not found: xyz")))
        XCTAssertEqual(engine.cursor, VimPosition(line: 0, column: 0))
    }

    func testIgnoreCaseAndSmartCase() {
        var (engine, _) = make("|Foo foo")
        engine.handle(keys: ":set ignorecase<CR>/foo<CR>")
        XCTAssertEqual(engine.cursor.column, 4)
        (engine, _) = make("|x Foo foo")
        engine.handle(keys: ":set ic scs<CR>/Foo<CR>")
        XCTAssertEqual(engine.cursor.column, 2)
        engine.handle(keys: "0/foo<CR>")
        XCTAssertEqual(engine.cursor.column, 2)
    }

    func testRegexTranslation() {
        XCTAssertEqual(VimRegex.translate("\\(a\\|b\\)\\+"), "(a|b)+")
        XCTAssertEqual(VimRegex.translate("a(b)+"), "a\\(b\\)\\+")
        XCTAssertEqual(VimRegex.translate("\\<foo\\>"), "\\b(?=\\w)foo\\b(?<=\\w)")
        XCTAssertEqual(VimRegex.translate("a\\.b"), "a\\.b")
        let re = VimRegex.compile("\\(o\\+\\)", ignoreCase: false, smartCase: false)
        XCTAssertNotNil(re)
        if let re {
            let matches = VimRegex.matches(in: Array("foo boo"), regex: re)
            XCTAssertEqual(matches.map { $0.start }, [1, 5])
            XCTAssertEqual(matches.map { $0.end }, [3, 7])
        }
        let match = VimMatch(start: 0, end: 3, groups: ["foo", "o"])
        XCTAssertEqual(VimRegex.expand("[&]\\1\\u&", match: match), "[foo]oFoo")
    }

    // MARK: Ex commands

    func testWriteAndQuitEffects() {
        var (engine, _) = make("|a")
        XCTAssertEqual(engine.handle(keys: ":w<CR>").effects, [.save])
        XCTAssertTrue(engine.handle(keys: ":wq<CR>").effects.contains(.saveAndClose))
        XCTAssertTrue(engine.handle(keys: ":q<CR>").effects.contains(.close(force: false)))
        XCTAssertTrue(engine.handle(keys: ":q!<CR>").effects.contains(.close(force: true)))
        XCTAssertTrue(engine.handle(keys: "ZZ").effects.contains(.saveAndClose))
        XCTAssertTrue(engine.handle(keys: "ZQ").effects.contains(.close(force: true)))
        (engine, _) = make("|a")
        XCTAssertTrue(engine.runEx("w").effects.contains(.save))
    }

    func testSetOptions() {
        let (engine, _) = make("|a")
        let output = engine.handle(keys: ":set number ts=2 sw=3 noet nowrap<CR>")
        XCTAssertEqual(engine.options.tabStop, 2)
        XCTAssertEqual(engine.options.shiftWidth, 3)
        XCTAssertFalse(engine.options.expandTab)
        XCTAssertTrue(output.effects.contains(.option(name: "number", value: "true")))
        XCTAssertTrue(output.effects.contains(.option(name: "wrap", value: "false")))
        engine.handle(keys: ":set invet<CR>")
        XCTAssertTrue(engine.options.expandTab)
    }

    func testSubstituteMessages() {
        let (engine, buffer) = make("|a a a a")
        let output = engine.handle(keys: ":s/a/b/g<CR>")
        XCTAssertEqual(buffer.text, "b b b b")
        XCTAssertTrue(output.effects.contains(.message("4 substitutions on 1 line")))
        let missing = engine.handle(keys: ":s/zzz/y/<CR>")
        XCTAssertTrue(missing.effects.contains(.error("E486: Pattern not found: zzz")))
    }

    func testUnknownExCommand() {
        let (engine, _) = make("|a")
        let output = engine.handle(keys: ":frobnicate<CR>")
        XCTAssertTrue(output.effects.contains(.error("E492: Not an editor command: frobnicate")))
    }

    func testExHistory() {
        let (engine, _) = make("|a b")
        engine.handle(keys: ":s/a/x/<CR>")
        engine.handle(keys: ":<Up>")
        XCTAssertEqual(engine.commandLineText, "s/a/x/")
        engine.handle(key: "<Esc>")
    }

    // MARK: Viewport

    func testViewportMotions() {
        let text = (0..<10).map { "line\($0)" }.joined(separator: "\n")
        let (engine, _) = make("|" + text)
        engine.topLine = 2
        engine.visibleLines = 5
        engine.handle(key: "H")
        XCTAssertEqual(engine.cursor.line, 2)
        engine.handle(key: "M")
        XCTAssertEqual(engine.cursor.line, 4)
        engine.handle(key: "L")
        XCTAssertEqual(engine.cursor.line, 6)
        engine.handle(keys: "3H")
        XCTAssertEqual(engine.cursor.line, 4)
        engine.handle(keys: "2L")
        XCTAssertEqual(engine.cursor.line, 5)
    }

    func testScrolling() {
        let text = (0..<100).map { "line\($0)" }.joined(separator: "\n")
        let (engine, _) = make("|" + text)
        engine.visibleLines = 10
        let output = engine.handle(key: "<C-d>")
        XCTAssertEqual(engine.cursor.line, 5)
        XCTAssertTrue(output.effects.contains(.scroll(.lines(5))))
        XCTAssertTrue(engine.handle(keys: "zz").effects.contains(.scroll(.cursorToCenter)))
        XCTAssertTrue(engine.handle(keys: "zt").effects.contains(.scroll(.cursorToTop)))
        XCTAssertTrue(engine.handle(keys: "zb").effects.contains(.scroll(.cursorToBottom)))
        engine.handle(key: "<C-u>")
        XCTAssertEqual(engine.cursor.line, 0)
    }

    func testJumpList() {
        let (engine, _) = make("a\n|b\nc\nd\ne")
        engine.handle(key: "G")
        XCTAssertEqual(engine.cursor.line, 4)
        engine.handle(key: "<C-o>")
        XCTAssertEqual(engine.cursor.line, 1)
        engine.handle(key: "<Tab>")
        XCTAssertEqual(engine.cursor.line, 4)
    }

    // MARK: Undo and macros

    func testUndoRedo() {
        var (engine, buffer) = make("|abc")
        engine.handle(keys: "xx")
        XCTAssertEqual(buffer.text, "c")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "bc")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "abc")
        engine.handle(key: "<C-r>")
        XCTAssertEqual(buffer.text, "bc")
        engine.handle(keys: "2u")
        XCTAssertEqual(buffer.text, "abc")

        (engine, buffer) = make("|abc def")
        engine.handle(keys: "ihello<Esc>")
        XCTAssertEqual(buffer.text, "helloabc def")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "abc def")
        XCTAssertEqual(engine.cursor, VimPosition(line: 0, column: 0))

        (engine, buffer) = make("a\n|b\nc")
        engine.handle(keys: "dd")
        XCTAssertEqual(buffer.text, "a\nc")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "a\nb\nc")
        XCTAssertEqual(engine.cursor, VimPosition(line: 1, column: 0))

        (engine, buffer) = make("a\nb\n|c")
        engine.handle(keys: "ddu")
        XCTAssertEqual(buffer.text, "a\nb\nc")
        XCTAssertEqual(engine.cursor, VimPosition(line: 2, column: 0))
    }

    func testUndoGroupsWholeCommands() {
        var (engine, buffer) = make("|a\nb")
        engine.handle(keys: ":%s/./X/<CR>")
        XCTAssertEqual(buffer.text, "X\nX")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "a\nb")

        (engine, buffer) = make("|a b c")
        engine.handle(keys: "cwx<Esc>w.")
        XCTAssertEqual(buffer.text, "x x c")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "x b c")
        engine.handle(key: "u")
        XCTAssertEqual(buffer.text, "a b c")
    }

    func testExternalChangeForgetsHistory() {
        let (engine, buffer) = make("|abc")
        engine.handle(key: "x")
        buffer.setText("zzz")
        engine.textChangedExternally()
        let output = engine.handle(key: "u")
        XCTAssertTrue(output.edits.isEmpty)
        XCTAssertEqual(buffer.text, "zzz")
    }

    func testMacros() {
        XCTAssertEqual(run("|a\nb\nc", "qaA!<Esc>jq2@a"), "a!\nb!\nc|!")
        XCTAssertEqual(run("|a\nb\nc\nd", "qaddq@a"), "|c\nd")
        XCTAssertEqual(run("|abcdef", "qaxq3@a"), "|ef")
        XCTAssertEqual(run("|1\n2\n3", "qqA.<Esc>jq2@q"), "1.\n2.\n3|.")
        XCTAssertEqual(run("|a\nb\nc", "qaIx<Esc>jq2@a"), "xa\nxb\n|xc")
        XCTAssertEqual(run("|a b c d e", "qadwq2@a.@a"), "|")
        XCTAssertEqual(run("|a\nb", "qaqqaA!<Esc>q@a"), "a!|!\nb")
    }

    func testMacroStopsWhenAMotionFails() {
        // The j after the last line fails, so the rest of the macro does not run.
        XCTAssertEqual(run("|a\nb\nc", "qaA1<Esc>jqqAA2<Esc>jq@a"), "a1\nb2\nc|1")
        XCTAssertEqual(run("|a b c d", "qaxwq3@a"), "  | ")
    }

    func testRecordingStateIsReported() {
        let (engine, _) = make("|abc")
        engine.handle(keys: "qa")
        XCTAssertEqual(engine.recordingRegister, "a")
        engine.handle(key: "q")
        XCTAssertNil(engine.recordingRegister)
        XCTAssertEqual(engine.registerText("a"), "")
    }

    func testRepeatLastExCommand() {
        XCTAssertEqual(run("|a\nb\nc", ":s/$/!/<CR>j@:"), "a!\n|b!\nc")
    }

    // MARK: Mappings and .vimrc

    func testNormalMapping() {
        let (engine, buffer) = make("|one\ntwo")
        engine.addMapping(modes: "n", lhs: "Q", rhs: "dd", recursive: false)
        engine.handle(key: "Q")
        XCTAssertEqual(buffer.text, "two")
    }

    func testLeaderMapping() {
        let (engine, buffer) = make("|one two")
        engine.leader = " "
        engine.addMapping(modes: "n", lhs: "<leader>d", rhs: "dw", recursive: false)
        engine.handle(keys: " d")
        XCTAssertEqual(buffer.text, "two")
    }

    func testInsertMappingWaitsForTheSecondKey() {
        let (engine, buffer) = make("|")
        engine.addMapping(modes: "i", lhs: "jk", rhs: "<Esc>", recursive: false)
        engine.handle(keys: "ifoojk")
        XCTAssertEqual(buffer.text, "foo")
        XCTAssertEqual(engine.mode, .normal)
        engine.handle(keys: "ix")
        XCTAssertFalse(engine.hasPendingMapping)
        engine.handle(key: "j")
        XCTAssertTrue(engine.hasPendingMapping)
        let flushed = engine.flushPendingMappings()
        XCTAssertFalse(engine.hasPendingMapping)
        XCTAssertEqual(flushed.edits.count, 1)
        engine.handle(key: "<Esc>")
        XCTAssertEqual(buffer.text, "foxjo")
    }

    func testMappingPrefixIsReleasedByAnotherKey() {
        let (engine, buffer) = make("|")
        engine.addMapping(modes: "i", lhs: "jk", rhs: "<Esc>", recursive: false)
        engine.handle(keys: "ifooj<Esc>")
        XCTAssertEqual(buffer.text, "fooj")
        XCTAssertEqual(engine.mode, .normal)
    }

    func testRecursiveMappingTerminates() {
        let (engine, _) = make("|abc")
        engine.addMapping(modes: "n", lhs: "a", rhs: "b", recursive: true)
        engine.addMapping(modes: "n", lhs: "b", rhs: "a", recursive: true)
        let output = engine.handle(key: "a")
        XCTAssertTrue(output.effects.contains(.error("E223: Recursive mapping")))
    }

    func testVimrc() {
        let (engine, buffer) = make("|one two")
        let rc = """
        " my settings
        set ignorecase smartcase
        set tabstop=2 shiftwidth=2 noexpandtab
        let mapleader = " "
        nnoremap <leader>w :w<CR>
        nnoremap <leader>x dw
        inoremap jk <Esc>
        syntax on
        colorscheme desert
        Plug 'tpope/vim-surround'
        """
        let problems = engine.loadVimrc(rc)
        XCTAssertEqual(problems, ["Plug 'tpope/vim-surround'"])
        XCTAssertTrue(engine.options.ignoreCase)
        XCTAssertTrue(engine.options.smartCase)
        XCTAssertEqual(engine.options.tabStop, 2)
        XCTAssertEqual(engine.options.shiftWidth, 2)
        XCTAssertFalse(engine.options.expandTab)
        XCTAssertEqual(engine.leader, " ")
        XCTAssertTrue(engine.handle(keys: " w").effects.contains(.save))
        engine.handle(keys: " x")
        XCTAssertEqual(buffer.text, "two")
    }

    // MARK: Surround

    func testSurroundAdd() {
        XCTAssertEqual(run("hello |world", "ysiw)"), "hello |(world)")
        XCTAssertEqual(run("hello |world", "ysiw("), "hello |( world )")
        XCTAssertEqual(run("hello |world", "ysiw\""), "hello |\"world\"")
        XCTAssertEqual(run("|hello world", "yss)"), "|(hello world)")
        XCTAssertEqual(run("hello |world", "ysiw<em>"), "hello |<em>world</em>")
        XCTAssertEqual(run("|word", "viwS)"), "|(word)")
    }

    func testSurroundChangeAndDelete() {
        XCTAssertEqual(run("say \"he|llo\"", "cs\"'"), "say |'hello'")
        XCTAssertEqual(run("say \"he|llo\"", "ds\""), "say |hello")
        XCTAssertEqual(run("f(a, |b)", "ds("), "f|a, b")
        XCTAssertEqual(run("f(|a)", "cs(]"), "f|[a]")
        XCTAssertEqual(run("<b>he|llo</b>", "dst"), "|hello")
        XCTAssertEqual(run("<b>he|llo</b>", "cst<i>"), "|<i>hello</i>")
    }

    func testSurroundCanBeSwitchedOff() {
        let (engine, _) = make("|abc")
        engine.handle(keys: "ys")
        XCTAssertEqual(engine.pendingKeys, "ys")
        engine.handle(key: "<Esc>")
        engine.surroundEnabled = false
        engine.handle(keys: "ys")
        XCTAssertEqual(engine.pendingKeys, "")
    }

    // MARK: Jump labels

    func testJumpLabelsForWords() {
        let (engine, _) = make("|one two three\nfour five")
        engine.topLine = 0
        engine.visibleLines = 10
        engine.handle(keys: "gsw")
        XCTAssertEqual(engine.mode, .jump)
        XCTAssertEqual(engine.jumpLabels.map { String($0.label) }, ["a", "s", "d", "f"])
        XCTAssertEqual(engine.jumpLabels.map { $0.position },
                       [VimPosition(line: 0, column: 4), VimPosition(line: 0, column: 8),
                        VimPosition(line: 1, column: 0), VimPosition(line: 1, column: 5)])
        engine.handle(key: "s")
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertEqual(engine.cursor, VimPosition(line: 0, column: 8))
        XCTAssertTrue(engine.jumpLabels.isEmpty)
    }

    func testJumpToACharacterAndCancel() {
        let (engine, _) = make("|one two\nfour")
        engine.visibleLines = 10
        engine.handle(keys: "gsfo")
        XCTAssertEqual(engine.jumpLabels.count, 2)
        engine.handle(key: "<Esc>")
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertEqual(engine.cursor, VimPosition(line: 0, column: 0))
    }

    // MARK: Which-key

    func testWhichKeyHints() {
        XCTAssertTrue(VimWhichKey.hints(forPending: "", mode: .normal).isEmpty)
        let delete = VimWhichKey.hints(forPending: "d", mode: .normal)
        XCTAssertTrue(delete.contains { $0.key == "w / W" })
        XCTAssertTrue(delete.contains { $0.key == "s{c}" })
        XCTAssertTrue(VimWhichKey.hints(forPending: "d", mode: .normal, surround: false).allSatisfy { $0.key != "s{c}" })
        let objects = VimWhichKey.hints(forPending: "di", mode: .normal)
        XCTAssertTrue(objects.contains { $0.key == "t" })
        XCTAssertTrue(VimWhichKey.hints(forPending: "2\"ay", mode: .normal).contains { $0.key == "i{obj}" })
        XCTAssertTrue(VimWhichKey.hints(forPending: "g", mode: .normal).contains { $0.key == "J" })
        XCTAssertTrue(VimWhichKey.hints(forPending: "\"", mode: .normal).contains { $0.key == "+ *" })
        XCTAssertTrue(VimWhichKey.hints(forPending: "i", mode: .normal).isEmpty)
        XCTAssertFalse(VimWhichKey.hints(forPending: "i", mode: .visual).isEmpty)
        XCTAssertTrue(VimWhichKey.hints(forPending: "xyz", mode: .normal).isEmpty)
    }
}
