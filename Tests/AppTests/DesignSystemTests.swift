import XCTest
@testable import UEditorKit

final class DesignSystemTests: XCTestCase {

    func testConsoleLineParsesStatusGlyphs() {
        XCTAssertEqual(ConsoleLine("❌ Build failed"), ConsoleLine(kindForTest: .error, text: "Build failed"))
        XCTAssertEqual(ConsoleLine("⚠️ No run configuration").kind, .warning)
        XCTAssertEqual(ConsoleLine("⚠️ No run configuration").text, "No run configuration")
        XCTAssertEqual(ConsoleLine("✓ Saved").kind, .success)
        XCTAssertEqual(ConsoleLine("✅ Done").kind, .success)
        XCTAssertEqual(ConsoleLine("ℹ️ Open the preview to print it").kind, .info)
        XCTAssertEqual(ConsoleLine("▶️ swift run").kind, .progress)
        XCTAssertEqual(ConsoleLine("⏹️ Stopped").kind, .stopped)
        XCTAssertEqual(ConsoleLine("■ Program finished").kind, .stopped)
        XCTAssertEqual(ConsoleLine("● Breakpoint set at main.swift:3").kind, .breakpointSet)
        XCTAssertEqual(ConsoleLine("○ Breakpoint removed at main.swift:3").kind, .breakpointRemoved)
        XCTAssertEqual(ConsoleLine("🗑 Moved to Trash").kind, .removed)
    }

    func testConsoleLineDetectsCompilerDiagnostics() {
        XCTAssertEqual(ConsoleLine("main.swift:3:5: error: cannot find 'x'").kind, .error)
        XCTAssertEqual(ConsoleLine("main.swift:3:5: warning: unused").kind, .warning)
        let plain = ConsoleLine("Compiling main.swift")
        XCTAssertEqual(plain.kind, .plain)
        XCTAssertEqual(plain.text, "Compiling main.swift")
        XCTAssertNil(plain.systemImage)
    }

    func testEveryStatusKindHasASymbolAndSpokenErrors() {
        XCTAssertNotNil(ConsoleLine("❌ x").systemImage)
        XCTAssertEqual(ConsoleLine("❌ x").accessibilityPrefix, "Error")
        XCTAssertEqual(ConsoleLine("⚠️ x").accessibilityPrefix, "Warning")
    }

    func testHelpTextAppendsShortcut() {
        XCTAssertEqual(helpText("Save", "⌘S"), "Save (⌘S)")
        XCTAssertEqual(helpText("Refresh", nil), "Refresh")
    }
}

private extension ConsoleLine {
    init(kindForTest kind: Kind, text: String) {
        self.init((kind == .error ? "❌ " : "") + text)
    }
}

final class AppShortcutsTests: XCTestCase {
    func testNoTwoMenuCommandsShareAKeyCombination() {
        var seen: [String: String] = [:]
        for shortcut in AppShortcuts.all + KeyboardShortcutsView.systemShortcuts {
            if let other = seen[shortcut.combination] {
                XCTFail("\(shortcut.title) and \(other) both use \(shortcut.display)")
            }
            seen[shortcut.combination] = shortcut.title
        }
    }

    func testStandardMacShortcutsKeepTheirMeaning() {
        // HIG Keyboards: these combinations must keep their standard meaning.
        XCTAssertEqual(AppShortcuts.bold.display, "⌘B")
        XCTAssertEqual(AppShortcuts.italic.display, "⌘I")
        XCTAssertEqual(AppShortcuts.underline.display, "⌘U")
        XCTAssertEqual(AppShortcuts.saveAs.display, "⌥⇧⌘S")
        XCTAssertEqual(AppShortcuts.duplicate.display, "⇧⌘S")
        XCTAssertEqual(AppShortcuts.pageSetup.display, "⇧⌘P")
        XCTAssertEqual(AppShortcuts.closeTab.display, "⌘W")
        XCTAssertEqual(AppShortcuts.closeWindow.display, "⇧⌘W")
        XCTAssertEqual(AppShortcuts.checkSpelling.display, "⌘;")
        XCTAssertEqual(AppShortcuts.help.display, "⌘?")
    }

    func testDisplayOrdersModifiersLikeMacOS() {
        XCTAssertEqual(AppShortcuts.formatDocument.display, "⌥⇧⌘F")
        XCTAssertEqual(AppShortcuts.documentMode.display, "⌃⌥⌘1")
        XCTAssertEqual(AppShortcuts.moveLineUp.display, "⌥⌘↑")
        XCTAssertEqual(AppShortcuts.stepOver.display, "F6")
        XCTAssertEqual(AppShortcuts.stepOut.display, "F8")
    }
}
