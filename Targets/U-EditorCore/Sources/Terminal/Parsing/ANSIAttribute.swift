import SwiftUI

/// Represents a single ANSI attribute (color, bold, italic, etc.)
enum ANSIAttribute: Sendable, Equatable {
    case foregroundColor(ANSIColor)
    case backgroundColor(ANSIColor)
    case bold
    case dim
    case italic
    case underline
    case blink
    case reverse
    case hidden
    case strikethrough

    /// Applies the attribute to SwiftUI Text
    func apply(to text: Text) -> Text {
        switch self {
        case .foregroundColor(let color):
            return text.foregroundColor(color.swiftUIColor)
        case .backgroundColor(let color):
            _ = color
            return text
        case .bold:
            return text.fontWeight(.bold)
        case .dim:
            return text
        case .italic:
            return text.italic()
        case .underline:
            return text.underline()
        case .blink, .hidden:
            return text  // Not supported in SwiftUI
        case .reverse:
            return text  // Would need custom background
        case .strikethrough:
            return text.strikethrough()
        }
    }
}

/// ANSI color representation (supports 16, 256, and RGB modes)
enum ANSIColor: Sendable, Equatable {
    case index(UInt8)           // 0-255: indexed color
    case rgb(UInt8, UInt8, UInt8)  // 24-bit RGB

    // MARK: - Standard 16-Color Names

    static let black = ANSIColor.index(0)
    static let red = ANSIColor.index(1)
    static let green = ANSIColor.index(2)
    static let yellow = ANSIColor.index(3)
    static let blue = ANSIColor.index(4)
    static let magenta = ANSIColor.index(5)
    static let cyan = ANSIColor.index(6)
    static let white = ANSIColor.index(7)

    static let brightBlack = ANSIColor.index(8)
    static let brightRed = ANSIColor.index(9)
    static let brightGreen = ANSIColor.index(10)
    static let brightYellow = ANSIColor.index(11)
    static let brightBlue = ANSIColor.index(12)
    static let brightMagenta = ANSIColor.index(13)
    static let brightCyan = ANSIColor.index(14)
    static let brightWhite = ANSIColor.index(15)

    /// Converts to SwiftUI Color
    var swiftUIColor: Color {
        switch self {
        case .index(let idx):
            return colorFromIndex(Int(idx))
        case .rgb(let r, let g, let b):
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }
    }

    /// Maps color index to SwiftUI Color
    private func colorFromIndex(_ idx: Int) -> Color {
        switch idx {
        case 0: return Color(red: 0, green: 0, blue: 0)           // Black
        case 1: return Color(red: 0.8, green: 0, blue: 0)         // Red
        case 2: return Color(red: 0, green: 0.8, blue: 0)         // Green
        case 3: return Color(red: 0.8, green: 0.8, blue: 0)       // Yellow
        case 4: return Color(red: 0, green: 0, blue: 0.8)         // Blue
        case 5: return Color(red: 0.8, green: 0, blue: 0.8)       // Magenta
        case 6: return Color(red: 0, green: 0.8, blue: 0.8)       // Cyan
        case 7: return Color(red: 0.8, green: 0.8, blue: 0.8)     // White
        case 8: return Color(red: 0.4, green: 0.4, blue: 0.4)     // Bright Black
        case 9: return Color(red: 1, green: 0, blue: 0)           // Bright Red
        case 10: return Color(red: 0, green: 1, blue: 0)          // Bright Green
        case 11: return Color(red: 1, green: 1, blue: 0)          // Bright Yellow
        case 12: return Color(red: 0, green: 0, blue: 1)          // Bright Blue
        case 13: return Color(red: 1, green: 0, blue: 1)          // Bright Magenta
        case 14: return Color(red: 0, green: 1, blue: 1)          // Bright Cyan
        case 15: return Color(red: 1, green: 1, blue: 1)          // Bright White
        default:
            // 216-color cube for indices 16-231
            if idx >= 16 && idx <= 231 {
                let idx = idx - 16
                let r = UInt8((idx / 36) * 51)
                let g = UInt8(((idx / 6) % 6) * 51)
                let b = UInt8((idx % 6) * 51)
                return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
            }
            // Grayscale for indices 232-255
            if idx >= 232 && idx <= 255 {
                let gray = UInt8(8 + (idx - 232) * 10)
                return Color(red: Double(gray) / 255, green: Double(gray) / 255, blue: Double(gray) / 255)
            }
            return Color.white
        }
    }
}

/// Represents formatted text with ANSI attributes
struct FormattedSegment: Sendable {
    let text: String
    let attributes: [ANSIAttribute]
}
