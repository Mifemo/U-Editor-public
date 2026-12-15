import Foundation

/// Parses ANSI escape sequences and produces formatted text segments
struct ANSIParser: Sendable {
    /// Parser states: plain text, after ESC, inside a CSI sequence.
    private enum State: Sendable {
        case normal
        case escape
        case csi
    }

    /// Parses ANSI-formatted text and returns formatted segments
    static func parse(_ text: String) -> [FormattedSegment] {
        var result: [FormattedSegment] = []
        var currentText = ""
        var currentAttributes: [ANSIAttribute] = []
        var state = State.normal
        var sequence = ""

        for char in text {
            switch state {
            case .normal:
                if char == "\u{1B}" {  // ESC
                    if !currentText.isEmpty {
                        result.append(FormattedSegment(text: currentText, attributes: currentAttributes))
                        currentText = ""
                    }
                    state = .escape
                    sequence = ""
                } else {
                    currentText.append(char)
                }

            case .escape:
                if char == "[" {
                    state = .csi
                    sequence = ""
                } else {
                    state = .normal
                    currentText.append(char)
                }

            case .csi:
                sequence.append(char)
                // A CSI sequence ends with a "final byte" in 0x40...0x7E (any letter, `@`, `~`, ...).
                // Parameter and intermediate bytes (digits, `;`, `?`, space, ...) come before it.
                if let ascii = char.asciiValue, (0x40...0x7E).contains(ascii) {
                    state = .normal
                    if char == "m" {  // SGR (Select Graphic Rendition)
                        let codes = parseSGRCodes(sequence.dropLast())  // Remove 'm'
                        applyAttributes(&currentAttributes, codes)
                    }
                    // Every other CSI command (cursor movement, erase, modes such as `?25l`) is dropped.
                    sequence = ""
                }
            }
        }

        // Append any remaining text
        if !currentText.isEmpty {
            result.append(FormattedSegment(text: currentText, attributes: currentAttributes))
        }

        return result
    }

    /// Strips all ANSI escape sequences from text
    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{1B}\\[[0-9;]*m",
            with: "",
            options: .regularExpression
        )
    }

    // MARK: - Private

    /// Splits the parameters of an SGR sequence. An empty parameter list (`ESC[m`) means reset, like `0`.
    private static func parseSGRCodes(_ sequence: Substring) -> [Int] {
        if sequence.isEmpty { return [0] }
        // Empty fields between semicolons (`ESC[;31m`) count as 0 per ECMA-48.
        return sequence.split(separator: ";", omittingEmptySubsequences: false).map { Int(String($0)) ?? 0 }
    }

    /// Replaces the current foreground/background color with `new` (a text only has one of each).
    private static func setColor(_ attributes: inout [ANSIAttribute], foreground: Bool, _ color: ANSIColor) {
        attributes.removeAll { attribute in
            switch attribute {
            case .foregroundColor: return foreground
            case .backgroundColor: return !foreground
            default: return false
            }
        }
        attributes.append(foreground ? .foregroundColor(color) : .backgroundColor(color))
    }

    /// Adds a style attribute once.
    private static func add(_ attributes: inout [ANSIAttribute], _ attribute: ANSIAttribute) {
        if !attributes.contains(attribute) { attributes.append(attribute) }
    }

    /// Applies SGR codes to the current attribute list.
    ///
    /// Handles reset (0), styles (1-9) and their "off" codes (22-29), 16 colors (30-37, 40-47, 90-97, 100-107),
    /// default colors (39, 49) and extended colors `38/48;5;n` (256 colors) and `38/48;2;r;g;b` (true color).
    /// Out-of-range color components are clamped instead of trapping.
    private static func applyAttributes(_ attributes: inout [ANSIAttribute], _ codes: [Int]) {
        func clamp(_ value: Int) -> UInt8 { UInt8(clamping: max(0, value)) }

        var i = 0
        while i < codes.count {
            let code = codes[i]

            switch code {
            case 0: attributes.removeAll()

            case 1: add(&attributes, .bold)
            case 2: add(&attributes, .dim)
            case 3: add(&attributes, .italic)
            case 4: add(&attributes, .underline)
            case 5: add(&attributes, .blink)
            case 7: add(&attributes, .reverse)
            case 8: add(&attributes, .hidden)
            case 9: add(&attributes, .strikethrough)

            case 22: attributes.removeAll { $0 == .bold || $0 == .dim }
            case 23: attributes.removeAll { $0 == .italic }
            case 24: attributes.removeAll { $0 == .underline }
            case 25: attributes.removeAll { $0 == .blink }
            case 27: attributes.removeAll { $0 == .reverse }
            case 28: attributes.removeAll { $0 == .hidden }
            case 29: attributes.removeAll { $0 == .strikethrough }

            case 30...37: setColor(&attributes, foreground: true, .index(UInt8(code - 30)))
            case 90...97: setColor(&attributes, foreground: true, .index(UInt8(code - 90 + 8)))
            case 40...47: setColor(&attributes, foreground: false, .index(UInt8(code - 40)))
            case 100...107: setColor(&attributes, foreground: false, .index(UInt8(code - 100 + 8)))

            case 39: attributes.removeAll { if case .foregroundColor = $0 { return true } else { return false } }
            case 49: attributes.removeAll { if case .backgroundColor = $0 { return true } else { return false } }

            case 38, 48:
                let isForeground = code == 38
                if i + 2 < codes.count && codes[i + 1] == 5 {
                    // 256-color mode: 38;5;n
                    setColor(&attributes, foreground: isForeground, .index(clamp(codes[i + 2])))
                    i += 2
                } else if i + 4 < codes.count && codes[i + 1] == 2 {
                    // True color: 38;2;r;g;b
                    setColor(&attributes, foreground: isForeground,
                             .rgb(clamp(codes[i + 2]), clamp(codes[i + 3]), clamp(codes[i + 4])))
                    i += 4
                }

            default:
                break
            }

            i += 1
        }
    }
}
