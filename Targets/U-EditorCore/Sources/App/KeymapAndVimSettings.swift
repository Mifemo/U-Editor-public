import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Settings › Editor › Keymap and Vim Mode: the shortcut preset, Vim keys and the `.vimrc` they start with.
struct KeymapAndVimSettingsSections: View {
    @AppStorage(SettingsKey.keymapPreset) private var presetID = Keymaps.defaultID
    @AppStorage(SettingsKey.vimMode) private var vimMode = false
    @AppStorage(SettingsKey.vimRC) private var vimRC = ""
    @State private var importError: String?

    var body: some View {
        Group {
            Section("Keymap") {
                Picker("Shortcuts", selection: $presetID) {
                    ForEach(Keymaps.all) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                if let current = Keymaps.preset(id: presetID) {
                    Text(current.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Shortcuts the preset does not change keep their Xcode keys. Help ▸ Keyboard Shortcuts lists the result.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Vim Mode") {
                Toggle("Edit with Vim keys", isOn: $vimMode)
                    .help("Modal editing in the editor: Esc for normal mode, i to insert, v to select, : for commands. Editor ▸ Vim Mode (⌃⌥⌘V) switches it.")
                VStack(alignment: .leading, spacing: 4) {
                    Text(".vimrc")
                    TextEditor(text: $vimRC)
                        .font(.body.monospaced())
                        .frame(minHeight: 96)
                        .disabled(!vimMode)
                        .accessibilityLabel(".vimrc")
                        .accessibilityHint("Vim settings and mappings applied when Vim mode starts")
                }
                HStack {
                    Button("Load .vimrc…") { loadVimrc() }
                        .disabled(!vimMode)
                    Button("Clear") { vimRC = "" }
                        .disabled(vimRC.isEmpty)
                    Spacer()
                }
                if let importError {
                    Label(importError, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Understood: set (ignorecase, smartcase, tabstop, shiftwidth, expandtab, number, wrap …), let mapleader, and map, noremap, nmap, nnoremap, imap, inoremap, vmap, vnoremap. Other lines are ignored.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func loadVimrc() {
        let panel = NSOpenPanel()
        panel.message = "Choose your .vimrc"
        panel.prompt = "Load"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            vimRC = text
            importError = nil
        } else {
            importError = "“\(url.lastPathComponent)” could not be read as text."
        }
    }
}
#endif
