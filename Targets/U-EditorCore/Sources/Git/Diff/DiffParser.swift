import Foundation

// MARK: - Diff Parser

/// Parses unified diff format output into a structured model.
public struct DiffParser {
    /// Parse unified diff output and return FileDiff objects.
    public static func parse(unifiedDiffOutput: String) -> [FileDiff] {
        var diffs: [FileDiff] = []
        var currentFileParser: SingleFileDiffParser?
        
        let lines = unifiedDiffOutput.split(separator: "\n", omittingEmptySubsequences: false)
        
        for line in lines {
            let lineStr = String(line)
            
            if lineStr.hasPrefix("diff --git") {
                // Save previous file diff if any
                if var parser = currentFileParser {
                    if let fileDiff = parser.finalize() {
                        diffs.append(fileDiff)
                    }
                }
                
                // Start new file diff
                currentFileParser = SingleFileDiffParser(line: lineStr)
            } else if var parser = currentFileParser {
                parser.processLine(lineStr)
                currentFileParser = parser
            }
        }
        
        // Save final file diff
        if var parser = currentFileParser {
            if let fileDiff = parser.finalize() {
                diffs.append(fileDiff)
            }
        }
        
        return diffs
    }
}

// MARK: - Single File Diff Parser

/// Line-by-line state machine for the diff of one file: header lines, hunks, and per-line old/new numbering.
private struct SingleFileDiffParser {
    private var filePath: String?
    private var oldFilePath: String?
    private var status: StagingFile.Status = .modified
    private var hunks: [DiffHunk] = []
    private var currentHunk: DiffHunk?
    private var currentLines: [DiffLine] = []
    private var lineCounter = 0
    private var oldLine = 0   // next old-file line number inside the current hunk
    private var newLine = 0   // next new-file line number inside the current hunk
    private var isBinaryFile = false
    
    init(line: String) {
        parseGitDiffLine(line)
    }
    
    private mutating func parseGitDiffLine(_ line: String) {
        // Format: diff --git a/path b/path
        // Paths may contain spaces. When both sides are the same path (no rename), the remainder is
        // "a/<p> b/<p>" and <p> is exactly (length - 5) / 2 characters long.
        let remainder = String(line.dropFirst("diff --git ".count))
        let pathLength = (remainder.count - 5) / 2
        if remainder.count >= 5, (remainder.count - 5) % 2 == 0,
           remainder.hasPrefix("a/"), pathLength > 0 {
            let aPath = remainder.dropFirst(2).prefix(pathLength)
            let rest = remainder.dropFirst(2 + pathLength)
            if rest.hasPrefix(" b/"), String(rest.dropFirst(3)) == String(aPath) {
                self.oldFilePath = String(aPath)
                self.filePath = String(aPath)
                return
            }
        }

        let parts = line.split(separator: " ", maxSplits: 3)
        if parts.count >= 4 {
            let aPath = String(parts[2]).dropFirst() // Remove 'a/' prefix
            let bPath = String(parts[3]).dropFirst() // Remove 'b/' prefix
            
            self.filePath = String(bPath)
            self.oldFilePath = String(aPath)
        }
    }
    
    mutating func processLine(_ line: String) {
        if line.hasPrefix("diff --git") {
            // Shouldn't happen - handled by parser
            return
        } else if line.hasPrefix("index ") {
            // Parse file mode/hash changes
            parseIndexLine(line)
        } else if currentHunk == nil && line.hasPrefix("--- ") {
            // Old file marker. Only valid before the first hunk: inside a hunk a removed line whose text
            // starts with "-- " (e.g. a SQL/Lua comment) also begins with "---".
            parseOldFileLine(line)
        } else if currentHunk == nil && line.hasPrefix("+++ ") {
            // New file marker (same caveat as above).
            parseNewFileLine(line)
        } else if currentHunk == nil && line.hasPrefix("rename from ") {
            oldFilePath = String(line.dropFirst("rename from ".count))
            status = .renamed
        } else if currentHunk == nil && line.hasPrefix("rename to ") {
            filePath = String(line.dropFirst("rename to ".count))
            status = .renamed
        } else if line.hasPrefix("Binary files") {
            isBinaryFile = true
        } else if line.hasPrefix("@@") {
            // Hunk header
            saveCurrentHunk()
            currentHunk = parseHunkHeader(line)
            currentLines = []
            oldLine = currentHunk?.oldStartLine ?? 0
            newLine = currentHunk?.newStartLine ?? 0
        } else if line.hasPrefix("\\") {
            // Special marker (e.g., "\ No newline at end of file")
            // Skip these lines
        } else if currentHunk != nil {
            // Regular diff line
            parseDiffLine(line)
        }
    }
    
    private mutating func parseIndexLine(_ line: String) {
        // Format: index abc123..def456 100644
        // We can extract file mode and hash, but for now just skip
    }
    
    private mutating func parseOldFileLine(_ line: String) {
        // Format: --- a/path or --- /dev/null
        if line.contains("/dev/null") {
            status = .added
        }
    }
    
    private mutating func parseNewFileLine(_ line: String) {
        // Format: +++ b/path or +++ /dev/null
        if line.contains("/dev/null") {
            status = .deleted
        }
    }
    
    private mutating func parseDiffLine(_ line: String) {
        guard currentHunk != nil else { return }
        
        let type: DiffLine.LineType
        let content: String
        
        // Inside a hunk the first character alone decides the type; "+++"/"---" prefixes are ordinary content.
        if line.hasPrefix("+") {
            type = .added
            content = String(line.dropFirst())
        } else if line.hasPrefix("-") {
            type = .removed
            content = String(line.dropFirst())
        } else if line.hasPrefix(" ") {
            type = .context
            content = String(line.dropFirst())
        } else {
            type = .context
            content = line
        }
        
        // Old/new line numbers advance independently, starting from the hunk header.
        let oldNumber: Int? = type == .added ? nil : oldLine
        let newNumber: Int? = type == .removed ? nil : newLine
        if type != .added { oldLine += 1 }
        if type != .removed { newLine += 1 }
        
        lineCounter += 1
        let diffLine = DiffLine(
            lineNumber: lineCounter,
            oldLineNumber: oldNumber,
            newLineNumber: newNumber,
            type: type,
            content: content
        )
        
        currentLines.append(diffLine)
    }
    
    /// Compiled once; the pattern is a constant so construction cannot fail.
    private static let hunkHeaderRegex = try! NSRegularExpression(
        pattern: "@@ -(\\d+)(?:,(\\d+))? \\+(\\d+)(?:,(\\d+))? @@", options: [])

    private mutating func parseHunkHeader(_ line: String) -> DiffHunk {
        // Format: @@ -oldStart,oldCount +newStart,newCount @@
        let regex = Self.hunkHeaderRegex
        let nsString = line as NSString
        
        if let match = regex.firstMatch(in: line, options: [], range: NSRange(location: 0, length: nsString.length)) {
            let oldStart = Int(nsString.substring(with: match.range(at: 1))) ?? 1
            let oldCount = match.range(at: 2).length > 0 ? Int(nsString.substring(with: match.range(at: 2))) ?? 1 : 1
            let newStart = Int(nsString.substring(with: match.range(at: 3))) ?? 1
            let newCount = match.range(at: 4).length > 0 ? Int(nsString.substring(with: match.range(at: 4))) ?? 1 : 1
            
            return DiffHunk(
                oldStartLine: oldStart,
                oldLineCount: oldCount,
                newStartLine: newStart,
                newLineCount: newCount,
                header: line,
                lines: []
            )
        }
        
        return DiffHunk(
            oldStartLine: 0,
            oldLineCount: 0,
            newStartLine: 0,
            newLineCount: 0,
            header: line,
            lines: []
        )
    }
    
    private mutating func saveCurrentHunk() {
        guard let hunk = currentHunk, !currentLines.isEmpty else { return }
        let updatedHunk = DiffHunk(
            oldStartLine: hunk.oldStartLine,
            oldLineCount: hunk.oldLineCount,
            newStartLine: hunk.newStartLine,
            newLineCount: hunk.newLineCount,
            header: hunk.header,
            lines: currentLines
        )
        hunks.append(updatedHunk)
        currentLines = []
    }
    
    mutating func finalize() -> FileDiff? {
        saveCurrentHunk()
        
        guard let filePath = filePath else { return nil }
        
        return FileDiff(
            filePath: filePath,
            oldFilePath: oldFilePath,
            status: status,
            hunks: hunks,
            isBinaryFile: isBinaryFile
        )
    }
}

// MARK: - Gutter Marker

/// Represents a visual marker for line changes in the editor gutter.
public struct GutterMarker: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let lineNumber: Int
    public let changeType: ChangeType
    public let color: GutterColor
    
    /// Kind of change a gutter marker represents.
    public enum ChangeType: String, Sendable {
        case added
        case removed
        case modified
    }
    
    /// Marker colors: green for additions, red for deletions, yellow for modifications.
    public enum GutterColor: String, Sendable {
        case green // additions
        case red   // deletions
        case yellow // modifications
        
        public var hexColor: String {
            switch self {
            case .green:
                return "#22C55E" // Bright green
            case .red:
                return "#EF4444" // Bright red
            case .yellow:
                return "#EAB308" // Yellow-green
            }
        }
    }
    
    public init(lineNumber: Int, changeType: ChangeType, color: GutterColor = .green) {
        self.id = UUID()
        self.lineNumber = lineNumber
        self.changeType = changeType
        self.color = color
    }
}

// MARK: - Semantic Coloring for Diffs

/// Adds semantic highlighting to diff lines based on syntax.
public struct SemanticDiffer {
    /// Generate gutter markers from a file diff.
    public static func generateGutterMarkers(from fileDiff: FileDiff) -> [GutterMarker] {
        var markers: [GutterMarker] = []
        
        for hunk in fileDiff.hunks {
            for line in hunk.lines {
                let marker: GutterMarker?
                
                switch line.type {
                case .added:
                    marker = GutterMarker(
                        lineNumber: line.newLineNumber ?? 0,
                        changeType: .added,
                        color: .green
                    )
                case .removed:
                    marker = GutterMarker(
                        lineNumber: line.oldLineNumber ?? 0,
                        changeType: .removed,
                        color: .red
                    )
                case .context, .hunkHeader:
                    marker = nil
                }
                
                if let marker = marker {
                    markers.append(marker)
                }
            }
        }
        
        return markers
    }
}
