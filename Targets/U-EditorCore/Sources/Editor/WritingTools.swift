import Foundation

// Pure helpers for writing: footnotes, writing goals, style check, daily notes and templates, and the focus ranges
// (sentence, paragraph) of Focus mode.

// MARK: - Footnotes

/// Markdown footnotes: `[^1]` references and `[^1]: text` definitions.
enum Footnotes {
    private static let reference = try! NSRegularExpression(pattern: #"\[\^([^\]\s]+)\](?!:)"#)
    private static let definition = try! NSRegularExpression(pattern: #"(?m)^\[\^([^\]\s]+)\]:"#)

    /// The labels used so far (references and definitions).
    static func labels(in text: String) -> Set<String> {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        return Set((reference.matches(in: text, range: all) + definition.matches(in: text, range: all))
            .map { ns.substring(with: $0.range(at: 1)) })
    }

    /// The next free number label.
    static func nextLabel(in text: String) -> String {
        let numbers = labels(in: text).compactMap(Int.init)
        return String((numbers.max() ?? 0) + 1)
    }

    /// Insert Footnote: `[^n]` at `location` (replacing nothing) and `[^n]: ` at the end of the document; the caret
    /// goes to the definition.
    static func insertEdit(at location: Int, in text: String) -> (text: String, caret: Int) {
        let label = nextLabel(in: text)
        let ns = text as NSString
        let referenceText = "[^\(label)]"
        var updated = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: referenceText)
        if !updated.hasSuffix("\n") { updated += "\n" }
        let lastLineIsDefinition: Bool = {
            let lines = updated.components(separatedBy: "\n").dropLast()
            return lines.last.map { $0.hasPrefix("[^") && $0.contains("]:") } ?? false
        }()
        updated += (lastLineIsDefinition ? "" : "\n") + "[^\(label)]: "
        return (updated, (updated as NSString).length)
    }

    /// The matching definition for a reference at `location`, or the first reference for a definition there.
    static func counterpart(at location: Int, in text: String) -> NSRange? {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        if let ref = reference.matches(in: text, range: all).first(where: { NSLocationInRange(location, $0.range) }) {
            let label = ns.substring(with: ref.range(at: 1))
            return definition.matches(in: text, range: all).first { ns.substring(with: $0.range(at: 1)) == label }?.range
        }
        let line = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        if let def = definition.matches(in: text, range: line).first {
            let label = ns.substring(with: def.range(at: 1))
            return reference.matches(in: text, range: all).first { ns.substring(with: $0.range(at: 1)) == label }?.range
        }
        return nil
    }
}

// MARK: - Writing goal

enum WritingGoal {
    /// `goal: 1000` (or `wordgoal:` / `word-goal:`) in the front matter.
    static func goal(in text: String) -> Int? {
        guard let range = NoteLinks.frontMatterRange(in: text) else { return nil }
        for line in (text as NSString).substring(with: range).components(separatedBy: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard parts.count == 2, ["goal", "wordgoal", "word-goal", "word_goal"].contains(parts[0]) else { continue }
            if let value = Int(parts[1].filter(\.isNumber)), value > 0 { return value }
        }
        return nil
    }

    /// Words outside front matter, code blocks and Markdown markup.
    static func wordCount(_ text: String) -> Int {
        var body = text
        if let range = NoteLinks.frontMatterRange(in: text) {
            body = (text as NSString).substring(from: NSMaxRange(range))
        }
        var count = 0
        var inFence = false
        for line in body.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inFence.toggle(); continue }
            if inFence { continue }
            count += trimmed.split(whereSeparator: { $0.isWhitespace }).filter { word in
                word.contains { $0.isLetter || $0.isNumber }
            }.count
        }
        return count
    }

    /// "350 / 1,000 words (35 %)".
    static func progressText(words: Int, goal: Int) -> String {
        let percent = min(999, Int((Double(words) / Double(goal) * 100).rounded()))
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let w = formatter.string(from: NSNumber(value: words)) ?? "\(words)"
        let g = formatter.string(from: NSNumber(value: goal)) ?? "\(goal)"
        return "\(w) / \(g) words (\(percent) %)"
    }
}

// MARK: - Style check

/// An iA Writer–style check: filler words, weak adverbs, cliches and repeated words, in English and German.
enum StyleCheck {
    enum Kind: String, Sendable { case filler, adverb, cliche, repetition }

    struct Issue: Equatable, Sendable {
        var range: NSRange
        var kind: Kind
        var message: String
    }

    static let fillers: Set<String> = [
        "actually", "basically", "just", "really", "very", "quite", "simply", "literally", "totally", "somewhat",
        "rather", "pretty", "kind of", "sort of", "in order to", "eigentlich", "halt", "eben", "wirklich", "sehr",
        "ziemlich", "irgendwie", "quasi", "sozusagen", "durchaus", "gewissermaßen", "einfach", "ja", "mal",
    ]
    static let cliches: Set<String> = [
        "at the end of the day", "think outside the box", "low-hanging fruit", "game changer", "game-changer",
        "needless to say", "last but not least", "in a nutshell", "it goes without saying", "at this point in time",
        "am ende des tages", "nach wie vor", "in keinster weise", "das a und o",
        "über den tellerrand", "im großen und ganzen",
    ]
    /// -ly adverbs that are usually fine.
    static let allowedLyWords: Set<String> = [
        "only", "family", "early", "daily", "reply", "apply", "supply", "fly", "july", "italy", "holy", "ugly",
        "belly", "jelly", "rely", "lonely", "friendly", "likely", "unlikely", "monthly", "weekly", "yearly",
        "silly", "assembly", "anomaly", "butterfly", "imply", "multiply", "ally", "rally", "bully", "fully",
    ]

    static func issues(in text: String) -> [Issue] {
        let ns = text as NSString
        let excluded = ProtectedRanges.ranges(in: text)
        func isExcluded(_ range: NSRange) -> Bool { excluded.contains { NSIntersectionRange($0, range).length > 0 } }
        var result: [Issue] = []
        let lower = text.lowercased() as NSString

        for phrase in fillers.union(cliches) where phrase.contains(" ") {
            var search = NSRange(location: 0, length: lower.length)
            while true {
                let found = lower.range(of: phrase, options: [], range: search)
                guard found.location != NSNotFound else { break }
                if isWordBoundary(lower, found) && !isExcluded(found) {
                    let kind: Kind = cliches.contains(phrase) ? .cliche : .filler
                    result.append(Issue(range: found, kind: kind, message: message(kind, ns.substring(with: found))))
                }
                let next = NSMaxRange(found)
                search = NSRange(location: next, length: lower.length - next)
            }
        }

        let word = try! NSRegularExpression(pattern: #"[\p{L}][\p{L}'’-]*"#)
        var previous: (word: String, range: NSRange)?
        for match in word.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let range = match.range
            let token = ns.substring(with: range)
            let lowered = token.lowercased()
            if isExcluded(range) { previous = nil; continue }
            if fillers.contains(lowered) {
                result.append(Issue(range: range, kind: .filler, message: message(.filler, token)))
            } else if lowered.count > 4, lowered.hasSuffix("ly"), !allowedLyWords.contains(lowered) {
                result.append(Issue(range: range, kind: .adverb, message: message(.adverb, token)))
            }
            if let previous, previous.word == lowered, lowered.count > 1 {
                let between = ns.substring(with: NSRange(location: NSMaxRange(previous.range),
                                                         length: range.location - NSMaxRange(previous.range)))
                if between.allSatisfy({ $0 == " " || $0 == "\t" }) {
                    result.append(Issue(range: range, kind: .repetition, message: message(.repetition, token)))
                }
            }
            previous = (lowered, range)
        }
        return result.sorted { $0.range.location < $1.range.location }
    }

    static func message(_ kind: Kind, _ text: String) -> String {
        switch kind {
        case .filler: return "Style: “\(text)” is a filler word."
        case .adverb: return "Style: “\(text)” — consider a stronger verb instead of the adverb."
        case .cliche: return "Style: “\(text)” is a cliché."
        case .repetition: return "Style: “\(text)” is repeated."
        }
    }

    private static func isWordBoundary(_ ns: NSString, _ range: NSRange) -> Bool {
        func isLetter(_ index: Int) -> Bool {
            guard index >= 0, index < ns.length, let scalar = UnicodeScalar(ns.character(at: index)) else { return false }
            return CharacterSet.letters.contains(scalar)
        }
        return !isLetter(range.location - 1) && !isLetter(NSMaxRange(range))
    }
}

// MARK: - Daily notes and templates

enum NoteTemplates {
    /// `{{date}}`, `{{time}}`, `{{datetime}}`, `{{title}}`, `{{weekday}}`, `{{year}}` and `{{date:FORMAT}}`
    /// (a `DateFormatter` pattern) replaced.
    static func expand(_ template: String, title: String, date: Date, locale: Locale = .current,
                       timeZone: TimeZone = .current) -> String {
        func format(_ pattern: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
        var result = template
        let custom = try! NSRegularExpression(pattern: #"\{\{date:([^}]+)\}\}"#)
        for match in custom.matches(in: result, range: NSRange(location: 0, length: (result as NSString).length)).reversed() {
            let pattern = (result as NSString).substring(with: match.range(at: 1))
            result = (result as NSString).replacingCharacters(in: match.range, with: format(pattern))
        }
        let replacements = [
            "{{date}}": format("yyyy-MM-dd"), "{{time}}": format("HH:mm"), "{{datetime}}": format("yyyy-MM-dd HH:mm"),
            "{{weekday}}": format("EEEE"), "{{year}}": format("yyyy"), "{{title}}": title,
        ]
        for (key, value) in replacements { result = result.replacingOccurrences(of: key, with: value) }
        return result
    }

    /// The daily note's path: `<folder>/<yyyy-MM-dd>.md`.
    static func dailyNotePath(folder: String, date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return (folder as NSString).appendingPathComponent(formatter.string(from: date) + ".md")
    }

    static let defaultDailyTemplate = "# {{weekday}}, {{date}}\n\n## Tasks\n\n- [ ] \n\n## Notes\n\n"

    /// Template files (Markdown and text) in `folder`, sorted by name.
    static func templates(in folder: String) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { ["md", "markdown", "txt", "tex", "html"].contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { (folder as NSString).appendingPathComponent($0) }
    }
}

// MARK: - Focus ranges

enum FocusRanges {
    /// The paragraph (run of non-blank lines) around `location`.
    static func paragraph(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        let caret = min(location, ns.length)
        func isBlank(_ range: NSRange) -> Bool {
            ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var first = ns.lineRange(for: NSRange(location: caret, length: 0))
        if isBlank(first) { return first }
        var last = first
        while first.location > 0 {
            let previous = ns.lineRange(for: NSRange(location: first.location - 1, length: 0))
            if isBlank(previous) { break }
            first = previous
        }
        while NSMaxRange(last) < ns.length {
            let next = ns.lineRange(for: NSRange(location: NSMaxRange(last), length: 0))
            if isBlank(next) { break }
            last = next
        }
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }

    /// The sentence around `location` inside its paragraph (ends at . ! ? … followed by a space or line end).
    static func sentence(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        let paragraph = paragraph(at: location, in: text)
        guard paragraph.length > 0 else { return paragraph }
        let caret = min(max(location, paragraph.location), NSMaxRange(paragraph))
        func isEnd(_ index: Int) -> Bool {
            guard index >= paragraph.location, index < NSMaxRange(paragraph) else { return false }
            let c = ns.character(at: index)
            guard c == 46 || c == 33 || c == 63 || c == 0x2026 else { return false }
            let next = index + 1
            return next >= NSMaxRange(paragraph) || [32, 10, 9].contains(ns.character(at: next))
        }
        var start = caret
        while start > paragraph.location, !isEnd(start - 1) { start -= 1 }
        while start < NSMaxRange(paragraph), [32, 10, 9].contains(ns.character(at: start)) { start += 1 }
        var end = caret
        while end < NSMaxRange(paragraph), !isEnd(end) { end += 1 }
        if end < NSMaxRange(paragraph) { end += 1 }
        return NSRange(location: min(start, end), length: max(0, end - start))
    }
}

extension StyleCheck {
    /// The issues as information-level diagnostics (underlined in the editor, listed under Issues).
    static func diagnostics(in text: String) -> [Diagnostic] {
        let ns = text as NSString
        var lineStarts: [Int] = [0]
        for index in 0..<ns.length where ns.character(at: index) == 10 { lineStarts.append(index + 1) }
        func position(_ location: Int) -> LSPPosition {
            var low = 0, high = lineStarts.count - 1
            while low < high {
                let mid = (low + high + 1) / 2
                if lineStarts[mid] <= location { low = mid } else { high = mid - 1 }
            }
            return LSPPosition(line: low, character: location - lineStarts[low])
        }
        return issues(in: text).map { issue in
            Diagnostic(range: LSPRange(start: position(issue.range.location), end: position(NSMaxRange(issue.range))),
                       severity: .information, code: issue.kind.rawValue, source: "Style", message: issue.message,
                       relatedInformation: nil)
        }
    }
}
