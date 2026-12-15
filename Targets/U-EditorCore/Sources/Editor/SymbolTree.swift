import Foundation

/// A symbol of the open document for the jump bar: from the language server (`textDocument/documentSymbol`) or from
/// the headings of Markdown, LaTeX and HTML. Lines are 0-based and inclusive.
struct SymbolNode: Identifiable, Equatable, Sendable {
    enum Kind: Int, Sendable {
        case file = 1, module, namespace, package, `class`, method, property, field, constructor, `enum`, interface,
             function, variable, constant, string, number, boolean, array, object, key, null, enumMember, `struct`,
             event, `operator`, typeParameter
        /// Not an LSP kind: a document heading.
        case heading = 100
    }

    var name: String
    var kind: Kind
    var startLine: Int
    var endLine: Int
    /// Where the name is (the line to jump to).
    var selectionLine: Int
    var children: [SymbolNode] = []

    var id: String { "\(kind.rawValue):\(name):\(startLine)" }

    /// An SF Symbol for the kind (as in Xcode's jump bar).
    var systemImage: String {
        switch kind {
        case .class: return "c.square"
        case .struct: return "s.square"
        case .enum: return "e.square"
        case .interface: return "p.square"
        case .function, .method, .constructor, .operator: return "m.square"
        case .property, .field: return "p.circle"
        case .variable, .constant: return "v.square"
        case .enumMember: return "e.circle"
        case .module, .namespace, .package: return "shippingbox"
        case .heading: return "number"
        default: return "curlybraces"
        }
    }
}

enum SymbolTree {
    /// The chain of symbols around `line`, outermost first.
    static func path(at line: Int, in nodes: [SymbolNode]) -> [SymbolNode] {
        guard let node = nodes.last(where: { $0.startLine <= line && line <= $0.endLine }) else { return [] }
        return [node] + path(at: line, in: node.children)
    }

    /// Headings nested by level; each section ends where the next heading of the same or a higher level starts.
    static func fromHeadings(_ headings: [(level: Int, title: String, line: Int)], lineCount: Int) -> [SymbolNode] {
        func build(_ slice: ArraySlice<(level: Int, title: String, line: Int)>, end: Int) -> [SymbolNode] {
            var nodes: [SymbolNode] = []
            var index = slice.startIndex
            while index < slice.endIndex {
                let heading = slice[index]
                var next = slice.index(after: index)
                while next < slice.endIndex, slice[next].level > heading.level { next = slice.index(after: next) }
                let sectionEnd = next < slice.endIndex ? slice[next].line - 1 : end
                let children = build(slice[slice.index(after: index)..<next], end: sectionEnd)
                nodes.append(SymbolNode(name: heading.title, kind: .heading, startLine: heading.line, endLine: sectionEnd,
                                        selectionLine: heading.line, children: children))
                index = next
            }
            return nodes
        }
        return build(headings[...], end: max(0, lineCount - 1))
    }

    /// Flat symbols (LSP `SymbolInformation`) nested by range containment.
    static func nested(_ flat: [SymbolNode]) -> [SymbolNode] {
        let sorted = flat.sorted { ($0.startLine, -$0.endLine) < ($1.startLine, -$1.endLine) }
        var roots: [SymbolNode] = []
        func insert(_ node: SymbolNode, into list: inout [SymbolNode]) {
            if let lastIndex = list.indices.last, list[lastIndex].startLine <= node.startLine,
               node.endLine <= list[lastIndex].endLine, list[lastIndex] != node {
                insert(node, into: &list[lastIndex].children)
            } else {
                list.append(node)
            }
        }
        for node in sorted { insert(node, into: &roots) }
        return roots
    }
}
