import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Vim mode and keymap presets: palette commands, and Open in Vim / Neovim.
extension MacOSEditorView {
    /// Command palette entries for Vim mode and the keymap presets.
    var vimPaletteCommands: [PaletteCommand] {
        var commands = [
            PaletteCommand(id: "editor.vim", title: editorVimMode ? "Turn Vim Mode Off" : "Turn Vim Mode On",
                           category: "Editor", shortcut: AppShortcuts.vimMode.display) {
                editorVimMode.toggle()
            },
            PaletteCommand(id: "editor.openInVim", title: "Open in Vim", category: "Editor") { openInTerminalEditor("vim") },
            PaletteCommand(id: "editor.openInNeovim", title: "Open in Neovim", category: "Editor") { openInTerminalEditor("nvim") },
        ]
        for preset in Keymaps.all {
            commands.append(PaletteCommand(id: "keymap.\(preset.id)", title: "Keymap: \(preset.name)", category: "Settings") {
                UserDefaults.standard.set(preset.id, forKey: SettingsKey.keymapPreset)
            })
        }
        return commands
    }

    /// Editor ▸ Open in Vim / Open in Neovim: the file in `vim` or `nvim` in a new terminal tab. Unsaved changes are
    /// saved first, so the program shows the text on screen.
    func openInTerminalEditor(_ tool: String) {
        let name = tool == "nvim" ? "nvim" : "vim"
        guard let path = selectedFile, !Self.isUntitled(path) else {
            showErrorAlert("Save the file first", detail: "\(name) opens files on disk.")
            return
        }
        guard ToolProbe.shared.isInstalled(name) else {
            let formula = name == "nvim" ? "neovim" : "vim"
            showErrorAlert("\(name) is not installed", detail: "Install it with “brew install \(formula)”, then try again.")
            return
        }
        if !isSaved { saveCurrentFile() }
        showBottomPanel(.terminal)
        let session = terminalSessions.add(workingDirectory: terminalWorkingDirectory, fontSize: consoleFontSize)
        session.send("\(name) \(TaskVariables.shellQuote(path))\n")
    }
}
#endif
