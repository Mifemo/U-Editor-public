import Foundation

/// One change (hunk) of a file as a patch `git apply` accepts: Stage Change (`git apply --cached`) and Revert Change
/// (`git apply -R`) from the gutter's change markers.
enum HunkPatch {
    /// The hunk whose new-side lines contain the 0-based `line` (a pure deletion sits at the line after it).
    static func hunk(containing line: Int, in diff: FileDiff) -> DiffHunk? {
        let wanted = line + 1
        return diff.hunks.first { hunk in
            if hunk.newLineCount == 0 { return wanted == hunk.newStartLine || wanted == hunk.newStartLine + 1 }
            return wanted >= hunk.newStartLine && wanted < hunk.newStartLine + hunk.newLineCount
        }
    }

    /// A unified diff with just `hunk` for `path` (relative to the repository).
    static func patch(for hunk: DiffHunk, path: String) -> String {
        var lines = [
            "diff --git a/\(path) b/\(path)",
            "--- a/\(path)",
            "+++ b/\(path)",
            "@@ -\(hunk.oldStartLine),\(hunk.oldLineCount) +\(hunk.newStartLine),\(hunk.newLineCount) @@",
        ]
        for line in hunk.lines {
            switch line.type {
            case .added: lines.append("+" + line.content)
            case .removed: lines.append("-" + line.content)
            case .context: lines.append(" " + line.content)
            case .hunkHeader: continue
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A file diff that contains only `hunk` (for the side-by-side view).
    static func fileDiff(with hunk: DiffHunk, from diff: FileDiff) -> FileDiff {
        FileDiff(filePath: diff.filePath, oldFilePath: diff.oldFilePath, status: diff.status, hunks: [hunk],
                 isBinaryFile: diff.isBinaryFile)
    }
}
