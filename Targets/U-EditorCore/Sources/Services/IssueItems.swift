import Foundation
import LanguageKit

/// One row of Navigator ▸ Issues: a problem of the open document (language server, structure checks, the language's
/// linter) or one found in the output of Build, Run and Test.
struct IssueItem: Identifiable, Equatable {
    /// Where the problem is: nil for the open document, else the file's absolute path.
    let path: String?
    /// 0-based.
    let line: Int
    /// 0-based, when the tool gave one.
    let column: Int?
    let severity: DiagnosticSeverity
    let message: String
    let source: String?

    var id: String { "\(path ?? "")#\(line)#\(column ?? -1)#\(severity.rawValue)#\(message)" }

    /// The problems of the open document.
    static func items(from diagnostics: [Diagnostic]) -> [IssueItem] {
        diagnostics.map {
            IssueItem(path: nil, line: $0.range.start.line, column: $0.range.start.character, severity: $0.severity,
                      message: $0.message, source: $0.source)
        }
    }

    /// The problems found in build output. Problems without a file are left out (nothing to open); a relative file
    /// is resolved against `workingDirectory`. Equal problems (compilers repeat them) appear once.
    static func items(from problems: [Problem], workingDirectory: String, source: String? = nil) -> [IssueItem] {
        var seen = Set<String>()
        var result: [IssueItem] = []
        for problem in problems {
            guard let file = problem.file, !file.isEmpty else { continue }
            let item = IssueItem(path: PackTooling.absolutePath(file, relativeTo: workingDirectory),
                                 line: max(problem.line - 1, 0), column: problem.column.map { max($0 - 1, 0) },
                                 severity: DiagnosticSeverity(problem.severity), message: problem.message,
                                 source: source)
            if seen.insert(item.id).inserted { result.append(item) }
        }
        return result
    }

    /// The file name for display.
    var fileName: String? { path.map { ($0 as NSString).lastPathComponent } }
}

extension DiagnosticSeverity {
    /// The severity of a problem found by a build or lint tool.
    init(_ severity: ProblemSeverity) {
        switch severity {
        case .error: self = .error
        case .warning: self = .warning
        case .info: self = .information
        case .hint: self = .hint
        }
    }

    /// Title Case name, spoken by VoiceOver and shown in the filter menu.
    var title: String {
        switch self {
        case .error: return "Errors"
        case .warning: return "Warnings"
        case .information: return "Information"
        case .hint: return "Hints"
        }
    }

    /// Singular name for one row.
    var label: String {
        switch self {
        case .error: return "Error"
        case .warning: return "Warning"
        case .information: return "Information"
        case .hint: return "Hint"
        }
    }

    static let displayOrder: [DiagnosticSeverity] = [.error, .warning, .information, .hint]
}

/// The filter of the Issues panel: severities to show and text the message, file or source must contain.
struct IssueFilter: Equatable {
    var severities: Set<DiagnosticSeverity> = Set(DiagnosticSeverity.displayOrder)
    var text = ""

    /// True when nothing is filtered out.
    var isDefault: Bool {
        severities.count == DiagnosticSeverity.displayOrder.count
            && text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func matches(_ item: IssueItem) -> Bool {
        guard severities.contains(item.severity) else { return false }
        let query = text.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return true }
        return item.message.localizedCaseInsensitiveContains(query)
            || (item.fileName?.localizedCaseInsensitiveContains(query) ?? false)
            || (item.source?.localizedCaseInsensitiveContains(query) ?? false)
    }

    /// The matching items, most severe first, then by file and line.
    func apply(_ items: [IssueItem]) -> [IssueItem] {
        let sorted = items.filter(matches).sorted { lhs, rhs in
            if lhs.severity != rhs.severity { return lhs.severity < rhs.severity }
            if (lhs.path ?? "") != (rhs.path ?? "") { return (lhs.path ?? "") < (rhs.path ?? "") }
            if lhs.line != rhs.line { return lhs.line < rhs.line }
            return (lhs.column ?? 0) < (rhs.column ?? 0)
        }
        // Identical rows would share an id in the list.
        var seen = Set<String>()
        return sorted.filter { seen.insert($0.id).inserted }
    }
}
