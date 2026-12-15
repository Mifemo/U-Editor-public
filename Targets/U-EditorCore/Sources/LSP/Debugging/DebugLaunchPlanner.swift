import Foundation
import LanguageKit

/// Decisions made before a debug session starts: which adapter to try first, with which arguments, and which
/// launch (or attach) request to send. Pure functions, so they are tested without an adapter.
enum DebugLaunchPlanner {
    /// `candidates` with the adapters that suit the selected launch.json configuration first (an adapter of exactly
    /// the configuration's `type` before a related one). The order is kept otherwise.
    static func ordered(
        _ candidates: [DebuggerInfo],
        configurations: [LaunchConfiguration],
        configurationName: String? = nil
    ) -> [DebuggerInfo] {
        guard candidates.count > 1, !configurations.isEmpty else { return candidates }
        let types = candidates.compactMap { $0.adapterType }
        guard let configuration = LaunchResolver.select(configurations, adapterTypes: types, name: configurationName) else {
            return candidates
        }
        var ranked: [(score: Int, index: Int)] = []
        for (index, info) in candidates.enumerated() {
            ranked.append((score: LaunchResolver.typeScore(configuration.type, info.adapterType), index: index))
        }
        ranked.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return ranked.map { candidates[$0.index] }
    }

    /// The adapter's command line arguments: task variables expanded, `${port}` replaced by the TCP port.
    static func adapterArguments(_ info: DebuggerInfo, variables: TaskVariables, port: Int?) -> [String] {
        var arguments = variables.expand(info.args)
        if let port {
            arguments = arguments.map { $0.replacingOccurrences(of: "${port}", with: String(port)) }
        }
        return arguments
    }

    /// The launch request for `adapter`: the language pack's `dap.launch` template overlaid with the matching
    /// launch.json configuration, placeholders expanded. Without a template and a configuration the file itself is
    /// the program.
    static func resolveLaunch(
        adapter: DebuggerInfo,
        pack: LanguagePack?,
        configurations: [LaunchConfiguration],
        configurationName: String? = nil,
        context: LaunchContext
    ) -> ResolvedLaunch {
        var types: [String] = []
        if let type = adapter.adapterType { types.append(type) }
        if let type = pack?.dap?.type, !types.contains(type) { types.append(type) }
        if let resolved = LaunchResolver.resolve(pack: pack, adapterTypes: types, configurations: configurations,
                                                 name: configurationName, context: context) {
            return resolved
        }
        return fallbackLaunch(context: context)
    }

    /// Launch arguments for languages whose pack has no `dap.launch`: run the file in its project folder.
    static func fallbackLaunch(context: LaunchContext) -> ResolvedLaunch {
        var arguments: [String: JSONValue] = ["request": .string("launch"), "stopOnEntry": .bool(false)]
        if let file = context.variables.file {
            arguments["program"] = .string(file)
            arguments["cwd"] = .string(context.variables.workspace ?? (file as NSString).deletingLastPathComponent)
        }
        return ResolvedLaunch(name: "Debug", type: nil, request: "launch", arguments: arguments)
    }

    /// An adapter that exits or stays silent while starting is reported with its install hint.
    static func startFailure(_ error: Error, adapter: DebuggerInfo) -> Error {
        guard let dapError = error as? DAPError else { return error }
        switch dapError {
        case .debuggerCrashed, .timeout, .debuggerNotRunning:
            return DAPError.adapterUnavailable(adapter.name, adapter.install)
        default:
            return error
        }
    }
}
