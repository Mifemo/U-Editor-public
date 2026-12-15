import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Bottom panel ▸ Environment: what the REPL helper scripts report, RStudio-style. Variables, plots and data frames
/// of the running R or Python REPL, plus the Python interpreter picker.
struct ReplPanesView: View {
    @ObservedObject var bridge: ReplBridge
    /// The project folder (empty in Document mode).
    let projectRoot: String
    var onStartRepl: () -> Void

    private enum Pane: String, CaseIterable, Identifiable {
        case variables = "Variables", plots = "Plots", data = "Data", help = "Help", packages = "Packages"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .variables: return "list.bullet.rectangle"
            case .plots: return "chart.xyaxis.line"
            case .data: return "tablecells"
            case .help: return "questionmark.circle"
            case .packages: return "shippingbox"
            }
        }
    }

    @State private var pane: Pane = .variables
    @State private var plotIndex: Int?
    @State private var tableName: String?
    @State private var language = "python"
    @StateObject private var info = ReplInfoModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Picker("Pane", selection: $pane) {
                    ForEach(Pane.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if pane == .help || pane == .packages {
                    Picker("Language", selection: $language) {
                        ForEach(ReplHelp.languageIds, id: \.self) { Text(Self.languageName($0)).tag($0) }
                    }
                    .fixedSize()
                    .accessibilityLabel("Language")
                }
                interpreterMenu
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, HIGMetrics.tightSpacing)
            Divider()
            if pane == .help {
                ReplHelpView(model: info, languageId: language, interpreter: bridge.interpreter, projectRoot: projectRoot)
            } else if pane == .packages {
                ReplPackagesView(model: info, languageId: language, interpreter: bridge.interpreter, projectRoot: projectRoot)
            } else if !bridge.isActive {
                ContentUnavailableView {
                    Label("No REPL Running", systemImage: "terminal")
                } description: {
                    Text("Start a Python or R REPL to see its variables, plots and data here.")
                } actions: {
                    Button("Start REPL", action: onStartRepl)
                }
            } else {
                switch pane {
                case .variables: variables
                case .plots: plotsPane
                case .data: dataPane
                case .help, .packages: EmptyView()
                }
            }
        }
        .onAppear { bridge.refreshInterpreters(projectRoot: projectRoot) }
    }

    private static func languageName(_ id: String) -> String {
        LanguagePackStore.shared.pack(id: id)?.name ?? id
    }

    // MARK: Interpreter

    private var interpreterMenu: some View {
        Menu {
            Button {
                bridge.chooseInterpreter(nil, projectRoot: projectRoot)
            } label: {
                if bridge.interpreter == nil { Label("Automatic", systemImage: "checkmark") } else { Text("Automatic") }
            }
            Divider()
            ForEach(bridge.interpreters) { choice in
                Button {
                    bridge.chooseInterpreter(choice, projectRoot: projectRoot)
                } label: {
                    if bridge.interpreter == choice { Label(choice.label, systemImage: "checkmark") } else { Text(choice.label) }
                }
            }
        } label: {
            Label(bridge.interpreter?.label ?? "Python Interpreter", systemImage: "chevron.left.forwardslash.chevron.right")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose the Python interpreter for Run and the REPL")
        .accessibilityLabel("Python Interpreter")
    }

    // MARK: Variables

    @ViewBuilder private var variables: some View {
        if bridge.snapshot.variables.isEmpty {
            ContentUnavailableView("No Variables", systemImage: "list.bullet.rectangle",
                                   description: Text("Variables you create in the REPL appear here."))
        } else {
            Table(bridge.snapshot.variables) {
                TableColumn("Name", value: \.name)
                TableColumn("Type", value: \.type)
                TableColumn("Value", value: \.summary)
            }
        }
    }

    // MARK: Plots

    @ViewBuilder private var plotsPane: some View {
        if bridge.plots.isEmpty {
            ContentUnavailableView("No Plots", systemImage: "chart.xyaxis.line",
                                   description: Text("Plots from matplotlib or R graphics appear here."))
        } else {
            let index = min(plotIndex ?? bridge.plots.count - 1, bridge.plots.count - 1)
            let url = bridge.plots[index]
            VStack(spacing: 0) {
                if let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(HIGMetrics.controlSpacing)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Plot \(index + 1) of \(bridge.plots.count)")
                } else {
                    ContentUnavailableView("Can’t Read Plot", systemImage: "exclamationmark.triangle")
                }
                Divider()
                HStack(spacing: HIGMetrics.controlSpacing) {
                    IconButton("Previous Plot", systemImage: "chevron.left") { plotIndex = max(0, index - 1) }
                        .disabled(index == 0)
                    Text("\(index + 1) of \(bridge.plots.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    IconButton("Next Plot", systemImage: "chevron.right") {
                        plotIndex = index + 1 >= bridge.plots.count - 1 ? nil : index + 1
                    }
                    .disabled(index >= bridge.plots.count - 1)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                .controlSize(.small)
                .padding(.horizontal, HIGMetrics.controlSpacing)
                .padding(.vertical, HIGMetrics.tightSpacing)
            }
        }
    }

    // MARK: Data

    @ViewBuilder private var dataPane: some View {
        if bridge.tables.isEmpty {
            ContentUnavailableView("No Data Frames", systemImage: "tablecells",
                                   description: Text("Data frames, matrices and arrays from the REPL appear here."))
        } else {
            let table = bridge.tables.first { $0.name == tableName } ?? bridge.tables[0]
            VStack(spacing: 0) {
                HStack {
                    Picker("Data", selection: Binding(get: { table.name }, set: { tableName = $0 })) {
                        ForEach(bridge.tables) { Text($0.name).tag($0.name) }
                    }
                    .fixedSize()
                    Text("\(table.rows.count) of \(table.totalRows) rows, \(table.columns.count) columns")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .controlSize(.small)
                .padding(.horizontal, HIGMetrics.controlSpacing)
                .padding(.vertical, HIGMetrics.tightSpacing)
                Divider()
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        row(table.columns, header: true)
                        ForEach(Array(table.rows.enumerated()), id: \.offset) { _, cells in
                            row(cells, header: false)
                        }
                    }
                    .padding(HIGMetrics.controlSpacing)
                }
            }
        }
    }

    private func row(_ cells: [String], header: Bool) -> some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                Text(cell)
                    .font(header ? .callout.weight(.semibold) : .callout.monospacedDigit())
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 110, alignment: .leading)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
#endif
