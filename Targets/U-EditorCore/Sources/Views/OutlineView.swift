import SwiftUI
#if os(macOS)

/// Heading outline of the open document (Markdown, LaTeX, HTML, RTF); clicking a heading moves the editor there.
struct OutlineView: View {
    let text: String
    let languageId: String?
    var currentLine: Int = 0
    var onSelect: (Int) -> Void

    @State private var filter = ""

    private var headings: [HeadingEntry] {
        let all = HeadingExtractor.headings(in: text, languageId: languageId)
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return query.isEmpty ? all : all.filter { $0.title.lowercased().contains(query) }
    }

    /// The heading that contains the caret.
    private func isCurrent(_ heading: HeadingEntry, in list: [HeadingEntry]) -> Bool {
        guard let index = list.firstIndex(where: { $0.id == heading.id }) else { return false }
        let next = index + 1 < list.count ? list[index + 1].lineIndex : Int.max
        return heading.lineIndex <= currentLine && currentLine < next
    }

    var body: some View {
        let list = headings
        let current = list.last(where: { isCurrent($0, in: list) })?.lineIndex
        Group {
            if list.isEmpty {
                if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView {
                        Label("No Headings", systemImage: "list.bullet.indent")
                    } description: {
                        Text("Start a line with # to add a heading.")
                    }
                } else {
                    ContentUnavailableView.search(text: filter)
                }
            } else {
                // A sidebar list: the heading with the caret is selected; choosing one moves the editor there.
                List(selection: Binding<Int?>(
                    get: { current },
                    set: { line in if let line { onSelect(line) } }
                )) {
                    Section("Outline") {
                        ForEach(list, id: \.lineIndex) { heading in
                            Text(HeadingExtractor.plainTitle(from: heading.title))
                                .fontWeight(heading.level <= 2 ? .semibold : .regular)
                                .foregroundStyle(heading.level > 2 ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 12)
                                .help("Line \(heading.lineIndex + 1)")
                                .accessibilityLabel("\(HeadingExtractor.plainTitle(from: heading.title)), heading level \(heading.level)")
                                .tag(heading.lineIndex)
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .searchable(text: $filter, placement: .sidebar, prompt: "Filter Headings")
    }
}
#endif
