import Foundation

/// A color literal found in CSS-like text (`#fff`, `#1a2b3c`, `#1a2b3c80`, `rgb(…)`, `rgba(…)`).
struct ColorLiteral: Equatable, Sendable {
    /// UTF-16 range of the literal in the text.
    var range: NSRange
    /// 0...1 each.
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
}

/// Finds color literals so the editor can draw a small swatch next to them.
enum ColorSwatches {
    private static let hexPattern = "#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})(?![0-9a-zA-Z_-])"
    private static let rgbPattern = "rgba?\\(\\s*([0-9.]+)(%?)\\s*[, ]\\s*([0-9.]+)(%?)\\s*[, ]\\s*([0-9.]+)(%?)\\s*(?:[,/]\\s*([0-9.]+)(%?)\\s*)?\\)"

    /// All color literals in `text`, in order.
    static func find(in text: String) -> [ColorLiteral] {
        guard let hex = try? NSRegularExpression(pattern: hexPattern),
              let rgb = try? NSRegularExpression(pattern: rgbPattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var result: [ColorLiteral] = []
        for match in hex.matches(in: text, range: full) {
            if let color = parseHex(ns.substring(with: match.range(at: 1)), range: match.range) { result.append(color) }
        }
        for match in rgb.matches(in: text, range: full) {
            func number(_ index: Int) -> (Double, Bool)? {
                let r = match.range(at: index)
                guard r.location != NSNotFound, let value = Double(ns.substring(with: r)) else { return nil }
                let percentRange = match.range(at: index + 1)
                let isPercent = percentRange.location != NSNotFound && percentRange.length > 0
                return (value, isPercent)
            }
            guard let r = number(1), let g = number(3), let b = number(5) else { continue }
            func channel(_ value: (Double, Bool)) -> Double { min(max(value.1 ? value.0 / 100 : value.0 / 255, 0), 1) }
            var alpha = 1.0
            if let a = number(7) { alpha = min(max(a.1 ? a.0 / 100 : a.0, 0), 1) }
            result.append(ColorLiteral(range: match.range, red: channel(r), green: channel(g), blue: channel(b), alpha: alpha))
        }
        return result.sorted { $0.range.location < $1.range.location }
    }

    /// `digits` is the part after `#`: 3, 4, 6 or 8 hex digits.
    static func parseHex(_ digits: String, range: NSRange) -> ColorLiteral? {
        var chars = Array(digits)
        if chars.count == 3 || chars.count == 4 { chars = chars.flatMap { [$0, $0] } }
        guard chars.count == 6 || chars.count == 8 else { return nil }
        var values: [Double] = []
        var index = 0
        while index < chars.count {
            guard let byte = UInt8(String(chars[index...index + 1]), radix: 16) else { return nil }
            values.append(Double(byte) / 255)
            index += 2
        }
        return ColorLiteral(range: range, red: values[0], green: values[1], blue: values[2], alpha: values.count == 4 ? values[3] : 1)
    }
}
