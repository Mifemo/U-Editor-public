import SwiftUI
#if os(macOS)
import AppKit

/// Navigator ▸ Search: find (and replace) in every file of the project (⇧⌘F).
struct SearchPanelView: View {
    let root: String
    var focusToken: Int = 0
    var onOpen: (_ path: String, _ line: Int) -> Void
    /// Paths with unsaved edits; Replace All leaves them alone.
    var dirtyPaths: Set<String> = []
    var onReplaced: (_ files: [String], _ count: Int) -> Void = { _, _ in }

    @State private var query = ""
    @State private var replacement = ""
    @State private var options = ProjectSearchOptions()
    @State private var showReplace = false
    @State private var results: [ProjectSearchMatch] = []
    @State private var isSearching = false
    @State private var collapsed: Set<String> = []
    @FocusState private var queryFocused: Bool

    private struct SearchKey: Equatable {
        var query: String
        var options: ProjectSearchOptions
        var root: String
    }

    private struct FileGroup: Identifiable {
        var path: String
        var matches: [ProjectSearchMatch]
        var id: String { path }
    }

    private var grouped: [FileGroup] {
        var order: [String] = []
        var byPath: [String: [ProjectSearchMatch]] = [:]
        for match in results {
            if byPath[match.path] == nil { order.append(match.path) }
            byPath[match.path, default: []].append(match)
        }
        return order.map { FileGroup(path: $0, matches: byPath[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchControls
            Divider()
            resultsList
                .frame(maxHeight: .infinity)
        }
        .onAppear { queryFocused = true }
        .onChange(of: focusToken) { _ in queryFocused = true }
        .task(id: SearchKey(query: query, options: options, root: root)) {
            let key = SearchKey(query: query, options: options, root: root)
            guard !key.query.isEmpty, !key.root.isEmpty else {
                results = []
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            isSearching = true
            let excluded = EditorSettings.excludedNames
            let hidden = EditorSettings.showHiddenFiles
            let found = await Task.detached(priority: .userInitiated) {
                ProjectSearch.search(key.query, in: key.root, options: key.options, excluded: excluded, showHidden: hidden)
            }.value
            if Task.isCancelled { return }
            results = found
            isSearching = false
        }
    }

    /// Search field, replace field and options.
    private var searchControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Search in Project", text: $query, prompt: Text("Search in Project"))
                .textFieldStyle(.roundedBorder)
                .focused($queryFocused)
            DisclosureGroup("Replace", isExpanded: $showReplace) {
                HStack(spacing: HIGMetrics.tightSpacing) {
                    TextField("Replace With", text: $replacement, prompt: Text("Replace With"))
                        .textFieldStyle(.roundedBorder)
                    Button("Replace All…") { replaceAll() }
                        .disabled(results.isEmpty)
                        .help("Replace every match in the project. Files with unsaved edits are skipped.")
                }
            }
            HStack(spacing: HIGMetrics.tightSpacing) {
                ControlGroup {
                    IconToggle("Match Case", systemImage: "textformat", isOn: $options.caseSensitive)
                    IconToggle("Whole Words", systemImage: "textformat.abc.dottedunderline", isOn: $options.wholeWord)
                    IconToggle("Regular Expression", systemImage: "asterisk", isOn: $options.regex)
                }
                .fixedSize()
                TextField("Files", text: $options.include, prompt: Text("Files: *.swift, *.md"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Files to Include")
                if isSearching { ProgressView().controlSize(.small) }
            }
            .controlSize(.small)

            if !query.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.bottom, 6)
    }

    /// Matches grouped by file in a sidebar list; each file is a collapsible section.
    @ViewBuilder private var resultsList: some View {
        if query.isEmpty {
            ContentUnavailableView("Search the Project", systemImage: "magnifyingglass",
                                   description: Text("Type to find text in every file of the folder."))
        } else if results.isEmpty && !isSearching {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                ForEach(grouped) { group in
                    Section(isExpanded: Binding(
                        get: { !collapsed.contains(group.path) },
                        set: { expanded in
                            if expanded { collapsed.remove(group.path) } else { collapsed.insert(group.path) }
                        }
                    )) {
                        ForEach(group.matches) { match in
                            matchRow(match)
                        }
                    } header: {
                        fileHeader(group.path, count: group.matches.count)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private var summary: String {
        if isSearching && results.isEmpty { return "Searching…" }
        let files = Set(results.map(\.path)).count
        let limit = results.count >= ProjectSearch.maxResults ? " (limit reached)" : ""
        return results.isEmpty ? "No results" : "\(results.count) results in \(files) files\(limit)"
    }

    private func fileHeader(_ path: String, count: Int) -> some View {
        let name = (path as NSString).lastPathComponent
        let folder = relative((path as NSString).deletingLastPathComponent)
        return HStack(spacing: 5) {
            Image(systemName: FileIcons.symbol(forFileNamed: name))
                .foregroundStyle(FileIcons.color(forFileNamed: name))
                .accessibilityHidden(true)
            Text(name)
            Text(folder)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: HIGMetrics.tightSpacing)
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .help(path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(name), ^[\(count) match](inflect: true)"))
    }

    private func matchRow(_ match: ProjectSearchMatch) -> some View {
        Button { onOpen(match.path, match.line) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(match.line + 1)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28, alignment: .trailing)
                highlighted(match)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Line \(match.line + 1): \(match.lineText.trimmingCharacters(in: .whitespaces))")
    }

    /// The line with the match emphasised (long lines are cut around the match).
    private func highlighted(_ match: ProjectSearchMatch) -> Text {
        let ns = match.lineText as NSString
        let range = NSRange(location: min(match.range.location, ns.length),
                            length: min(match.range.length, max(0, ns.length - match.range.location)))
        let start = max(0, range.location - 40)
        var before = ns.substring(with: NSRange(location: start, length: range.location - start))
        if start == 0 { before = String(before.drop(while: { $0 == " " || $0 == "\t" })) } else { before = "…" + before }
        let hit = ns.substring(with: range)
        let afterLength = min(120, ns.length - NSMaxRange(range))
        let after = ns.substring(with: NSRange(location: NSMaxRange(range), length: max(0, afterLength)))
        return Text(before).foregroundColor(.secondary)
            + Text(hit).foregroundColor(.primary).bold()
            + Text(after).foregroundColor(.secondary)
    }

    private func relative(_ folder: String) -> String {
        if folder == root { return "" }
        if folder.hasPrefix(root + "/") { return String(folder.dropFirst(root.count + 1)) }
        return (folder as NSString).abbreviatingWithTildeInPath
    }

    private func replaceAll() {
        let files = Set(results.map(\.path))
        Alerts.confirmDestructive("Replace \(results.count) matches in \(files.count) files?",
                                  message: "“\(query)” becomes “\(replacement)”. Files with unsaved edits are skipped. "
                                      + "This can’t be undone.",
                                  actionTitle: "Replace All") { confirmed in
            if confirmed { performReplaceAll() }
        }
    }

    private func performReplaceAll() {
        let (query, replacement, root, options, dirty) = (self.query, self.replacement, self.root, self.options, dirtyPaths)
        let excluded = EditorSettings.excludedNames
        let hidden = EditorSettings.showHiddenFiles
        isSearching = true
        Task { @MainActor in
            // Large projects: reading and writing every file must not stall the window.
            let result = await Task.detached(priority: .userInitiated) {
                ProjectSearch.replaceAll(query, with: replacement, in: root, options: options,
                                         excluded: excluded, showHidden: hidden, skipping: dirty)
            }.value
            isSearching = false
            onReplaced(result.files, result.count)
            // Search again to show what is left.
            self.query = ""
            DispatchQueue.main.async { self.query = query }
        }
    }
}

/// Navigator ▸ TODOs: TODO, FIXME, HACK, … comments of the project (or of the open document).
struct TodoPanelView: View {
    let root: String
    var documentText: String = ""
    var documentPath: String?
    var onOpen: (_ path: String, _ line: Int) -> Void

    @State private var items: [TodoItem] = []
    @State private var isScanning = false
    @State private var revision = 0
    @State private var kindFilter = "All"

    private var filtered: [TodoItem] {
        kindFilter == "All" ? items : items.filter { $0.kind == kindFilter }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Picker("Show", selection: $kindFilter) {
                    Text("All").tag("All")
                    ForEach(ProjectSearch.todoKinds, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                if isScanning { ProgressView().controlSize(.small) }
                IconButton("Scan Again", systemImage: "arrow.clockwise") { revision += 1 }
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.bottom, 6)
            Divider()

            if filtered.isEmpty && !isScanning {
                ContentUnavailableView("No TODO Comments", systemImage: "checklist",
                                       description: Text("TODO, FIXME, HACK and NOTE comments appear here."))
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(filtered) { item in
                            todoRow(item)
                        }
                    } header: {
                        Text("^[\(filtered.count) item](inflect: true)")
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .task(id: revision) { await scan() }
        .task(id: root) { await scan() }
        // Document mode lists the open document: follow document switches and edits (cheap, one text).
        .task(id: root.isEmpty ? "\(documentPath ?? "")#\(documentText.hashValue)" : "") {
            if root.isEmpty { await scan() }
        }
    }

    private func todoRow(_ item: TodoItem) -> some View {
        Button { onOpen(item.path, item.line) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TodoKindTag(kind: item.kind, color: color(for: item.kind))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.text.isEmpty ? "(no text)" : item.text)
                        .lineLimit(2)
                    Text(todoLocation(item))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func todoLocation(_ item: TodoItem) -> String {
        (item.path as NSString).lastPathComponent + ":" + String(item.line + 1)
    }

    private func scan() async {
        if root.isEmpty {
            items = ProjectSearch.todos(inText: documentText, path: documentPath ?? "")
            return
        }
        isScanning = true
        let folder = root
        let excluded = EditorSettings.excludedNames
        let hidden = EditorSettings.showHiddenFiles
        items = await Task.detached(priority: .utility) {
            ProjectSearch.todos(in: folder, excluded: excluded, showHidden: hidden)
        }.value
        isScanning = false
    }

    private func color(for kind: String) -> Color {
        switch kind {
        case "FIXME", "BUG": return .red
        case "HACK", "XXX": return .orange
        case "NOTE": return .blue
        case "OPTIMIZE": return .purple
        default: return .teal
        }
    }
}

/// The kind of a TODO comment as a neutral tag with primary text (readable in every appearance) and a colored edge.
private struct TodoKindTag: View {
    let kind: String
    let color: Color

    var body: some View {
        Text(kind)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(color)
                    .frame(width: 2)
                    .accessibilityHidden(true)
            }
    }
}

/// Navigator ▸ Issues: the problems of the open document (language server, structure checks, the language's
/// linter) and those found in the output of the last Build, Run or Test, with a severity and text filter.
struct IssuesPanelView: View {
    let diagnostics: [Diagnostic]
    var buildIssues: [IssueItem] = []
    /// Called for a problem of the open document with its 0-based line.
    var onSelect: (_ line: Int) -> Void
    /// Called for a problem in a file with its absolute path and 0-based line.
    var onOpen: (_ path: String, _ line: Int) -> Void = { _, _ in }

    @State private var filter = IssueFilter()

    private var documentItems: [IssueItem] { filter.apply(IssueItem.items(from: diagnostics)) }
    private var buildItems: [IssueItem] { filter.apply(buildIssues) }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            Divider()
            if diagnostics.isEmpty && buildIssues.isEmpty {
                ContentUnavailableView("No Issues", systemImage: "checkmark.seal",
                                       description: Text("The language server, the checks and the last build found nothing."))
            } else if documentItems.isEmpty && buildItems.isEmpty {
                ContentUnavailableView("No Matching Issues", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("Change the filter to see more."))
            } else {
                issueList
            }
        }
    }

    // MARK: Filter

    private var filterBar: some View {
        HStack(spacing: HIGMetrics.tightSpacing) {
            TextField("Filter", text: $filter.text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            Menu {
                ForEach(DiagnosticSeverity.displayOrder, id: \.self) { severity in
                    Toggle(severity.title, isOn: binding(for: severity))
                }
                Divider()
                Button("Show All") { filter = IssueFilter() }
                    .disabled(filter.isDefault)
            } label: {
                Label("Filter by Severity", systemImage: filter.severities.count == DiagnosticSeverity.displayOrder.count
                      ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            .menuStyle(.borderlessButton)
            .labelStyle(.iconOnly)
            .fixedSize()
            .help("Filter by Severity")
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 6)
    }

    private func binding(for severity: DiagnosticSeverity) -> Binding<Bool> {
        Binding(
            get: { filter.severities.contains(severity) },
            set: { isOn in
                if isOn { filter.severities.insert(severity) } else { filter.severities.remove(severity) }
            })
    }

    // MARK: List

    private var issueList: some View {
        List {
            if !documentItems.isEmpty {
                Section {
                    ForEach(documentItems) { issueRow($0) }
                } header: {
                    countsHeader("This Document", documentItems)
                }
            }
            if !buildItems.isEmpty {
                Section {
                    ForEach(buildItems) { issueRow($0) }
                } header: {
                    countsHeader("Build and Run", buildItems)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func countsHeader(_ title: String, _ items: [IssueItem]) -> some View {
        let errors = items.filter { $0.severity == .error }.count
        let warnings = items.filter { $0.severity == .warning }.count
        return Text("\(title): ^[\(errors) error](inflect: true), ^[\(warnings) warning](inflect: true)")
    }

    private func issueRow(_ item: IssueItem) -> some View {
        Button { open(item) } label: {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.message).lineLimit(3)
                    Text(location(of: item))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: icon(item.severity))
                    .foregroundStyle(color(item.severity))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.severity.label + ", " + location(of: item) + ": " + item.message)
    }

    private func open(_ item: IssueItem) {
        if let path = item.path {
            onOpen(path, item.line)
        } else {
            onSelect(item.line)
        }
    }

    private func location(of item: IssueItem) -> String {
        var text = item.fileName.map { "\($0):\(item.line + 1)" } ?? "Line \(item.line + 1)"
        if let source = item.source, !source.isEmpty { text += " · " + source }
        return text
    }

    private func icon(_ severity: DiagnosticSeverity) -> String {
        switch severity {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .information: return "info.circle.fill"
        case .hint: return "lightbulb"
        }
    }

    private func color(_ severity: DiagnosticSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .information: return .blue
        case .hint: return .secondary
        }
    }
}
#endif
