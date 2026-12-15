import Foundation

/// Text drawn after the end of a line, from several sources (code lens, inlay hints, values of a paused program).
enum LineAnnotations {
    /// One text per 0-based line: the texts of all `layers` for that line, in layer order, joined by `separator`.
    static func merge(_ layers: [[Int: String]], separator: String = "   ") -> [Int: String] {
        let used = layers.filter { !$0.isEmpty }
        if used.count <= 1 { return used.first ?? [:] }
        var result: [Int: String] = [:]
        for layer in used {
            for (line, text) in layer where !text.isEmpty {
                if let existing = result[line] {
                    result[line] = existing + separator + text
                } else {
                    result[line] = text
                }
            }
        }
        return result
    }
}
