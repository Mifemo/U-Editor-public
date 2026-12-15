import Foundation

/// Line-based diff of two texts (Swift's `CollectionDifference`, a Myers diff), used by AI edits, Local History and
/// File ▸ Compare. `fileDiff` produces the same model the Git diff view shows.
enum LineDiff {
    enum Operation: Equatable {
        case same(String)
        case removed(String)
        case added(String)
    }

    /// The lines of `text` (a trailing newline does not add an empty last line).
    static func lines(_ text: String) -> [String] {
        if text.isEmpty { return [] }
        var lines = TextFileFormat.normalizedLineEndings(text).components(separatedBy: "\n")
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        return lines
    }

    /// The edit script that turns `old` into `new`, line by line, removals before additions.
    static func operations(old: String, new: String) -> [Operation] {
        let oldLines = lines(old)
        let newLines = lines(new)
        let difference = newLines.difference(from: oldLines)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var result: [Operation] = []
        var i = 0
        var j = 0
        while i < oldLines.count || j < newLines.count {
            if i < oldLines.count, removed.contains(i) {
                result.append(.removed(oldLines[i]))
                i += 1
            } else if j < newLines.count, inserted.contains(j) {
                result.append(.added(newLines[j]))
                j += 1
            } else if i < oldLines.count, j < newLines.count {
                result.append(.same(oldLines[i]))
                i += 1
                j += 1
            } else if i < oldLines.count {
                result.append(.removed(oldLines[i]))
                i += 1
            } else {
                result.append(.added(newLines[j]))
                j += 1
            }
        }
        return result
    }

    /// The differences as hunks with `context` unchanged lines around each change.
    static func fileDiff(old: String, new: String, path: String, context: Int = 3) -> FileDiff {
        let ops = operations(old: old, new: new)
        // Old/new line number (1-based) before each operation.
        var oldNumbers: [Int] = []
        var newNumbers: [Int] = []
        var oldLine = 1
        var newLine = 1
        for op in ops {
            oldNumbers.append(oldLine)
            newNumbers.append(newLine)
            switch op {
            case .same: oldLine += 1; newLine += 1
            case .removed: oldLine += 1
            case .added: newLine += 1
            }
        }
        let changed = ops.indices.filter { if case .same = ops[$0] { return false } else { return true } }
        guard !changed.isEmpty else {
            return FileDiff(filePath: path, status: .modified, hunks: [])
        }
        // Group changes whose context overlaps.
        var groups: [ClosedRange<Int>] = []
        for index in changed {
            let range = max(0, index - context)...min(ops.count - 1, index + context)
            if let last = groups.last, range.lowerBound <= last.upperBound + 1 {
                groups[groups.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                groups.append(range)
            }
        }
        let hunks = groups.map { group -> DiffHunk in
            var lines: [DiffLine] = []
            var oldCount = 0
            var newCount = 0
            for index in group {
                switch ops[index] {
                case .same(let text):
                    lines.append(DiffLine(lineNumber: index, oldLineNumber: oldNumbers[index],
                                          newLineNumber: newNumbers[index], type: .context, content: text))
                    oldCount += 1
                    newCount += 1
                case .removed(let text):
                    lines.append(DiffLine(lineNumber: index, oldLineNumber: oldNumbers[index], type: .removed, content: text))
                    oldCount += 1
                case .added(let text):
                    lines.append(DiffLine(lineNumber: index, newLineNumber: newNumbers[index], type: .added, content: text))
                    newCount += 1
                }
            }
            let oldStart = oldNumbers[group.lowerBound]
            let newStart = newNumbers[group.lowerBound]
            return DiffHunk(oldStartLine: oldStart, oldLineCount: oldCount, newStartLine: newStart, newLineCount: newCount,
                            header: "@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@", lines: lines)
        }
        return FileDiff(filePath: path, status: .modified, hunks: hunks)
    }
}
