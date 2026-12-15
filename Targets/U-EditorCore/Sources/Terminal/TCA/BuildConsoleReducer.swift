import Foundation
import ComposableArchitecture

// MARK: - State

/// Parsed build messages with filter, search and sort settings.
@ObservableState
struct BuildConsoleState: Equatable {
    var errors: [CompilerError] = []
    var selectedErrorID: UUID? = nil
    var severityFilter: Set<ErrorSeverity> = [.error, .warning, .note]
    var searchText: String = ""
    var sortBy: SortOption = .severity

    var filteredErrors: [CompilerError] {
        errors
            .filter { severityFilter.contains($0.severity) }
            .filter { searchText.isEmpty || $0.message.localizedCaseInsensitiveContains(searchText) }
            .sorted { error1, error2 in
                switch sortBy {
                case .severity:
                    let severityOrder: [ErrorSeverity] = [.error, .warning, .note]
                    let idx1 = severityOrder.firstIndex(of: error1.severity) ?? 0
                    let idx2 = severityOrder.firstIndex(of: error2.severity) ?? 0
                    return idx1 < idx2
                case .file:
                    return error1.file.lastPathComponent < error2.file.lastPathComponent
                case .line:
                    return error1.lineNumber < error2.lineNumber
                }
            }
    }

    /// Sort order for build messages.
    enum SortOption: String, CaseIterable {
        case severity
        case file
        case line
    }
}

// MARK: - Actions

/// Parse output, add/clear errors, select, filter, search, sort and jump to a message.
enum BuildConsoleAction: Sendable {
    case parseOutput([String])
    case addError(CompilerError)
    case clearErrors
    case selectError(UUID?)
    case toggleSeverityFilter(ErrorSeverity)
    case updateSearchText(String)
    case setSortOption(BuildConsoleState.SortOption)
    case jumpToError(CompilerError)
}

// MARK: - Reducer

/// Reducer for the build console.
@Reducer
struct BuildConsoleReducer {
    func reduce(into state: inout BuildConsoleState, action: BuildConsoleAction) -> Effect<BuildConsoleAction> {
        switch action {
        case .parseOutput(let lines):
            let newErrors = CompilerErrorParser.parseMultiple(lines: lines)
            state.errors.append(contentsOf: newErrors)
            return .none

        case .addError(let error):
            state.errors.append(error)
            return .none

        case .clearErrors:
            state.errors.removeAll()
            state.selectedErrorID = nil
            return .none

        case .selectError(let id):
            state.selectedErrorID = id
            return .none

        case .toggleSeverityFilter(let severity):
            if state.severityFilter.contains(severity) {
                state.severityFilter.remove(severity)
            } else {
                state.severityFilter.insert(severity)
            }
            return .none

        case .updateSearchText(let text):
            state.searchText = text
            return .none

        case .setSortOption(let option):
            state.sortBy = option
            return .none

        case .jumpToError:
            // This would be handled by a separate editor action
            return .none
        }
    }
}

// MARK: - Environment

/// Dependencies of the build console.
struct BuildConsoleEnvironment {
    // Could include functions to interact with editor, LSP, etc.
}
