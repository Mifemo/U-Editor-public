import ArgumentParser

/// Value of the global `--format` option.
/// `json` makes `parse` and `build` print machine-readable JSON.
enum OutputFormat: String, ExpressibleByArgument, Sendable {
    case json
    case plaintext
    case ansi
    
    var description: String {
        switch self {
        case .json:
            "JSON format"
        case .plaintext:
            "Plain text format"
        case .ansi:
            "ANSI colored output"
        }
    }
}
