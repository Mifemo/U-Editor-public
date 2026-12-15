import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Sheets of Product ▸ Specialty Tools.
enum NicheSheet: Identifiable {
    case gcode(text: String)
    case sdef(appPath: String?, xml: String?)

    var id: String {
        switch self {
        case .gcode: return "gcode"
        case .sdef: return "sdef"
        }
    }
}

struct NicheSheetView: View {
    let sheet: NicheSheet
    var onClose: () -> Void

    var body: some View {
        switch sheet {
        case .gcode(let text): GCodePreviewView(text: text, onClose: onClose)
        case .sdef(let appPath, let xml): SDEFBrowserView(appPath: appPath, xml: xml, onClose: onClose)
        }
    }
}

/// Top view of a G-code toolpath with a layer slider.
struct GCodePreviewView: View {
    let text: String
    var onClose: () -> Void

    @State private var path = GCodeToolpath()
    @State private var loaded = false
    @State private var layer = 0.0
    @State private var showRapids = true

    private var layerIndex: Int { min(Int(layer), max(0, path.layers.count - 1)) }

    var body: some View {
        VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
            Text("G-code Toolpath")
                .font(.title2.weight(.semibold))
            if !loaded {
                ProgressView("Reading G-code…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if path.segments.isEmpty {
                ContentUnavailableView("No Moves Found", systemImage: "scribble.variable",
                                       description: Text("The document has no G0, G1, G2 or G3 moves."))
            } else {
                canvas
                controls
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(HIGMetrics.barPadding)
        .frame(minWidth: 520, idealWidth: 680, minHeight: 460, idealHeight: 560)
        .task(id: text) {
            let source = text
            path = await Task.detached { GCodeParser.parse(source) }.value
            layer = Double(max(0, path.layers.count - 1))
            loaded = true
        }
    }

    private var controls: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Text("Layer")
            Slider(value: $layer, in: 0...Double(max(1, path.layers.count - 1)), step: 1)
                .disabled(path.layers.count < 2)
                .accessibilityLabel("Layer")
                .accessibilityValue("\(layerIndex + 1) of \(max(1, path.layers.count))")
            Text("\(layerIndex + 1) / \(max(1, path.layers.count))")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Toggle("Show rapid moves", isOn: $showRapids)
        }
    }

    private var summary: String {
        let z = path.layers.indices.contains(layerIndex) ? path.layers[layerIndex].z : 0
        let width = path.maximum.x - path.minimum.x, depth = path.maximum.y - path.minimum.y
        return String(format: "Z %.2f mm · %.0f × %.0f mm · cutting %.0f mm · rapid %.0f mm", z, width, depth,
                      path.cuttingLength, path.rapidLength)
    }

    private var canvas: some View {
        Canvas { context, size in
            let bounds = path
            let width = max(bounds.maximum.x - bounds.minimum.x, 0.001)
            let height = max(bounds.maximum.y - bounds.minimum.y, 0.001)
            let inset = 12.0
            let canvasWidth = Double(size.width), canvasHeight = Double(size.height)
            let scale = min((canvasWidth - 2 * inset) / width, (canvasHeight - 2 * inset) / height)
            func point(_ p: GCodePoint) -> CGPoint {
                CGPoint(x: CGFloat(inset + (p.x - bounds.minimum.x) * scale),
                        y: CGFloat(canvasHeight - inset - (p.y - bounds.minimum.y) * scale))
            }
            var past = Path(), current = Path(), rapid = Path()
            let activeLayer = layerIndex
            for segment in path.segments {
                if segment.kind == .rapid {
                    if showRapids, segment.layer <= activeLayer {
                        rapid.move(to: point(segment.start)); rapid.addLine(to: point(segment.end))
                    }
                    continue
                }
                guard segment.isCutting, segment.layer <= activeLayer else { continue }
                if segment.layer == activeLayer {
                    current.move(to: point(segment.start)); current.addLine(to: point(segment.end))
                } else {
                    past.move(to: point(segment.start)); past.addLine(to: point(segment.end))
                }
            }
            context.stroke(rapid, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            context.stroke(past, with: .color(.secondary), lineWidth: 1)
            context.stroke(current, with: .color(.accentColor), lineWidth: 1.5)
        }
        .frame(minHeight: 300)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement()
        .accessibilityLabel("Toolpath, top view")
        .accessibilityValue("\(path.segments.count) moves in \(path.layers.count) layers")
    }
}

/// Browses the suites, commands and classes of an app's scripting dictionary (`sdef`).
struct SDEFBrowserView: View {
    let appPath: String?
    let xml: String?
    var onClose: () -> Void

    @State private var dictionary: SDEFDictionary?
    @State private var failure: String?
    @State private var query = ""
    @State private var selection: String?

    private var shown: SDEFDictionary {
        SDEFParser.filter(dictionary ?? SDEFDictionary(), query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
            Text(title).font(.title2.weight(.semibold))
            if let failure {
                ContentUnavailableView("Dictionary Unavailable", systemImage: "book.closed",
                                       description: Text(failure))
            } else if dictionary == nil {
                ProgressView("Reading dictionary…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TextField("Filter", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Filter Dictionary")
                HSplitView {
                    List(selection: $selection) {
                        ForEach(shown.suites, id: \.name) { suite in
                            Section(suite.name) {
                                ForEach(suite.commands, id: \.name) { command in
                                    Label(command.name, systemImage: command.isEvent ? "bolt" : "terminal")
                                        .tag("\(suite.name)|c|\(command.name)")
                                }
                                ForEach(suite.classes, id: \.name) { cls in
                                    Label(cls.name, systemImage: "cube").tag("\(suite.name)|k|\(cls.name)")
                                }
                                ForEach(suite.enumerations, id: \.name) { item in
                                    Label(item.name, systemImage: "list.bullet").tag("\(suite.name)|e|\(item.name)")
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar)
                    .frame(minWidth: 220, idealWidth: 260)
                    detail.frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            HStack {
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(HIGMetrics.barPadding)
        .frame(minWidth: 620, idealWidth: 760, minHeight: 440, idealHeight: 540)
        .task { await load() }
    }

    private var title: String {
        if let name = dictionary?.title, !name.isEmpty { return name }
        if let appPath { return ((appPath as NSString).lastPathComponent as NSString).deletingPathExtension }
        return "AppleScript Dictionary"
    }

    @ViewBuilder private var detail: some View {
        let parts = (selection ?? "").components(separatedBy: "|")
        if parts.count == 3, let suite = dictionary?.suites.first(where: { $0.name == parts[0] }) {
            ScrollView {
                VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
                    switch parts[1] {
                    case "c":
                        if let command = suite.commands.first(where: { $0.name == parts[2] }) { commandDetail(command) }
                    case "k":
                        if let cls = suite.classes.first(where: { $0.name == parts[2] }) { classDetail(cls) }
                    default:
                        if let item = suite.enumerations.first(where: { $0.name == parts[2] }) {
                            Text(item.name).font(.headline)
                            ForEach(item.values, id: \.self) { Text($0).font(.body.monospaced()) }
                        }
                    }
                }
                .padding(HIGMetrics.barPadding)
                .textSelection(.enabled)
            }
        } else {
            ContentUnavailableView("Select an Item", systemImage: "sidebar.left")
        }
    }

    @ViewBuilder private func commandDetail(_ command: SDEFCommand) -> some View {
        Text(command.name).font(.headline)
        Text(command.signature).font(.body.monospaced())
        if !command.summary.isEmpty { Text(command.summary).foregroundStyle(.secondary) }
        ForEach(command.parameters, id: \.name) { parameter in
            Text("**\(parameter.name)** \(parameter.type)\(parameter.isOptional ? " (optional)" : "")")
            if !parameter.summary.isEmpty { Text(parameter.summary).font(.callout).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func classDetail(_ cls: SDEFClass) -> some View {
        Text(cls.name).font(.headline)
        if let parent = cls.inherits { Text("Inherits from \(parent)").foregroundStyle(.secondary) }
        if !cls.summary.isEmpty { Text(cls.summary).foregroundStyle(.secondary) }
        ForEach(cls.properties, id: \.name) { property in
            Text("**\(property.name)** \(property.type)\(property.isOptional ? " (read-only)" : "")")
        }
        if !cls.elements.isEmpty { Text("Contains: " + cls.elements.joined(separator: ", ")) }
    }

    private func load() async {
        var data: Data?
        if let xml {
            data = Data(xml.utf8)
        } else if let appPath {
            data = await Task.detached { Self.runSDEF(appPath) }.value
        }
        guard let data, !data.isEmpty, let parsed = SDEFParser.parse(data) else {
            failure = appPath == nil ? "The document is not a valid scripting dictionary."
                : "This app has no scripting dictionary, or it could not be read."
            return
        }
        dictionary = parsed
    }

    /// Runs `/usr/bin/sdef <app>` and returns its XML.
    private nonisolated static func runSDEF(_ appPath: String) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sdef")
        process.arguments = [appPath]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}
#endif
