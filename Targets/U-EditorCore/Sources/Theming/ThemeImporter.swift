import Foundation

/// The colors of an imported theme as hex strings ("#RRGGBB"); stored as JSON in
/// `~/Library/Application Support/U-Editor/Themes`.
struct ThemeColors: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var background: String
    var text: String
    var keyword: String
    var string: String
    var comment: String
    var number: String
    var type: String

    static func rgb(_ hex: String) -> (Double, Double, Double)? {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits.prefix(6), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}

/// Imports VS Code color themes (`.json`) and TextMate themes (`.tmTheme`) into the editor's theme colors.
enum ThemeImporter {
    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { "The file isn’t a VS Code or TextMate color theme." }
    }

    /// Scope prefixes for each editor color, most specific first.
    private static let scopes: [(WritableKeyPath<ThemeColors, String>, [String])] = [
        (\.keyword, ["keyword.control", "keyword", "storage.type", "storage"]),
        (\.string, ["string.quoted", "string"]),
        (\.comment, ["comment.line", "comment.block", "comment"]),
        (\.number, ["constant.numeric", "constant.language", "constant"]),
        (\.type, ["entity.name.type", "support.type", "entity.name.class", "support.class", "entity.name"]),
    ]

    static func importTheme(at url: URL) throws -> ThemeColors {
        let data = try Data(contentsOf: url)
        let fallbackName = url.deletingPathExtension().lastPathComponent
        let colors: ThemeColors?
        if url.pathExtension.lowercased() == "tmtheme" {
            colors = fromTextMate(data, fallbackName: fallbackName)
        } else {
            colors = fromVSCode(data, fallbackName: fallbackName) ?? fromTextMate(data, fallbackName: fallbackName)
        }
        guard let colors else { throw Failure.unreadable }
        return colors
    }

    /// A VS Code theme: `colors` (`editor.background`, `editor.foreground`) and `tokenColors`.
    static func fromVSCode(_ data: Data, fallbackName: String) -> ThemeColors? {
        guard let object = try? JSONSerialization.jsonObject(with: ProjectTasks.strippingComments(data)) as? [String: Any],
              let colors = object["colors"] as? [String: Any] else { return nil }
        let background = colors["editor.background"] as? String
        let foreground = (colors["editor.foreground"] as? String) ?? (colors["foreground"] as? String)
        var rules: [(scopes: [String], foreground: String)] = []
        for entry in object["tokenColors"] as? [[String: Any]] ?? [] {
            guard let settings = entry["settings"] as? [String: Any], let color = settings["foreground"] as? String
            else { continue }
            let scope: [String]
            if let list = entry["scope"] as? [String] { scope = list }
            else if let text = entry["scope"] as? String { scope = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            else { continue }
            rules.append((scope, color))
        }
        let name = (object["name"] as? String) ?? fallbackName
        return make(name: name, background: background, foreground: foreground, rules: rules)
    }

    /// A TextMate `.tmTheme` (property list): the first unscoped settings hold background and foreground.
    static func fromTextMate(_ data: Data, fallbackName: String) -> ThemeColors? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let settings = plist["settings"] as? [[String: Any]] else { return nil }
        var background: String?, foreground: String?
        var rules: [(scopes: [String], foreground: String)] = []
        for item in settings {
            guard let values = item["settings"] as? [String: Any] else { continue }
            if let scope = item["scope"] as? String {
                if let color = values["foreground"] as? String {
                    rules.append((scope.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, color))
                }
            } else {
                background = background ?? values["background"] as? String
                foreground = foreground ?? values["foreground"] as? String
            }
        }
        return make(name: (plist["name"] as? String) ?? fallbackName, background: background, foreground: foreground,
                    rules: rules)
    }

    private static func make(name: String, background: String?, foreground: String?,
                             rules: [(scopes: [String], foreground: String)]) -> ThemeColors? {
        guard let background, ThemeColors.rgb(background) != nil else { return nil }
        let text = foreground.flatMap { ThemeColors.rgb($0) != nil ? $0 : nil } ?? (isDark(background) ? "#D4D4D4" : "#1F1F1F")
        var colors = ThemeColors(id: "imported." + slug(name), name: name, background: normalized(background),
                                 text: normalized(text), keyword: normalized(text), string: normalized(text),
                                 comment: normalized(text), number: normalized(text), type: normalized(text))
        for (writable, prefixes) in scopes {
            if let color = bestColor(for: prefixes, in: rules) { colors[keyPath: writable] = normalized(color) }
        }
        return colors
    }

    /// The color of the rule whose scope matches the earliest (most specific) prefix.
    private static func bestColor(for prefixes: [String], in rules: [(scopes: [String], foreground: String)]) -> String? {
        for prefix in prefixes {
            for rule in rules where rule.scopes.contains(where: { $0 == prefix || $0.hasPrefix(prefix + ".") })
                && ThemeColors.rgb(rule.foreground) != nil {
                return rule.foreground
            }
        }
        return nil
    }

    private static func normalized(_ hex: String) -> String {
        guard let rgb = ThemeColors.rgb(hex) else { return hex }
        return String(format: "#%02X%02X%02X", Int((rgb.0 * 255).rounded()), Int((rgb.1 * 255).rounded()),
                      Int((rgb.2 * 255).rounded()))
    }

    private static func isDark(_ hex: String) -> Bool {
        guard let rgb = ThemeColors.rgb(hex) else { return false }
        return 0.299 * rgb.0 + 0.587 * rgb.1 + 0.114 * rgb.2 < 0.5
    }

    static func slug(_ name: String) -> String {
        let lowered = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(lowered).split(separator: "-").joined(separator: "-")
    }
}
