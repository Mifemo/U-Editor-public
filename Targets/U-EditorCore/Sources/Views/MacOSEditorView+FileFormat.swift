import SwiftUI
#if os(macOS)
import AppKit

/// Status bar ▸ Encoding and Line Endings: reopen a file in another encoding, convert it to another encoding or
/// line ending (saved with the next ⌘S).
extension MacOSEditorView {
    /// The format the active file is read and written in.
    var activeFileFormat: TextFileFormat {
        _ = fileFormatRevision
        guard let selectedFile, !Self.isUntitled(selectedFile) else { return .default }
        return TextFileFormats.shared.format(for: selectedFile)
    }

    private var formatPath: String? {
        guard let selectedFile, !Self.isUntitled(selectedFile) else { return nil }
        return selectedFile
    }

    func setLineEnding(_ lineEnding: TextFileFormat.LineEnding) {
        guard let path = formatPath else { return }
        var format = activeFileFormat
        guard format.lineEnding != lineEnding else { return }
        format.lineEnding = lineEnding
        TextFileFormats.shared.set(format, for: path)
        formatChanged()
    }

    func convertEncoding(to encoding: String.Encoding) {
        guard let path = formatPath else { return }
        var format = activeFileFormat
        guard format.encoding != encoding || format.hasBOM else { return }
        format.encoding = encoding
        format.hasBOM = false
        guard format.encode(editorContent) != nil else {
            Alerts.showError("The document can’t be converted to \(TextFileFormat.name(of: encoding)).",
                             message: "Some of its characters don’t exist in that encoding.", in: windowReference.window)
            return
        }
        TextFileFormats.shared.set(format, for: path)
        formatChanged()
    }

    func reopen(with encoding: String.Encoding) {
        guard let path = formatPath else { return }
        guard isSaved || confirmDiscardUnsavedChanges(opening: path) else { return }
        guard let data = FileManager.default.contents(atPath: path),
              let decoded = TextFileFormat.decode(data, as: encoding) else {
            Alerts.showError("“\((path as NSString).lastPathComponent)” isn’t valid \(TextFileFormat.name(of: encoding)).",
                             in: windowReference.window)
            return
        }
        TextFileFormats.shared.set(decoded.format, for: path)
        fileFormatRevision += 1
        showLoaded(decoded.text, forPath: path)
        updateActiveTabStatus()
    }

    private func formatChanged() {
        fileFormatRevision += 1
        isSaved = false
        updateActiveTabStatus()
    }
}

/// The Encoding and Line Endings pop-up menus of the status bar.
struct FileFormatMenus: View {
    let format: TextFileFormat
    var isEnabled: Bool
    var onLineEnding: (TextFileFormat.LineEnding) -> Void
    var onConvert: (String.Encoding) -> Void
    var onReopen: (String.Encoding) -> Void

    var body: some View {
        Menu {
            Section("Convert To") {
                ForEach(TextFileFormat.menuEncodings, id: \.rawValue) { encoding in
                    Button(TextFileFormat.name(of: encoding)) { onConvert(encoding) }
                }
            }
            Menu("Reopen With") {
                ForEach(TextFileFormat.menuEncodings, id: \.rawValue) { encoding in
                    Button(TextFileFormat.name(of: encoding)) { onReopen(encoding) }
                }
            }
        } label: {
            Text(format.encodingName)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!isEnabled)
        .help("Text encoding: convert the document or reopen the file with another encoding")

        Divider()
            .frame(height: 12)
            .accessibilityHidden(true)

        Menu {
            ForEach(TextFileFormat.LineEnding.allCases, id: \.self) { lineEnding in
                Toggle(lineEnding.menuTitle, isOn: Binding(get: { format.lineEnding == lineEnding },
                                                           set: { _ in onLineEnding(lineEnding) }))
            }
        } label: {
            Text(format.lineEnding.title)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!isEnabled)
        .help("Line endings used when the file is saved")
    }
}
#endif
