import Foundation

/// The few lines of a file shown in a peek panel around a definition or reference.
struct PeekSnippet: Equatable {
    struct Line: Equatable, Identifiable {
        /// 0-based line number.
        let number: Int
        let text: String
        var id: Int { number }
    }

    let lines: [Line]
    /// The 0-based line the peek is about (drawn highlighted).
    let focusLine: Int

    /// `before` lines above and `after` lines below `line` (clamped to the file). Long lines are cut with "…" and
    /// tabs become four spaces, so the panel stays narrow.
    static func make(from fileLines: [String], line: Int, before: Int = 3, after: Int = 9,
                     maxLineLength: Int = 200) -> PeekSnippet {
        guard !fileLines.isEmpty else { return PeekSnippet(lines: [], focusLine: line) }
        let focus = min(max(line, 0), fileLines.count - 1)
        let first = max(0, focus - max(0, before))
        let last = min(fileLines.count - 1, focus + max(0, after))
        let lines = (first...last).map { number -> Line in
            var text = fileLines[number].replacingOccurrences(of: "\t", with: "    ")
            if text.hasSuffix("\r") { text.removeLast() }
            if text.count > maxLineLength { text = String(text.prefix(maxLineLength - 1)) + "…" }
            return Line(number: number, text: text)
        }
        return PeekSnippet(lines: lines, focusLine: focus)
    }
}

/// Where Peek Definition or Peek References found something: the places, with the lines of their files.
struct PeekResults: Identifiable {
    struct Item: Identifiable {
        let id = UUID()
        let location: LocationTarget
        /// All lines of the file (shared between the items of one file).
        let fileLines: [String]

        var fileName: String { (location.path as NSString).lastPathComponent }
        var snippet: PeekSnippet { PeekSnippet.make(from: fileLines, line: location.line) }
    }

    let id = UUID()
    /// "Definition of foo" / "References to foo".
    let title: String
    let items: [Item]

    /// Reads each file once; the active file comes from `activeText` (it may have unsaved edits).
    init(title: String, locations: [LocationTarget], activePath: String?, activeText: String) {
        self.title = title
        var cache: [String: [String]] = [:]
        if let activePath { cache[activePath] = activeText.components(separatedBy: "\n") }
        items = locations.map { location in
            if cache[location.path] == nil {
                cache[location.path] = (try? String(contentsOfFile: location.path, encoding: .utf8))?
                    .components(separatedBy: "\n") ?? []
            }
            return Item(location: location, fileLines: cache[location.path] ?? [])
        }
    }
}
