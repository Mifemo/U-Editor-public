import XCTest
import AppKit
import SwiftUI
import LanguageKit
@testable import UEditorKit

final class VimKeyMapperTests: XCTestCase {
    private func token(_ keyCode: UInt16, _ characters: String = "", ignoring: String? = nil,
                       _ modifiers: NSEvent.ModifierFlags = []) -> String? {
        VimKeyMapper.token(keyCode: keyCode, characters: characters, charactersIgnoringModifiers: ignoring ?? characters,
                           modifiers: modifiers)
    }

    func testSpecialKeys() {
        XCTAssertEqual(token(53), "<Esc>")
        XCTAssertEqual(token(36, "\r"), "<CR>")
        XCTAssertEqual(token(76, "\r"), "<CR>")
        XCTAssertEqual(token(51, "\u{7F}"), "<BS>")
        XCTAssertEqual(token(117), "<Del>")
        XCTAssertEqual(token(48, "\t"), "<Tab>")
        XCTAssertEqual(token(48, "\t", [.shift]), "<S-Tab>")
        XCTAssertEqual(token(123), "<Left>")
        XCTAssertEqual(token(124), "<Right>")
        XCTAssertEqual(token(125), "<Down>")
        XCTAssertEqual(token(126), "<Up>")
        XCTAssertEqual(token(115), "<Home>")
        XCTAssertEqual(token(119), "<End>")
    }

    func testTextKeys() {
        XCTAssertEqual(token(0, "a"), "a")
        XCTAssertEqual(token(0, "A", ignoring: "a", [.shift]), "A")
        XCTAssertEqual(token(49, " "), " ")
        XCTAssertEqual(token(41, ";"), ";")
        XCTAssertEqual(token(0, "å", ignoring: "a", [.option]), "å")
    }

    func testControlKeys() {
        XCTAssertEqual(token(13, "\u{17}", ignoring: "w", [.control]), "<C-w>")
        XCTAssertEqual(token(15, "\u{12}", ignoring: "r", [.control]), "<C-r>")
        XCTAssertEqual(token(33, "\u{1B}", ignoring: "[", [.control]), "<Esc>")
        XCTAssertNil(token(18, "1", ignoring: "1", [.control]))
    }

    func testKeysThatBelongToTheApp() {
        XCTAssertNil(token(1, "s", [.command]))
        XCTAssertNil(token(0, "a", [.command, .shift]))
        XCTAssertNil(token(123, "", [.option]))
        XCTAssertNil(token(126, "", [.shift]))
        XCTAssertNil(token(53, "", [.shift]))
        XCTAssertNil(token(96, "\u{F708}"))
        XCTAssertNil(token(0, ""))
    }

    func testViewportKeys() {
        XCTAssertTrue(VimKeyMapper.needsViewport("H"))
        XCTAssertTrue(VimKeyMapper.needsViewport("<C-d>"))
        XCTAssertFalse(VimKeyMapper.needsViewport("w"))
    }
}

final class VimStatusTests: XCTestCase {
    func testStatusText() {
        var status = VimStatus()
        XCTAssertEqual(status.modeText, "NORMAL")
        XCTAssertEqual(status.detailText, "")
        status.pending = "2d"
        XCTAssertEqual(status.detailText, "2d")
        status.recording = "a"
        XCTAssertEqual(status.detailText, "recording @a  2d")
        status.commandLine = ":set nu"
        XCTAssertEqual(status.detailText, "recording @a  :set nu")
        status = VimStatus(mode: .insert, message: "E486: Pattern not found: x", isError: true)
        XCTAssertEqual(status.modeText, "INSERT")
        XCTAssertEqual(status.detailText, "E486: Pattern not found: x")
    }
}

final class KeymapShortcutTests: XCTestCase {
    func testEveryBindingNamesARealShortcut() {
        let known = Set(AppShortcuts.all.map { $0.id })
        for preset in Keymaps.all {
            for id in preset.bindings.keys {
                XCTAssertTrue(known.contains(id), "\(preset.id) binds \(id), which is not a menu shortcut")
            }
        }
    }

    func testNoPresetMakesTwoCommandsShareAKey() {
        for preset in Keymaps.all {
            var seen: [String: String] = [:]
            for shortcut in AppShortcuts.resolved(presetID: preset.id) + KeyboardShortcutsView.systemShortcuts {
                if let other = seen[shortcut.combination] {
                    XCTFail("\(preset.id): \(shortcut.title) and \(other) both use \(shortcut.display)")
                }
                seen[shortcut.combination] = shortcut.title
            }
        }
    }

    func testDefaultPresetKeepsTheDefaults() {
        for shortcut in AppShortcuts.all {
            XCTAssertNil(AppShortcutOverrides.binding(for: shortcut.id, presetID: Keymaps.defaultID), shortcut.id)
        }
    }

    func testPresetReplacesTheKey() {
        let palette = AppShortcutOverrides.binding(for: "commandPalette", presetID: "vscode")
        XCTAssertEqual(palette?.key, KeyEquivalent("p"))
        XCTAssertEqual(palette?.modifiers, EventModifiers([.shift, .command]))
        let definition = AppShortcutOverrides.binding(for: "jumpToDefinition", presetID: "vscode")
        XCTAssertEqual(definition?.key, AppShortcut.functionKey(12))
        XCTAssertEqual(definition?.modifiers, EventModifiers([]))
        let move = AppShortcutOverrides.binding(for: "moveLineUp", presetID: "vscode")
        XCTAssertEqual(move?.key, KeyEquivalent.upArrow)
        XCTAssertEqual(move?.modifiers, EventModifiers([.option]))
        XCTAssertNil(AppShortcutOverrides.binding(for: "save", presetID: "vscode"))
        XCTAssertNil(AppShortcutOverrides.binding(for: "commandPalette", presetID: "no-such-preset"))
    }

    func testDisplayFollowsTheActivePreset() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: SettingsKey.keymapPreset)
        defer {
            if let previous { defaults.set(previous, forKey: SettingsKey.keymapPreset) } else { defaults.removeObject(forKey: SettingsKey.keymapPreset) }
        }
        defaults.set("vscode", forKey: SettingsKey.keymapPreset)
        XCTAssertEqual(AppShortcuts.commandPalette.display, "⇧⌘P")
        XCTAssertEqual(AppShortcuts.openQuickly.display, "⌘P")
        defaults.set("xcode", forKey: SettingsKey.keymapPreset)
        XCTAssertEqual(AppShortcuts.commandPalette.display, "⌥⇧⌘A")
        XCTAssertEqual(AppShortcuts.openQuickly.display, "⇧⌘O")
    }

    func testVimModeShortcutIsListed() {
        XCTAssertTrue(AppShortcuts.all.contains(AppShortcuts.vimMode))
        XCTAssertEqual(AppShortcuts.vimMode.display, "⌃⌥⌘V")
    }
}
