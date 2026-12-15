import Foundation

/// A key combination of a keymap preset, written "cmd+shift+p", "ctrl+option+up", "f12" or "cmd++" (the + key).
/// The key is one lowercase character or one of up, down, left, right, return, tab, escape, delete, space, f1 ... f12.
public struct KeyChord: Equatable, Hashable, Sendable {
    public var key: String
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool

    public init(key: String, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    /// Parses the text form; nil when a modifier or the key is not valid.
    public init?(_ text: String) {
        var modifiers = text
        let key: String
        if text == "+" {
            key = "+"
            modifiers = ""
        } else if text.hasSuffix("++") {
            key = "+"
            modifiers = String(text.dropLast(2))
        } else if let plus = text.lastIndex(of: "+") {
            key = String(text[text.index(after: plus)...])
            modifiers = String(text[..<plus])
        } else {
            key = text
            modifiers = ""
        }
        guard KeyChord.isValidKey(key) else { return nil }
        var command = false, shift = false, option = false, control = false
        if !modifiers.isEmpty {
            for part in modifiers.split(separator: "+", omittingEmptySubsequences: false) {
                switch part {
                case "cmd" where !command: command = true
                case "shift" where !shift: shift = true
                case "option" where !option: option = true
                case "ctrl" where !control: control = true
                default: return nil
                }
            }
        }
        self.init(key: key, command: command, shift: shift, option: option, control: control)
    }

    static let namedKeys: Set<String> = ["up", "down", "left", "right", "return", "tab", "escape", "delete", "space"]

    static func isValidKey(_ key: String) -> Bool {
        if namedKeys.contains(key) { return true }
        if key.hasPrefix("f"), let number = Int(key.dropFirst()), (1...12).contains(number) { return true }
        return key.count == 1 && key == key.lowercased()
    }

    /// The canonical text form (modifiers in the order ctrl, option, shift, cmd).
    public var text: String {
        var parts: [String] = []
        if control { parts.append("ctrl") }
        if option { parts.append("option") }
        if shift { parts.append("shift") }
        if command { parts.append("cmd") }
        parts.append(key)
        return parts.joined(separator: "+")
    }

    /// "⌃⌥⇧⌘P": the way macOS shows it.
    public var display: String {
        var result = ""
        if control { result += "⌃" }
        if option { result += "⌥" }
        if shift { result += "⇧" }
        if command { result += "⌘" }
        switch key {
        case "up": return result + "↑"
        case "down": return result + "↓"
        case "left": return result + "←"
        case "right": return result + "→"
        case "return": return result + "↩"
        case "tab": return result + "⇥"
        case "escape": return result + "⎋"
        case "delete": return result + "⌫"
        case "space": return result + "Space"
        default: return result + key.uppercased()
        }
    }
}

/// A set of shortcuts that replace the defaults of the menus, keyed by the id of the shortcut (`AppShortcut.id`).
public struct KeymapPreset: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var bindings: [String: KeyChord]

    public init(id: String, name: String, summary: String, bindings: [String: KeyChord]) {
        self.id = id
        self.name = name
        self.summary = summary
        self.bindings = bindings
    }
}

/// The keymap presets shipped with the app (VS Code, JetBrains, Xcode, Emacs, Sublime Text); the JSON files are in
/// `Targets/LanguageKit/Keymaps` and embedded by `Scripts/gen-keymaps.sh`.
public enum Keymaps {
    /// The preset with no changes (the Xcode shortcuts of the app).
    public static let defaultID = "xcode"

    /// Every preset, the default first, the others by name.
    public static let all: [KeymapPreset] = {
        let presets = EmbeddedKeymaps.all.compactMap { Keymaps.parse(json: $0) }
        return presets.sorted { lhs, rhs in
            if lhs.id == Keymaps.defaultID { return rhs.id != Keymaps.defaultID }
            if rhs.id == Keymaps.defaultID { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }()

    public static func preset(id: String) -> KeymapPreset? {
        all.first { $0.id == id }
    }

    /// A preset from its JSON; nil when it is malformed. Unknown shortcut texts are skipped.
    public static func parse(json: String) -> KeymapPreset? {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = object["id"] as? String, let name = object["name"] as? String else { return nil }
        var bindings: [String: KeyChord] = [:]
        if let raw = object["bindings"] as? [String: Any] {
            for (shortcut, value) in raw {
                if let text = value as? String, let chord = KeyChord(text) { bindings[shortcut] = chord }
            }
        }
        return KeymapPreset(id: id, name: name, summary: object["summary"] as? String ?? "", bindings: bindings)
    }
}
