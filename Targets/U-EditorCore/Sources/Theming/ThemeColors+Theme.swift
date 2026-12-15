import SwiftUI

extension ThemeColors {
    var theme: Theme {
        Theme(id: id, name: name, backgroundColor: Self.color(background), textColor: Self.color(text),
              keywordColor: Self.color(keyword), stringColor: Self.color(string), commentColor: Self.color(comment),
              numberColor: Self.color(number), typeColor: Self.color(type))
    }

    /// "#RGB", "#RRGGBB" or "#RRGGBBAA" (alpha ignored) as a color; gray when invalid.
    static func color(_ hex: String) -> Color {
        guard let rgb = rgb(hex) else { return .gray }
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
}

/// Themes the user imported (Settings › Appearance › Import Theme…).
enum ImportedThemes {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("U-Editor/Themes", isDirectory: true)
    }

    private static let lock = NSLock()
    private static var cached: [Theme]?

    static var all: [Theme] {
        lock.withLock {
            if let cached { return cached }
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            let themes = files.filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .compactMap { try? JSONDecoder().decode(ThemeColors.self, from: Data(contentsOf: $0)).theme }
            cached = themes
            return themes
        }
    }

    /// Imports the theme file, stores it and returns its id.
    @discardableResult
    static func importTheme(at url: URL) throws -> String {
        let colors = try ThemeImporter.importTheme(at: url)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(colors).write(to: folder.appendingPathComponent(colors.id + ".json"), options: .atomic)
        lock.withLock { cached = nil }
        return colors.id
    }
}
