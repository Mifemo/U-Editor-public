import SwiftUI
import LanguageKit
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

/// Product ▸ Specialty Tools: G-code toolpath preview, AppleScript dictionary browser, COBOL copybooks; plus the
/// language pack's column rulers (COBOL 7/72, Fortran fixed form).
extension MacOSEditorView {
    /// Rulers and fixed-form flag of the current file's language pack.
    var packColumns: LanguagePack.Columns {
        guard let file = selectedFile, let pack = LanguagePackStore.shared.pack(forPath: file) else { return .init() }
        return pack.columns ?? .init()
    }

    func nicheCommand(_ raw: String) {
        switch raw {
        case "gcode":
            nicheSheet = .gcode(text: editorContent)
        case "sdef":
            browseDictionary()
        case "copybook":
            openCopybookAtCursor()
        default:
            break
        }
    }

    var nichePaletteCommands: [PaletteCommand] {
        [
            PaletteCommand(id: "niche.gcode", title: "Preview G-code Toolpath", category: "Tools") { nicheCommand("gcode") },
            PaletteCommand(id: "niche.sdef", title: "Browse AppleScript Dictionary", category: "Tools") { nicheCommand("sdef") },
            PaletteCommand(id: "niche.copybook", title: "Open COBOL Copybook", category: "Tools") { nicheCommand("copybook") },
        ]
    }

    /// The open `.sdef` file, or an app chosen in an open panel.
    private func browseDictionary() {
        if let file = selectedFile, (file as NSString).pathExtension.lowercased() == "sdef" {
            nicheSheet = .sdef(appPath: nil, xml: editorContent)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Choose an App"
        panel.prompt = "Browse"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        nicheSheet = .sdef(appPath: url.path, xml: nil)
    }

    /// Opens the copybook named by the `COPY` statement on the cursor line.
    private func openCopybookAtCursor() {
        let lines = editorContent.components(separatedBy: "\n")
        guard lines.indices.contains(cursorLine), let name = CobolCopybook.copyName(inLine: lines[cursorLine]) else {
            NSSound.beep()
            return
        }
        let fileDirectory = selectedFile.map { ($0 as NSString).deletingLastPathComponent }
        var directories = [String]()
        if let fileDirectory {
            directories += [fileDirectory, fileDirectory + "/copy", fileDirectory + "/copybooks",
                            (fileDirectory as NSString).deletingLastPathComponent + "/copy"]
        }
        if !currentProjectPath.isEmpty {
            directories += [currentProjectPath, currentProjectPath + "/copy", currentProjectPath + "/copybooks"]
        }
        if let path = CobolCopybook.resolve(name, in: directories, fileExists: { FileManager.default.fileExists(atPath: $0) }) {
            openFile(path, atLine: 0)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Copybook “\(name)” Not Found"
        alert.informativeText = "Looked next to the file and in its copy and copybooks folders, and in the project folder."
        alert.addButton(withTitle: "OK")
        if let window = NSApp.keyWindow { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}
#endif
