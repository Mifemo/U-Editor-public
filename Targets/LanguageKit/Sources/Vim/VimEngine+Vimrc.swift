import Foundation

extension VimEngine {
    /// Runs a `.vimrc` subset: `set`, `map` / `noremap` variants, `let mapleader`. Lines for features that do not
    /// exist here (plugins, autocmds, functions) are skipped. Returns the lines that failed.
    @discardableResult
    public func loadVimrc(_ text: String) -> [String] {
        var problems: [String] = []
        var logicalLines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("\\"), !logicalLines.isEmpty {
                logicalLines[logicalLines.count - 1] += " " + line.dropFirst().trimmingCharacters(in: .whitespaces)
            } else {
                logicalLines.append(line)
            }
        }
        for line in logicalLines {
            if line.isEmpty || line.hasPrefix("\"") { continue }
            out = VimOutput()
            executeEx(line)
            if out.effects.contains(where: { if case .error = $0 { return true } else { return false } }) {
                problems.append(line)
            }
        }
        out = VimOutput()
        return problems
    }
}
