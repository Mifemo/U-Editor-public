import Foundation

/// Writes `string` plus a newline to stderr (unbuffered `FileHandle`, so output is not lost on `exit`).
private func writeToStderr(_ string: String) {
    let data = Data((string + "\n").utf8)
    FileHandle.standardError.write(data)
}

/// Prints status/progress text to stderr so that stdout stays clean for piped document output
/// (e.g. `u-editor export a.md --to html > a.html`).
func printErr(_ message: String) {
    writeToStderr(message)
}
