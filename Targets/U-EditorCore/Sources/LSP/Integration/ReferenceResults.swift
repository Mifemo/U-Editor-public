import Foundation

/// The references to a symbol, with the text of each line.
struct ReferenceResults: Identifiable {
    struct Item: Identifiable {
        let id = UUID()
        let location: LocationTarget
        let lineText: String
    }

    let id = UUID()
    let symbol: String
    let items: [Item]

    init(symbol: String, locations: [LocationTarget], activePath: String?, activeText: String) {
        self.symbol = symbol
        var cache: [String: [String]] = [:]
        if let activePath { cache[activePath] = activeText.components(separatedBy: "\n") }
        items = locations.map { location in
            if cache[location.path] == nil {
                cache[location.path] = (try? String(contentsOfFile: location.path, encoding: .utf8))?
                    .components(separatedBy: "\n") ?? []
            }
            let lines = cache[location.path] ?? []
            let text = location.line < lines.count ? lines[location.line] : ""
            return Item(location: location, lineText: text)
        }
    }

    struct FileGroup: Identifiable {
        let path: String
        let items: [Item]
        var id: String { path }
    }

    /// Items grouped by file, in the order the server returned them.
    var files: [FileGroup] {
        var order: [String] = []
        var byPath: [String: [Item]] = [:]
        for item in items {
            if byPath[item.location.path] == nil { order.append(item.location.path) }
            byPath[item.location.path, default: []].append(item)
        }
        return order.map { FileGroup(path: $0, items: byPath[$0] ?? []) }
    }
}
