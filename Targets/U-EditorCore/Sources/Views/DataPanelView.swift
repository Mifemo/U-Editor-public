import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Navigator ▸ Data: database connections with a schema browser, and the requests of the open `.http` file. Results
/// appear in the bottom area's Results tab.
struct DataPanelView: View {
    @ObservedObject var sql: SQLModel
    @ObservedObject var http: HTTPModel
    /// The open file and its text (for the `.http` request list).
    let filePath: String?
    let fileText: String
    var onShowResults: () -> Void

    @State var editing: SQLConnection?
    @State var expanded: Set<String> = []

    var body: some View {
        List {
            connectionsSection
            if sql.hasActiveConnection { schemaSection }
            if let path = filePath, HTTPFile.isHTTPFile(path) { httpSection(path) }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = sql.message { banner(message) { sql.message = nil } }
            else if let message = http.message { banner(message) { http.message = nil } }
        }
        .sheet(item: $editing) { connection in
            SQLConnectionSheet(connection: connection, password: sql.password(for: connection) ?? "",
                               isNew: !sql.connections.contains { $0.id == connection.id }) { saved, password in
                sql.save(saved, password: password)
            }
        }
        .task(id: filePath) {
            if let path = filePath, HTTPFile.isHTTPFile(path) { http.loadEnvironments(besides: path) }
        }
    }

    // MARK: Connections

    private var connectionsSection: some View {
        Section {
            if sql.connections.isEmpty {
                Text("No Connections").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(sql.connections) { connection in
                connectionRow(connection)
            }
        } header: {
            HStack {
                Text("Connections")
                Spacer()
                IconButton("New Connection…", systemImage: "plus") {
                    editing = SQLConnection(name: "", driver: .sqlite)
                }
            }
        }
    }

    private func connectionRow(_ connection: SQLConnection) -> some View {
        let isActive = sql.activeID == connection.id
        return Button {
            toggle(connection, isActive: isActive)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActive ? "externaldrive.fill.badge.checkmark" : "externaldrive")
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(connection.name.isEmpty ? connection.summary : connection.name).lineLimit(1)
                    Text(connection.driver.title + " · " + connection.summary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isActive ? "Connected" : "Not connected")
        .accessibilityHint(isActive ? "Disconnects" : "Connects and reads the tables")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .contextMenu {
            Button(isActive ? "Disconnect" : "Connect") { toggle(connection, isActive: isActive) }
            Button("Edit…") { editing = connection }
            Divider()
            Button("Remove Connection", role: .destructive) { sql.remove(connection) }
        }
    }

    private func toggle(_ connection: SQLConnection, isActive: Bool) {
        if isActive {
            sql.disconnect()
        } else {
            Task { await sql.connect(connection) }
        }
    }

    // MARK: Schema

    private var schemaSection: some View {
        Section {
            if sql.tables.isEmpty { Text("No Tables").font(.callout).foregroundStyle(.secondary) }
            ForEach(sql.tables) { table in
                DisclosureGroup(isExpanded: Binding(
                    get: { expanded.contains(table.id) },
                    set: { open in
                        if open { expanded.insert(table.id); Task { await sql.loadColumns(of: table.name) } }
                        else { expanded.remove(table.id) }
                    })) {
                    ForEach(sql.columns[table.name] ?? [], id: \.self) { line in
                        Text(line).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    }
                } label: {
                    Label(table.name, systemImage: table.isView ? "eye" : "tablecells")
                        .lineLimit(1)
                        .contextMenu {
                            Button("Select First 100 Rows") { preview(table) }
                            Button("Copy Name") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(table.name, forType: .string)
                            }
                        }
                }
            }
        } header: {
            HStack {
                Text("Tables")
                Spacer()
                IconButton("Refresh Tables", systemImage: "arrow.clockwise") { Task { await sql.refreshSchema() } }
            }
        }
    }

    private func preview(_ table: SQLSchemaItem) {
        guard let driver = sql.active?.driver else { return }
        onShowResults()
        Task { await sql.run(SQLCLI.previewQuery(driver: driver, table: table.name)) }
    }

    // MARK: HTTP

    private func httpSection(_ path: String) -> some View {
        let document = HTTPFile.parse(fileText)
        return Section {
            if document.requests.isEmpty { Text("No Requests").font(.callout).foregroundStyle(.secondary) }
            ForEach(document.requests) { request in
                Button {
                    onShowResults()
                    http.send(request, fileVariables: document.variables)
                } label: {
                    HStack(spacing: 6) {
                        Text(request.method).font(.caption.monospaced().bold()).foregroundStyle(.tint)
                            .frame(minWidth: 44, alignment: .leading)
                        Text(request.name.isEmpty ? request.url : request.name).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send \(request.method) \(request.name.isEmpty ? request.url : request.name)")
            }
        } header: {
            HStack {
                Text("HTTP Requests")
                Spacer()
                if http.isSending { ProgressView().controlSize(.small) }
                if !http.environmentNames.isEmpty {
                    Picker("Environment", selection: $http.environment) {
                        ForEach(http.environmentNames, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
            }
        }
    }

    private func banner(_ message: String, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            Text(message).font(.callout).textSelection(.enabled).lineLimit(6)
            Spacer(minLength: 0)
            IconButton("Dismiss Message", systemImage: "xmark", action: dismiss)
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 6)
        .background(.quaternary)
        .accessibilityElement(children: .contain)
    }
}

/// Adds or edits a connection. The password goes to the Keychain, not to the connection list.
struct SQLConnectionSheet: View {
    @State var connection: SQLConnection
    @State var password: String
    let isNew: Bool
    var onSave: (SQLConnection, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var portText = ""

    init(connection: SQLConnection, password: String, isNew: Bool, onSave: @escaping (SQLConnection, String) -> Void) {
        _connection = State(initialValue: connection)
        _password = State(initialValue: password)
        _portText = State(initialValue: connection.port.map(String.init) ?? "")
        self.isNew = isNew
        self.onSave = onSave
    }

    private var canSave: Bool {
        connection.driver == .sqlite ? !connection.path.isEmpty : !connection.host.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker("Database", selection: $connection.driver) {
                    ForEach(SQLDriver.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Name", text: $connection.name, prompt: Text("Optional"))
                if connection.driver == .sqlite {
                    HStack {
                        TextField("File", text: $connection.path)
                        Button("Choose…") { chooseFile() }
                    }
                } else {
                    TextField("Host", text: $connection.host)
                    TextField("Port", text: $portText, prompt: Text(connection.driver == .postgres ? "5432" : "3306"))
                    TextField("Database", text: $connection.database)
                    TextField("User", text: $connection.user)
                    SecureField("Password", text: $password)
                    Text("The password is stored in the Keychain.").font(.caption).foregroundStyle(.secondary)
                }
                if ToolProbe.shared.find(connection.driver.tool) == nil {
                    Label("\(connection.driver.tool) is not installed. \(connection.driver.installHint)",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    var saved = connection
                    saved.port = Int(portText.trimmingCharacters(in: .whitespaces))
                    onSave(saved, password)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(HIGMetrics.barPadding)
        }
        .frame(width: 420)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { connection.path = url.path }
    }
}

/// Bottom area ▸ Results: the table of the last SQL statement or the last HTTP response.
struct ResultsPaneView: View {
    @ObservedObject var sql: SQLModel
    @ObservedObject var http: HTTPModel

    enum Kind: String, CaseIterable { case sql = "SQL", http = "HTTP" }
    @State var kind: Kind = .sql
    @State var showHeaders = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Picker("Results", selection: $kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if sql.isRunning || http.isSending { ProgressView().controlSize(.small) }
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, 4)
            Divider()
            switch kind {
            case .sql: sqlContent
            case .http: httpContent
            }
        }
        // A new response or result brings its tab to the front.
        .onChange(of: http.response) { _ in kind = .http }
        .onChange(of: sql.resultTitle) { _ in kind = .sql }
    }

    private var summary: String {
        switch kind {
        case .sql:
            guard let result = sql.result else { return "" }
            return "\(result.rows.count) rows · \(String(format: "%.2f", sql.elapsed)) s"
        case .http:
            guard let response = http.response else { return "" }
            return "\(response.status) \(response.statusText) · \(String(format: "%.2f", response.duration)) s · \(ByteCountFormatter.string(fromByteCount: Int64(response.bytes), countStyle: .file))"
        }
    }

    @ViewBuilder private var sqlContent: some View {
        if let result = sql.result, !result.isEmpty {
            ResultGridView(table: result, label: sql.resultTitle)
        } else if sql.result != nil {
            ContentUnavailableView("Statement Ran", systemImage: "checkmark.circle",
                                   description: Text("It returned no rows."))
        } else if let message = sql.message {
            ScrollView {
                Text(message).font(.callout.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(HIGMetrics.barPadding)
            }
        } else {
            ContentUnavailableView("No Results", systemImage: "tablecells",
                                   description: Text("Connect in Navigator ▸ Data, then run a statement in a .sql file with ⌘↩."))
        }
    }

    @ViewBuilder private var httpContent: some View {
        if let response = http.response {
            VStack(spacing: 0) {
                HStack {
                    Label("\(response.status) \(response.statusText)",
                          systemImage: response.isSuccess ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(response.isSuccess ? Color.green : Color.orange)
                    Text(response.request).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Toggle("Headers", isOn: $showHeaders).toggleStyle(.checkbox).controlSize(.small)
                    IconButton("Copy Body", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(response.prettyBody, forType: .string)
                    }
                }
                .padding(.horizontal, HIGMetrics.controlSpacing)
                .padding(.vertical, 4)
                Divider()
                ScrollView([.vertical, .horizontal]) {
                    Text((showHeaders ? response.headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n") + "\n\n" : "")
                         + response.prettyBody)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(HIGMetrics.barPadding)
                }
            }
        } else if let message = http.message {
            Text(message).font(.callout).padding(HIGMetrics.barPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ContentUnavailableView("No Response", systemImage: "network",
                                   description: Text("Send a request from Navigator ▸ Data, or press ⌘↩ in a .http file."))
        }
    }
}
#endif
