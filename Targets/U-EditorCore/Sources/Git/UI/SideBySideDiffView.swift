import SwiftUI

/// Side-by-side diff view for detailed line-by-line comparison.
/// Shows original on the left, modified on the right.
struct SideBySideDiffView: View {
    let fileDiff: FileDiff
    @State private var scrollOffset: CGPoint = .zero
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // File header
            HStack(spacing: 8) {
                Image(systemName: "doc.text.fill")
                    .foregroundColor(.secondary)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileDiff.filePath)
                        .font(.system(.headline, design: .monospaced))
                    
                    let addedCount = fileDiff.hunks.flatMap { $0.lines }.filter { $0.type == .added }.count
                    let removedCount = fileDiff.hunks.flatMap { $0.lines }.filter { $0.type == .removed }.count
                    
                    HStack(spacing: 16) {
                        Text("Status: \(fileDiff.status.rawValue)")
                            .font(.callout)
                        
                        if addedCount > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.green)
                                Text("\(addedCount)")
                            }
                            .font(.callout)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text("^[\(addedCount) line](inflect: true) added"))
                        }
                        
                        if removedCount > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                                Text("\(removedCount)")
                            }
                            .font(.callout)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text("^[\(removedCount) line](inflect: true) removed"))
                        }
                    }
                    .foregroundColor(.secondary)
                }
                
                Spacer()
            }
            .padding()
            .background(Color(.gray).opacity(0.2))
            
            Divider()
            
            // Column headers
            HStack(spacing: 0) {
                VStack(alignment: .center) {
                    Text("BEFORE")
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color(.gray).opacity(0.2))
                
                Divider()
                
                VStack(alignment: .center) {
                    Text("AFTER")
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color(.gray).opacity(0.2))
            }
            .foregroundColor(.secondary)
            
            Divider()
            
            // Diff content
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(fileDiff.hunks, id: \.self) { hunk in
                        SideBySideHunkView(hunk: hunk)
                    }
                }
            }
        }
        .background(Color(.white).opacity(0.01))
    }
}

// MARK: - Side-by-Side Hunk View

/// One hunk rendered in two columns.
private struct SideBySideHunkView: View {
    let hunk: DiffHunk
    
    // Partition lines into left (old) and right (new)
    var lineMapping: [(old: DiffLine?, new: DiffLine?)] {
        var result: [(old: DiffLine?, new: DiffLine?)] = []
        var oldIndex = 0
        var newIndex = 0
        
        let oldLines = hunk.lines.filter { $0.type == .removed || $0.type == .context }
        let newLines = hunk.lines.filter { $0.type == .added || $0.type == .context }
        
        while oldIndex < oldLines.count || newIndex < newLines.count {
            let oldLine = oldIndex < oldLines.count ? oldLines[oldIndex] : nil
            let newLine = newIndex < newLines.count ? newLines[newIndex] : nil
            
            result.append((oldLine, newLine))
            
            if oldLine != nil { oldIndex += 1 }
            if newLine != nil { newIndex += 1 }
        }
        
        return result
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Hunk header
            HStack(spacing: 0) {
                Text(hunk.header)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                
                Spacer()
            }
            .background(Color.blue.opacity(0.1))
            
            Divider()
            
            // Line pairs
            ForEach(Array(lineMapping.enumerated()), id: \.offset) { index, mapping in
                HStack(spacing: 0) {
                    // Left side (old)
                    if let oldLine = mapping.old {
                        SideDiffLineView(line: oldLine, side: .left)
                            .frame(maxWidth: .infinity)
                    } else {
                        EmptyView()
                            .frame(maxWidth: .infinity)
                            .background(Color(.white).opacity(0.01))
                    }
                    
                    Divider()
                    
                    // Right side (new)
                    if let newLine = mapping.new {
                        SideDiffLineView(line: newLine, side: .right)
                            .frame(maxWidth: .infinity)
                    } else {
                        EmptyView()
                            .frame(maxWidth: .infinity)
                            .background(Color(.white).opacity(0.01))
                    }
                }
                .frame(height: 20)
                
                if index < lineMapping.count - 1 {
                    Divider()
                }
            }
        }
    }
}

// MARK: - Side Diff Line View

/// Left (old) or right (new) column.
private enum DiffSide {
    case left
    case right
}

/// One line of a column.
private struct SideDiffLineView: View {
    let line: DiffLine
    let side: DiffSide
    
    var backgroundColor: Color {
        switch line.type {
        case .added:
            return Color.green.opacity(0.15)
        case .removed:
            return Color.red.opacity(0.15)
        case .context:
            return Color(.white)
        case .hunkHeader:
            return .clear.opacity(0.01)
        }
    }
    
    var textColor: Color {
        switch line.type {
        case .added:
            return .green
        case .removed:
            return .red
        case .context:
            return .primary
        case .hunkHeader:
            return .blue
        }
    }
    
    var body: some View {
        HStack(spacing: 0) {
            // Line number
            Text("\(line.lineNumber)")
                .font(.caption.monospaced())
                .foregroundColor(.secondary)
                .frame(width: 30, alignment: .trailing)
                .padding(.trailing, 4)
            
            // Content
            Text(line.content)
                .font(.callout.monospaced())
                .foregroundColor(textColor)
                .truncationMode(.tail)
                .lineLimit(1)
            
            Spacer()
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(backgroundColor)
    }
}

// MARK: - Preview

#if DEBUG
/// Xcode canvas preview.
struct SideBySideDiffView_Previews: PreviewProvider {
    static var previews: some View {
        let hunk = DiffHunk(
            oldStartLine: 1,
            oldLineCount: 3,
            newStartLine: 1,
            newLineCount: 4,
            header: "@@ -1,3 +1,4 @@ Main heading",
            lines: [
                DiffLine(lineNumber: 1, type: .context, content: "# Title"),
                DiffLine(lineNumber: 2, type: .removed, content: "Old line"),
                DiffLine(lineNumber: 2, type: .added, content: "New line"),
                DiffLine(lineNumber: 3, type: .added, content: "Extra line"),
                DiffLine(lineNumber: 4, type: .context, content: "Bottom"),
            ]
        )
        
        let fileDiff = FileDiff(
            filePath: "README.md",
            status: .modified,
            hunks: [hunk]
        )
        
        SideBySideDiffView(fileDiff: fileDiff)
    }
}
#endif
