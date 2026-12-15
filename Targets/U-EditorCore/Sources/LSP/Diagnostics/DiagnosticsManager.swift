import Foundation

// MARK: - Diagnostic Models

/// App-level diagnostic: range, severity, message, source and code.
struct Diagnostic: Codable, Sendable, Identifiable {
    let id: UUID = UUID()
    let range: LSPRange
    let severity: DiagnosticSeverity
    let code: String?
    let source: String?
    let message: String
    let relatedInformation: [DiagnosticRelatedInformation]?

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case range, severity, code, source, message, relatedInformation
    }
}

/// Severity ordered from most to least severe (error < warning < information < hint); provides gutter icon and color.
enum DiagnosticSeverity: Int, Codable, Sendable, Comparable {
    case error = 1
    case warning = 2
    case information = 3
    case hint = 4

    /// Orders by severity so `min` yields the most severe.
    static func < (lhs: DiagnosticSeverity, rhs: DiagnosticSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var icon: String {
        switch self {
        case .error: return "🔴"
        case .warning: return "🟡"
        case .information: return "🔵"
        case .hint: return "💡"
        }
    }

    var color: String {
        switch self {
        case .error: return "#FF0000"
        case .warning: return "#FFA500"
        case .information: return "#0000FF"
        case .hint: return "#008000"
        }
    }
}

/// A related location and message for a diagnostic.
struct DiagnosticRelatedInformation: Codable, Sendable {
    let location: LSPLocation
    let message: String
}

/// A diagnostic prepared for display in the editor gutter.
struct GutterDiagnosticMarker: Sendable, Identifiable {
    let id: UUID = UUID()
    let line: Int
    let diagnostic: Diagnostic
    let severity: DiagnosticSeverity

    var icon: String { severity.icon }
    var color: String { severity.color }
}

// MARK: - Aggregated Diagnostics

/// All diagnostics of one file, with grouping by line and aggregate counts.
struct DiagnosticCollection: Sendable {
    let fileURI: String
    let diagnostics: [Diagnostic]

    var byLine: [Int: [Diagnostic]] {
        Dictionary(grouping: diagnostics, by: { $0.range.start.line })
    }

    var mostSevereDiagnostic: Diagnostic? {
        diagnostics.min { $0.severity < $1.severity }
    }

    var counts: DiagnosticCounts {
        DiagnosticCounts(diagnostics: diagnostics)
    }
}

/// Per-severity totals.
struct DiagnosticCounts: Sendable {
    let errors: Int
    let warnings: Int
    let information: Int
    let hints: Int

    /// Counts the diagnostics per severity.
    init(diagnostics: [Diagnostic]) {
        self.errors = diagnostics.filter { $0.severity == .error }.count
        self.warnings = diagnostics.filter { $0.severity == .warning }.count
        self.information = diagnostics.filter { $0.severity == .information }.count
        self.hints = diagnostics.filter { $0.severity == .hint }.count
    }

    var total: Int { errors + warnings + information + hints }
}

// MARK: - Diagnostics Manager

/// Collects `publishDiagnostics` notifications from every language server and exposes them per file; observers are called on each change.
actor DiagnosticsManager {
    private var diagnosticsByFile: [String: DiagnosticCollection] = [:]
    private var diagnosticsChangeObservers: [@Sendable (DiagnosticCollection) -> Void] = []
    private weak var serverManager: LSPServerManager?

    /// Creates a manager; it subscribes to servers as they start.
    init(serverManager: LSPServerManager? = nil) {
        self.serverManager = serverManager
    }

    // MARK: - Public API

    /// Get all diagnostics
    func getAll() -> [DiagnosticCollection] {
        Array(diagnosticsByFile.values)
    }

    /// Get diagnostics for a specific file URI
    func diagnosticsFor(_ fileURI: String) -> DiagnosticCollection? {
        diagnosticsByFile[fileURI]
    }

    /// Get diagnostics at a specific line in a file
    func diagnosticsAt(fileURI: String, line: Int) -> [Diagnostic] {
        diagnosticsByFile[fileURI]?.byLine[line] ?? []
    }

    /// Get counts of all diagnostics
    func counts() -> DiagnosticCounts {
        let allDiagnostics = diagnosticsByFile.values.flatMap { $0.diagnostics }
        return DiagnosticCounts(diagnostics: allDiagnostics)
    }

    /// Clear diagnostics for a file
    func clearDiagnostics(for fileURI: String) {
        diagnosticsByFile.removeValue(forKey: fileURI)
    }

    /// Clear all diagnostics
    func clearAll() {
        diagnosticsByFile.removeAll()
    }

    /// Update diagnostics for a file
    func updateDiagnostics(_ diagnostics: [Diagnostic], for fileURI: String) {
        let collection = DiagnosticCollection(fileURI: fileURI, diagnostics: diagnostics)
        diagnosticsByFile[fileURI] = collection
        notifyObservers(collection)
    }

    /// Subscribe to diagnostic changes
    func subscribe(_ observer: @escaping @Sendable (DiagnosticCollection) -> Void) {
        diagnosticsChangeObservers.append(observer)
    }

    // MARK: - Integration with LSP Server

    /// Start listening for publishDiagnostics notifications
    func startListening(for language: String) async throws {
        guard let serverManager = serverManager else { return }
        guard let server = await serverManager.serverForLanguageIfInitialized(language) else { return }

        await server.subscribe(to: "textDocument/publishDiagnostics") { [weak self] params in
            Task { [weak self] in
                await self?.handlePublishDiagnostics(params)
            }
        }
    }

    // MARK: - Private

    /// Converts a `publishDiagnostics` payload into a `DiagnosticCollection`, replacing the previous one for that file.
    private func handlePublishDiagnostics(_ params: AnyCodable) {
        guard let dict = params.value as? [String: Any],
              let uri = dict["uri"] as? String,
              let diagnosticsArray = dict["diagnostics"] as? [[String: Any]] else {
            return
        }

        let diagnostics = diagnosticsArray.compactMap { dict -> Diagnostic? in
            guard let rangeDict = dict["range"] as? [String: Any],
                  let messageStr = dict["message"] as? String else {
                return nil
            }

            let range = parseLSPRange(rangeDict)
            let severity = parseSeverity(dict["severity"])
            let code = dict["code"] as? String
            let source = dict["source"] as? String

            return Diagnostic(
                range: range,
                severity: severity,
                code: code,
                source: source,
                message: messageStr,
                relatedInformation: nil
            )
        }

        updateDiagnostics(diagnostics, for: uri)
    }

    /// Reads a range dictionary from a loosely typed payload.
    private func parseLSPRange(_ dict: [String: Any]) -> LSPRange {
        let startDict = dict["start"] as? [String: Any] ?? [:]
        let endDict = dict["end"] as? [String: Any] ?? [:]

        let start = LSPPosition(
            line: (startDict["line"] as? Int) ?? 0,
            character: (startDict["character"] as? Int) ?? 0
        )
        let end = LSPPosition(
            line: (endDict["line"] as? Int) ?? 0,
            character: (endDict["character"] as? Int) ?? 0
        )

        return LSPRange(start: start, end: end)
    }

    /// Maps the LSP severity number (1...4) to `DiagnosticSeverity`; unknown values become `.information`.
    private func parseSeverity(_ value: Any?) -> DiagnosticSeverity {
        guard let num = value as? Int else { return .warning }
        return DiagnosticSeverity(rawValue: num) ?? .warning
    }

    /// Calls all registered observers.
    private func notifyObservers(_ collection: DiagnosticCollection) {
        for observer in diagnosticsChangeObservers {
            observer(collection)
        }
    }
}
