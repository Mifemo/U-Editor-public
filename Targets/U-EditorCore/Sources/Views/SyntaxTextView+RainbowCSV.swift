import Foundation
#if os(macOS)
import AppKit
import FormatKit

/// Rainbow CSV in text mode: each column of a delimited file gets its own foreground color. On by default;
/// `UserDefaults` key `rainbowCSVColumns` turns it off.
extension SyntaxTextView {
    static let rainbowDefaultsKey = "rainbowCSVColumns"
    private static let rainbowPalette: [NSColor] = [
        .systemBlue, .systemOrange, .systemGreen, .systemPurple, .systemTeal, .systemPink, .systemBrown, .systemIndigo,
    ]

    func applyRainbowColumns(to storage: NSTextStorage) {
        guard languageId == "csv",
              UserDefaults.standard.object(forKey: Self.rainbowDefaultsKey) as? Bool ?? true else { return }
        let text = string
        let length = (text as NSString).length
        var dialect = CSVSniffer.sniff(Data(text.utf8.prefix(65_536)))
        dialect.hasHeader = false
        for span in RainbowCSV.spans(in: text, dialect: dialect) where span.location + span.length <= length {
            let color = Self.rainbowPalette[span.column % Self.rainbowPalette.count]
            storage.addAttribute(.foregroundColor, value: color, range: NSRange(location: span.location, length: span.length))
        }
    }
}
#endif
