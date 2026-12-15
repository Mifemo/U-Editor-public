import Foundation

// MARK: - Launch configuration

/// One entry of a `launch.json` (`.u-editor/launch.json` or VS Code's `.vscode/launch.json`).
///
/// `name`, `type` and `request` are pulled out of the entry; every other key (`program`, `args`, `cwd`, `env`,
/// adapter specific options, ...) stays in `properties`, unexpanded. The platform blocks `osx` / `linux` / `windows`
/// are already merged into `properties` for the platform this code runs on.
public struct LaunchConfiguration: Sendable, Equatable {
    public var name: String
    /// Debug adapter type (`python`, `pwa-node`, `lldb`, `cppdbg`, `go`, ...).
    public var type: String?
    /// `launch` (default) or `attach`.
    public var request: String
    public var properties: [String: JSONValue]

    public init(name: String, type: String? = nil, request: String = "launch", properties: [String: JSONValue] = [:]) {
        self.name = name
        self.type = type
        self.request = request
        self.properties = properties
    }
}

// MARK: - Reading launch.json

/// Reads launch configurations from `.u-editor/launch.json` and `.vscode/launch.json` (JSON with comments and
/// trailing commas, like VS Code accepts).
public enum LaunchConfigurationFile {
    /// Searched in this order. When both files define a configuration with the same name, the first one wins.
    public static let relativePaths = [".u-editor/launch.json", ".vscode/launch.json"]

    /// Configurations of both files for the project folder `workspace`. Missing or broken files are skipped.
    public static func load(workspace: String) -> [LaunchConfiguration] {
        var result: [LaunchConfiguration] = []
        var names = Set<String>()
        for relative in relativePaths {
            let path = URL(fileURLWithPath: workspace).appendingPathComponent(relative).path
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for configuration in parse(text) where names.insert(configuration.name).inserted {
                result.append(configuration)
            }
        }
        return result
    }

    /// The entries of `configurations` in `text`. Anything that is not valid JSON, or has no `configurations`
    /// array, gives an empty list; entries that are not objects are skipped.
    public static func parse(_ text: String) -> [LaunchConfiguration] {
        let plain = strippingComments(text)
        guard let data = plain.data(using: .utf8),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let members) = root,
              case .array(let entries)? = members["configurations"] else { return [] }

        var result: [LaunchConfiguration] = []
        for entry in entries {
            guard case .object(var properties) = entry else { continue }
            // Platform specific overrides: the block of this platform is merged in, the others are dropped.
            let platformBlock = properties[platformKey]?.objectValue
            for key in ["osx", "linux", "windows"] { properties.removeValue(forKey: key) }
            if let platformBlock {
                for (key, value) in platformBlock { properties[key] = value }
            }
            var name = "Unnamed"
            if case .string(let value)? = properties.removeValue(forKey: "name") { name = value }
            var type: String?
            if case .string(let value)? = properties.removeValue(forKey: "type") { type = value }
            var request = "launch"
            if case .string(let value)? = properties.removeValue(forKey: "request") { request = value }
            result.append(LaunchConfiguration(name: name, type: type, request: request, properties: properties))
        }
        return result
    }

    /// The key of the platform block (`osx`, `linux`) that applies on this system.
    static var platformKey: String {
        #if os(macOS)
        return "osx"
        #else
        return "linux"
        #endif
    }

    // MARK: JSON with comments

    /// `text` as plain JSON: `//` and `/* */` comments and trailing commas before `}` or `]` are removed (inside
    /// strings nothing changes), and so is a leading byte order mark.
    public static func strippingComments(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var stripped = String.UnicodeScalarView()
        var index = scalars.first == "\u{FEFF}" ? 1 : 0
        var inString = false
        while index < scalars.count {
            let scalar = scalars[index]
            let next: Unicode.Scalar? = index + 1 < scalars.count ? scalars[index + 1] : nil
            if inString {
                stripped.append(scalar)
                if scalar == "\\", let next {
                    stripped.append(next)
                    index += 2
                    continue
                }
                if scalar == "\"" { inString = false }
                index += 1
            } else if scalar == "\"" {
                inString = true
                stripped.append(scalar)
                index += 1
            } else if scalar == "/", next == "/" {
                // Up to the end of the line; the line break itself stays.
                index += 2
                while index < scalars.count, scalars[index] != "\n" { index += 1 }
            } else if scalar == "/", next == "*" {
                index += 2
                while index + 1 < scalars.count, !(scalars[index] == "*" && scalars[index + 1] == "/") { index += 1 }
                index = min(index + 2, scalars.count)
                stripped.append(" ")
            } else {
                stripped.append(scalar)
                index += 1
            }
        }
        return removingTrailingCommas(String(stripped))
    }

    private static func removingTrailingCommas(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var inString = false
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if inString {
                result.append(scalar)
                if scalar == "\\", index + 1 < scalars.count {
                    result.append(scalars[index + 1])
                    index += 2
                    continue
                }
                if scalar == "\"" { inString = false }
            } else if scalar == "\"" {
                inString = true
                result.append(scalar)
            } else if scalar == "," {
                var lookahead = index + 1
                while lookahead < scalars.count, isWhitespace(scalars[lookahead]) { lookahead += 1 }
                let closes = lookahead < scalars.count && (scalars[lookahead] == "}" || scalars[lookahead] == "]")
                if !closes { result.append(scalar) }
            } else {
                result.append(scalar)
            }
            index += 1
        }
        return String(result)
    }

    private static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r"
    }
}

// MARK: - Variables

/// What `${...}` placeholders in a launch configuration stand for. Besides the task variables (`${file}`, `${fileDir}`,
/// `${fileBase}`, `${fileBasenameNoExtension}`, `${workspace}`, `${workspaceBase}`, `${word}`, `${selection}`) the VS Code
/// names work: `${workspaceFolder}`, `${workspaceFolderBasename}`, `${fileDirname}`, `${fileBasename}`, `${fileExtname}`,
/// `${relativeFile}`, `${relativeFileDirname}`, `${cwd}`, `${lineNumber}`, `${selectedText}`, `${userHome}`,
/// `${pathSeparator}` / `${/}` and `${env:NAME}`. Unknown placeholders (`${input:x}`, `${command:x}`) stay as they are;
/// known ones without a value, and unset environment variables, expand to nothing.
public struct LaunchContext: Sendable, Equatable {
    public var variables: TaskVariables
    public var environment: [String: String]
    /// 1-based line of the caret, for `${lineNumber}`.
    public var lineNumber: Int?

    public init(variables: TaskVariables = TaskVariables(),
                environment: [String: String] = ProcessInfo.processInfo.environment,
                lineNumber: Int? = nil) {
        self.variables = variables
        self.environment = environment
        self.lineNumber = lineNumber
    }

    /// Variable name (without `${}`) to value.
    public var values: [String: String] {
        var map = variables.values
        let workspace = variables.workspace ?? ""
        let file = variables.file ?? ""
        let base = map["fileBase"] ?? ""
        let withoutExtension = map["fileBasenameNoExtension"] ?? ""
        map["workspaceFolder"] = workspace
        map["workspaceFolderBasename"] = map["workspaceBase"] ?? ""
        map["cwd"] = workspace
        map["fileDirname"] = map["fileDir"] ?? ""
        map["fileBasename"] = base
        map["fileExtname"] = String(base.dropFirst(withoutExtension.count))
        map["selectedText"] = variables.selection
        map["lineNumber"] = lineNumber.map { String($0) } ?? ""
        map["userHome"] = environment["HOME"] ?? ""
        map["pathSeparator"] = "/"
        map["/"] = "/"
        if !workspace.isEmpty, file.hasPrefix(workspace + "/") {
            let relative = String(file.dropFirst(workspace.count + 1))
            map["relativeFile"] = relative
            map["relativeFileDirname"] = TaskVariables.directory(of: relative)
        } else {
            map["relativeFile"] = file
            map["relativeFileDirname"] = map["fileDir"] ?? ""
        }
        return map
    }

    /// `text` with every known placeholder replaced (one pass: a value that itself contains `${...}` is kept).
    public func expand(_ text: String) -> String {
        guard text.contains("${") else { return text }
        let values = self.values
        var result = ""
        var rest = Substring(text)
        while let open = rest.range(of: "${") {
            result += rest[rest.startIndex..<open.lowerBound]
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.firstIndex(of: "}") else {
                result += rest[open.lowerBound...]
                return result
            }
            let name = String(afterOpen[afterOpen.startIndex..<close])
            if let value = values[name] {
                result += value
            } else if name.hasPrefix("env:") {
                result += environment[String(name.dropFirst(4))] ?? ""
            } else {
                result += "${" + name + "}"
            }
            rest = afterOpen[afterOpen.index(after: close)...]
        }
        result += rest
        return result
    }

    /// `value` with every string (not the object keys) expanded.
    public func expand(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let text):
            return .string(expand(text))
        case .array(let items):
            return .array(items.map { expand($0) })
        case .object(let members):
            return .object(members.mapValues { expand($0) })
        case .null, .bool, .number:
            return value
        }
    }
}

// MARK: - Resolving

/// A launch (or attach) request ready for the debug adapter: the arguments of the DAP `launch` / `attach` request,
/// all placeholders expanded.
public struct ResolvedLaunch: Sendable, Equatable {
    public var name: String
    /// Adapter type sent to the adapter (`pwa-node`, `debugpy`, ...).
    public var type: String?
    /// `launch` or `attach`: which DAP request to send.
    public var request: String
    public var arguments: [String: JSONValue]
    /// The `launch.json` entry that was used, nil when only the language pack's template applies.
    public var configurationName: String?

    public init(name: String, type: String? = nil, request: String = "launch",
                arguments: [String: JSONValue] = [:], configurationName: String? = nil) {
        self.name = name
        self.type = type
        self.request = request
        self.arguments = arguments
        self.configurationName = configurationName
    }
}

/// Chooses a `launch.json` configuration and merges it over the language pack's `dap.launch` template.
public enum LaunchResolver {
    /// Keys of VS Code's `launch.json` that only its own client understands. They are not sent to the adapter.
    public static let clientOnlyKeys: Set<String> = [
        "preLaunchTask", "postDebugTask", "presentation", "internalConsoleOptions", "serverReadyAction",
        "debugServer", "osx", "linux", "windows",
    ]

    /// Groups of `type` names that mean the same adapter family.
    private static let typeGroups: [[String]] = [
        ["python", "debugpy"],
        ["node", "pwa-node", "node-terminal"],
        ["lldb", "lldb-dap", "lldb-vscode", "codelldb"],
        ["cppdbg", "gdb"],
        ["go", "delve", "dlv"],
        ["coreclr", "netcoredbg", "dotnet"],
        ["php", "xdebug", "php-debug"],
        ["ruby", "rdbg"],
        ["r", "r-debugger"],
        ["bashdb", "bash"],
        ["dart", "flutter"],
    ]

    /// How well a configuration of type `configType` suits an adapter of type `adapterType`: 2 for the same name
    /// (case-insensitive), 1 for a related one (`python` / `debugpy`, `lldb` / `lldb-dap`), 0 otherwise.
    public static func typeScore(_ configType: String?, _ adapterType: String?) -> Int {
        guard let first = configType?.lowercased(), let second = adapterType?.lowercased(),
              !first.isEmpty, !second.isEmpty else { return 0 }
        if first == second { return 2 }
        for group in typeGroups where group.contains(first) && group.contains(second) { return 1 }
        return 0
    }

    /// The configuration to use: the one called `name` if there is one, else the best match for `adapterTypes`
    /// (an exact type before a related one, then file order). Nil when none of them fits.
    public static func select(_ configurations: [LaunchConfiguration], adapterTypes: [String],
                              name: String? = nil) -> LaunchConfiguration? {
        if let name, let named = configurations.first(where: { $0.name == name }) { return named }
        var best: LaunchConfiguration?
        var bestScore = 0
        for configuration in configurations {
            var score = 0
            for adapterType in adapterTypes { score = max(score, typeScore(configuration.type, adapterType)) }
            if score > bestScore {
                best = configuration
                bestScore = score
            }
        }
        return best
    }

    /// The launch request for a file: the pack's `dap.launch` template, overlaid with the selected configuration
    /// (key by key), placeholders expanded. The template is dropped when the configuration asks for another
    /// request kind (an `attach` configuration does not inherit a `launch` template). Nil when there is neither a
    /// template nor a matching configuration.
    ///
    /// `adapterTypes` lists the chosen adapter's type first; it replaces a related `type` of the configuration
    /// (`node` becomes `pwa-node`), because the adapter only knows its own names.
    public static func resolve(pack: LanguagePack?, adapterTypes: [String], configurations: [LaunchConfiguration],
                               name: String? = nil, context: LaunchContext) -> ResolvedLaunch? {
        let template = pack?.dap?.launch?.objectValue
        let configuration = select(configurations, adapterTypes: adapterTypes, name: name)
        if template == nil && configuration == nil { return nil }

        let templateRequest = string(template?["request"]) ?? "launch"
        var request = templateRequest
        var type: String? = string(template?["type"]) ?? adapterTypes.first ?? pack?.dap?.type
        var arguments: [String: JSONValue] = [:]
        if let template, configuration == nil || configuration?.request == templateRequest {
            arguments = template
        }
        if let configuration {
            for (key, value) in configuration.properties { arguments[key] = value }
            request = configuration.request
            if let configType = configuration.type {
                type = adapterTypes.first(where: { typeScore(configType, $0) > 0 }) ?? configType
            }
        }

        let displayName = configuration?.name ?? ("Debug " + (pack?.name ?? "program"))
        arguments["request"] = .string(request)
        if let type { arguments["type"] = .string(type) }
        arguments["name"] = .string(displayName)
        for key in clientOnlyKeys { arguments.removeValue(forKey: key) }

        return ResolvedLaunch(name: displayName, type: type, request: request,
                              arguments: arguments.mapValues { context.expand($0) },
                              configurationName: configuration?.name)
    }

    private static func string(_ value: JSONValue?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }
}
