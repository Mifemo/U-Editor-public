import Foundation

/// Represents a section of a merge conflict
public struct ConflictSection: Equatable, Sendable {
    public let type: ConflictType
    public let content: String
    public let lineRange: Range<Int>
    
    /// Which side of a conflict a section belongs to (ours, base, theirs) or `normal` for unconflicted text.
    public enum ConflictType: String, Equatable, Sendable {
        case ours = "ours"
        case base = "base"
        case theirs = "theirs"
        case normal = "normal"
    }
    
    public init(type: ConflictType, content: String, lineRange: Range<Int>) {
        self.type = type
        self.content = content
        self.lineRange = lineRange
    }
}

/// Parses merge conflict markers (<<<<<<, ======, >>>>>>) into structured sections
public struct Conflict3WayParser: Sendable {
    private let oursMarker = "<<<<<<<" 
    private let baseMarker = "|||||||"
    private let theirsMarker = "======="
    private let endMarker = ">>>>>>>"
    
    public init() {}
    
    /// Parse text containing merge conflict markers
    /// - Parameter text: Text with merge conflict markers
    /// - Returns: Array of ConflictSection representing the conflict structure
    public func parse(_ text: String) -> [ConflictSection] {
        var sections: [ConflictSection] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        
        var currentIndex = 0
        var lineNumber = 0
        
        while currentIndex < lines.count {
            let line = lines[currentIndex]
            
            if line.hasPrefix(oursMarker) {
                // Found start of conflict
                let startLine = lineNumber
                var oursContent: [String] = []
                var baseContent: [String] = []
                var theirsContent: [String] = []
                var hasBase = false
                
                currentIndex += 1
                lineNumber += 1
                
                // Collect "ours" section
                while currentIndex < lines.count && !lines[currentIndex].hasPrefix(baseMarker) && !lines[currentIndex].hasPrefix(theirsMarker) {
                    oursContent.append(lines[currentIndex])
                    currentIndex += 1
                    lineNumber += 1
                }
                
                // Check for base section
                if currentIndex < lines.count && lines[currentIndex].hasPrefix(baseMarker) {
                    hasBase = true
                    currentIndex += 1
                    lineNumber += 1
                    
                    while currentIndex < lines.count && !lines[currentIndex].hasPrefix(theirsMarker) {
                        baseContent.append(lines[currentIndex])
                        currentIndex += 1
                        lineNumber += 1
                    }
                }
                
                // Collect "theirs" section
                if currentIndex < lines.count && lines[currentIndex].hasPrefix(theirsMarker) {
                    currentIndex += 1
                    lineNumber += 1
                    
                    while currentIndex < lines.count && !lines[currentIndex].hasPrefix(endMarker) {
                        theirsContent.append(lines[currentIndex])
                        currentIndex += 1
                        lineNumber += 1
                    }
                }
                
                // Skip end marker
                if currentIndex < lines.count && lines[currentIndex].hasPrefix(endMarker) {
                    currentIndex += 1
                    lineNumber += 1
                }
                
                // Add sections. "ours" and "theirs" are always emitted, even when empty: a side that deleted
                // all lines is still a side of the conflict and the resolver must be able to pick it.
                sections.append(ConflictSection(
                    type: .ours,
                    content: oursContent.joined(separator: "\n"),
                    lineRange: startLine..<lineNumber
                ))
                
                if hasBase {
                    sections.append(ConflictSection(
                        type: .base,
                        content: baseContent.joined(separator: "\n"),
                        lineRange: startLine..<lineNumber
                    ))
                }
                
                sections.append(ConflictSection(
                    type: .theirs,
                    content: theirsContent.joined(separator: "\n"),
                    lineRange: startLine..<lineNumber
                ))
            } else {
                sections.append(ConflictSection(
                    type: .normal,
                    content: line,
                    lineRange: lineNumber..<(lineNumber + 1)
                ))
                currentIndex += 1
                lineNumber += 1
            }
        }
        
        return sections
    }
    
    /// Check if text contains merge conflict markers
    /// - Parameter text: Text to check
    /// - Returns: True if conflict markers found
    public func hasConflicts(_ text: String) -> Bool {
        // Markers only count at the start of a line, and a conflict needs both its opening and closing
        // marker; a lone `=======` (Markdown underline, ASCII art) is not a conflict.
        var sawStart = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix(oursMarker) { sawStart = true }
            else if sawStart && line.hasPrefix(endMarker) { return true }
        }
        return false
    }
}

#if DEBUG
/// Debug-only sample data.
extension Conflict3WayParser {
    static let testConflict = """
    print("hello")
    <<<<<<<
    print("ours version")
    ||||||| 
    print("base version")
    =======
    print("theirs version")
    >>>>>>>
    print("world")
    """
}
#endif
