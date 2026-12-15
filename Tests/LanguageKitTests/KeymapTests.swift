import XCTest
import LanguageKit

final class KeyChordTests: XCTestCase {
    func testParsesModifiersAndKeys() {
        let palette = KeyChord("cmd+shift+p")
        XCTAssertEqual(palette, KeyChord(key: "p", command: true, shift: true))
        XCTAssertEqual(palette?.text, "shift+cmd+p")
        XCTAssertEqual(palette?.display, "⇧⌘P")
        XCTAssertEqual(KeyChord("ctrl+option+up")?.display, "⌃⌥↑")
        XCTAssertEqual(KeyChord("f12"), KeyChord(key: "f12"))
        XCTAssertEqual(KeyChord("cmd++"), KeyChord(key: "+", command: true))
        XCTAssertEqual(KeyChord("+"), KeyChord(key: "+"))
        XCTAssertEqual(KeyChord("cmd+delete")?.display, "⌘⌫")
        XCTAssertEqual(KeyChord("option+cmd+[")?.display, "⌥⌘[")
    }

    func testRejectsMalformedChords() {
        XCTAssertNil(KeyChord(""))
        XCTAssertNil(KeyChord("cmd+"))
        XCTAssertNil(KeyChord("cmd+Shift+p"))
        XCTAssertNil(KeyChord("cmd+cmd+p"))
        XCTAssertNil(KeyChord("cmd+P"))
        XCTAssertNil(KeyChord("hyper+p"))
        XCTAssertNil(KeyChord("cmd+foo"))
        XCTAssertNil(KeyChord("f13"))
    }

    func testTextRoundTrips() {
        for text in ["ctrl+option+shift+cmd+p", "shift+f12", "cmd+/", "ctrl+;", "option+return"] {
            XCTAssertEqual(KeyChord(text)?.text, text)
        }
    }
}

final class KeymapPresetTests: XCTestCase {
    func testPresetsAreEmbedded() {
        XCTAssertEqual(Set(Keymaps.all.map { $0.id }), ["xcode", "vscode", "jetbrains", "emacs", "sublime"])
        XCTAssertEqual(Keymaps.all.first?.id, Keymaps.defaultID)
        XCTAssertEqual(Keymaps.preset(id: "xcode")?.bindings.count, 0)
        XCTAssertNil(Keymaps.preset(id: "nope"))
    }

    func testPresetsAreComplete() {
        for preset in Keymaps.all {
            XCTAssertFalse(preset.name.isEmpty, preset.id)
            XCTAssertFalse(preset.summary.isEmpty, preset.id)
            var seen: [KeyChord: String] = [:]
            for (shortcut, chord) in preset.bindings {
                if let other = seen[chord] {
                    XCTFail("\(preset.id): \(shortcut) and \(other) both use \(chord.text)")
                }
                seen[chord] = shortcut
            }
        }
    }

    func testVSCodeBindings() {
        let preset = Keymaps.preset(id: "vscode")
        XCTAssertEqual(preset?.bindings["commandPalette"]?.display, "⇧⌘P")
        XCTAssertEqual(preset?.bindings["openQuickly"]?.display, "⌘P")
        XCTAssertEqual(preset?.bindings["jumpToDefinition"]?.display, "F12")
    }

    func testParseSkipsBadShortcuts() {
        let json = #"{"id":"x","name":"X","bindings":{"save":"cmd+s","open":"nonsense","find":3}}"#
        let preset = Keymaps.parse(json: json)
        XCTAssertEqual(preset?.id, "x")
        XCTAssertEqual(preset?.summary, "")
        XCTAssertEqual(preset?.bindings.keys.sorted(), ["save"])
        XCTAssertNil(Keymaps.parse(json: "{}"))
        XCTAssertNil(Keymaps.parse(json: "not json"))
    }
}
