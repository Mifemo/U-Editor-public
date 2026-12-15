import Foundation

/// Adds calculation results to Markdown before it is rendered in the preview:
/// `3 * 4 =` becomes `3 * 4 = **12**`, calc block lines get `→ result`, table formulas show their values.
enum CalcPreview {
    static func transform(_ markdown: String, options: CalcOptions) -> String {
        guard options.enabled else { return markdown }
        let annotations = CalcAnalyzer.annotations(for: markdown, languageId: "markdown", options: options)
        guard !annotations.isEmpty else { return markdown }
        let byLine = Dictionary(grouping: annotations, by: \.line)
        let lines = CalcAnalyzer.splitLines(markdown)
        var output: [String] = []
        var index = 0
        var inCalcBlock = false
        var fence: String?

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)

            if let currentFence = fence {
                if trimmed.hasPrefix(currentFence) {
                    fence = nil
                    inCalcBlock = false
                    output.append(line.text)
                } else if inCalcBlock, let notes = byLine[line.number] {
                    let suffix = notes.map { note in
                        note.kind == .error ? "⚠︎ \(note.text)" : "→ \(note.text)"
                    }.joined(separator: "  ")
                    let padded = line.text.padding(toLength: max(line.text.count + 2, 28), withPad: " ", startingAt: 0)
                    output.append(padded + suffix)
                } else {
                    output.append(line.text)
                }
                index += 1
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                let info = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
                inCalcBlock = options.blocks && ["calc", "calculate", "math-calc"].contains(info)
                output.append(line.text)
                index += 1
                continue
            }

            // Tables with formulas
            if options.tables, trimmed.hasPrefix("|"), index + 1 < lines.count,
               CalcAnalyzer.isTableSeparator(lines[index + 1].text) {
                var end = index + 2
                while end < lines.count, lines[end].text.trimmingCharacters(in: .whitespaces).hasPrefix("|") { end += 1 }
                let tableLines = lines[index..<end].map(\.text)
                let hasFormula = lines[(index + 2)..<end].contains { byLine[$0.number]?.isEmpty == false }
                output += hasFormula ? TableCalculator.replacingFormulas(inTableLines: tableLines, options: options) : tableLines
                index = end
                continue
            }

            if let notes = byLine[line.number] {
                var text = line.text as NSString
                for note in notes.sorted(by: { $0.location > $1.location }) {
                    let offset = min(max(0, note.location - line.start), text.length)
                    switch note.kind {
                    case .inline:
                        text = text.replacingCharacters(in: NSRange(location: offset, length: 0), with: " **\(note.text)**") as NSString
                    case .value:
                        text = text.replacingCharacters(in: NSRange(location: offset, length: 0), with: " → **\(note.text)**") as NSString
                    case .table, .error:
                        break
                    }
                }
                output.append(text as String)
            } else {
                output.append(line.text)
            }
            index += 1
        }
        return output.joined(separator: "\n")
    }
}
