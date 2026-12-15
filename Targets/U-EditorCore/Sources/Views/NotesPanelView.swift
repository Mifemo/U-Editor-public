import SwiftUI
#if os(macOS)

/// Sidebar ▸ Notes: for the open note its backlinks, outgoing links and unlinked mentions; for the folder its tags.
struct NotesPanelView: View {
    let index: NoteLinks.Index?
    let currentPath: String?
    let currentText: String
    var onOpen: (_ path: String, _ line: Int) -> Void
    var onRefresh: () -> Void

    private enum Mode: String, CaseIterable, Identifiable {
        case links = "Links", tags = "Tags"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .links
    @State private var expandedTags: Set<String> = []

    private struct TagGroup: Identifiable {
        let tag: String
        let notes: [String]
        var id: String { tag }
    }

    private struct Outgoing: Identifiable {
        let target: String
        let path: String?
        var id: String { target }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                IconButton("Refresh", systemImage: "arrow.clockwise", action: onRefresh)
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, 4)
            Divider()
            if let index {
                switch mode {
                case .links: links(index)
                case .tags: tags(index)
                }
            } else {
                ContentUnavailableView("No Notes", systemImage: "link",
                                       description: Text("Open a Markdown note or a folder of notes."))
            }
        }
        .onAppear(perform: onRefresh)
    }

    @ViewBuilder
    private func links(_ index: NoteLinks.Index) -> some View {
        if let currentPath, NoteLinks.noteExtensions.contains((currentPath as NSString).pathExtension.lowercased()) {
            let backlinks = index.backlinks(to: currentPath)
            let mentions = index.unlinkedMentions(of: currentPath)
            let outgoing = NoteLinks.wikiLinks(in: currentText).map { link in
                Outgoing(target: link.target, path: NoteLinks.resolve(link.target, in: index.files, relativeTo: index.root))
            }
            let uniqueOutgoing = outgoing.reduce(into: [Outgoing]()) { list, item in
                if !list.contains(where: { $0.target == item.target }) { list.append(item) }
            }
            List {
                Section("Backlinks (\(backlinks.count))") {
                    if backlinks.isEmpty { Text("No other note links here.").foregroundStyle(.secondary) }
                    ForEach(backlinks) { reference in referenceRow(reference) }
                }
                Section("Links (\(uniqueOutgoing.count))") {
                    ForEach(uniqueOutgoing) { link in
                        Button {
                            if let path = link.path { onOpen(path, 0) }
                        } label: {
                            Label(link.target, systemImage: link.path == nil ? "doc.badge.plus" : "doc.text")
                                .foregroundStyle(link.path == nil ? Color.secondary : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .disabled(link.path == nil)
                        .help(link.path == nil ? "No note with this name yet; ⌘-click the link to create it." : (link.path ?? ""))
                    }
                }
                Section("Unlinked Mentions (\(mentions.count))") {
                    ForEach(mentions) { reference in referenceRow(reference) }
                }
            }
            .listStyle(.sidebar)
        } else {
            ContentUnavailableView("No Note Open", systemImage: "link",
                                   description: Text("Backlinks appear for Markdown notes."))
        }
    }

    private func referenceRow(_ reference: NoteLinks.Reference) -> some View {
        Button { onOpen(reference.path, reference.line) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(NoteLinks.title(of: reference.path)).font(.callout.weight(.medium))
                Text(reference.context).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func tags(_ index: NoteLinks.Index) -> some View {
        let groups = index.notesByTag.map { TagGroup(tag: $0.tag, notes: $0.notes) }
        if groups.isEmpty {
            ContentUnavailableView("No Tags", systemImage: "number",
                                   description: Text("Write #tag in a note or add tags: to its front matter."))
        } else {
            List {
                ForEach(groups) { group in
                    DisclosureGroup(isExpanded: Binding(
                        get: { expandedTags.contains(group.tag) },
                        set: { if $0 { expandedTags.insert(group.tag) } else { expandedTags.remove(group.tag) } }
                    )) {
                        ForEach(group.notes, id: \.self) { path in
                            Button(NoteLinks.title(of: path)) { onOpen(path, 0) }
                                .buttonStyle(.plain)
                                .help(path)
                        }
                    } label: {
                        HStack {
                            Label("#\(group.tag)", systemImage: "number")
                            Spacer()
                            Text("\(group.notes.count)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }
}
#endif
