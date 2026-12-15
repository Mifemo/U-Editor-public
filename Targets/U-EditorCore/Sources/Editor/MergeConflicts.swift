import Foundation

/// Git merge-conflict blocks in a document (`<<<<<<<` … `|||||||` … `=======` … `>>>>>>>`) and their resolution.
/// Ranges are UTF-16 and cover whole lines including the line break.
enum MergeConflicts {
    struct Block: Equatable {
        /// The whole block, markers included.
        var range: NSRange
        var currentRange: NSRange
        var incomingRange: NSRange
        var current: String
        var incoming: String
        /// The common ancestor (diff3 style), if present.
        var base: String?
        var currentLabel: String
        var incomingLabel: String
    }

    enum Resolution: CaseIterable {
        case current, incoming, both, none
    }

    static func hasMarkers(_ text: String) -> Bool {
        (text as NSString).range(of: "<<<<<<< ").location != NSNotFound
            || (text as NSString).range(of: "\n<<<<<<<").location != NSNotFound
            || text.hasPrefix("<<<<<<<")
    }

    static func blocks(in text: String) -> [Block] {
        let ns = text as NSString
        var blocks: [Block] = []
        var location = 0
        enum State { case outside, current, base, incoming }
        var state = State.outside
        var start = 0, currentStart = 0, currentEnd = 0, baseStart = 0, incomingStart = 0
        var currentLabel = "", baseText: String?
        while location < ns.length {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: .newlines)
            func label(_ marker: String) -> String {
                String(content.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            }
            switch state {
            case .outside:
                if content.hasPrefix("<<<<<<<") {
                    state = .current
                    start = line.location
                    currentStart = NSMaxRange(line)
                    currentLabel = label("<<<<<<<")
                    baseText = nil
                }
            case .current:
                if content.hasPrefix("|||||||") {
                    currentEnd = line.location
                    baseStart = NSMaxRange(line)
                    state = .base
                } else if content.hasPrefix("=======") {
                    currentEnd = line.location
                    incomingStart = NSMaxRange(line)
                    state = .incoming
                }
            case .base:
                if content.hasPrefix("=======") {
                    baseText = ns.substring(with: NSRange(location: baseStart, length: line.location - baseStart))
                    incomingStart = NSMaxRange(line)
                    state = .incoming
                }
            case .incoming:
                if content.hasPrefix(">>>>>>>") {
                    let currentRange = NSRange(location: currentStart, length: currentEnd - currentStart)
                    let incomingRange = NSRange(location: incomingStart, length: line.location - incomingStart)
                    blocks.append(Block(range: NSRange(location: start, length: NSMaxRange(line) - start),
                                        currentRange: currentRange, incomingRange: incomingRange,
                                        current: ns.substring(with: currentRange),
                                        incoming: ns.substring(with: incomingRange),
                                        base: baseText, currentLabel: currentLabel, incomingLabel: label(">>>>>>>")))
                    state = .outside
                }
            }
            location = NSMaxRange(line)
        }
        return blocks
    }

    /// The text that replaces `block` for a resolution.
    static func replacement(for block: Block, _ resolution: Resolution) -> String {
        switch resolution {
        case .current: return block.current
        case .incoming: return block.incoming
        case .both:
            guard !block.current.isEmpty, !block.current.hasSuffix("\n") else { return block.current + block.incoming }
            return block.current + "\n" + block.incoming
        case .none: return ""
        }
    }

    /// `text` with `block` resolved.
    static func resolve(_ block: Block, _ resolution: Resolution, in text: String) -> String {
        (text as NSString).replacingCharacters(in: block.range, with: replacement(for: block, resolution))
    }

    /// The block containing `location`, else the next one after it, else the first.
    static func block(near location: Int, in blocks: [Block]) -> Block? {
        blocks.first { NSLocationInRange(location, $0.range) }
            ?? blocks.first { $0.range.location >= location }
            ?? blocks.first
    }
}
