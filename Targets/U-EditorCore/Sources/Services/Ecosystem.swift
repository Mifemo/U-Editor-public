import Foundation
import LanguageKit

/// A build system or package manager U-Editor recognises from marker files in a project folder.
enum Ecosystem: String, CaseIterable, Sendable {
    case maven, gradle, swiftPM, xcode, dotnet, cmake, npm, cargo, go, composer, bundler, lazarus

    var displayName: String {
        switch self {
        case .maven: return "Maven"
        case .gradle: return "Gradle"
        case .swiftPM: return "Swift Package"
        case .xcode: return "Xcode"
        case .dotnet: return ".NET"
        case .cmake: return "CMake"
        case .npm: return "Node.js"
        case .cargo: return "Cargo"
        case .go: return "Go"
        case .composer: return "Composer"
        case .bundler: return "Bundler"
        case .lazarus: return "Lazarus"
        }
    }
}

/// An ecosystem found in a folder, with the marker file that proved it (relative name).
struct DetectedEcosystem: Equatable, Sendable {
    var ecosystem: Ecosystem
    var marker: String
}

/// Detects ecosystems and lists their tasks. Pure logic: callers pass file names, so it is testable with fixtures.
enum EcosystemDetector {
    /// Ecosystems whose marker is among the file names directly inside the project folder.
    static func detect(fileNames: [String]) -> [DetectedEcosystem] {
        let names = Set(fileNames)
        func first(_ candidates: [String]) -> String? { candidates.first { names.contains($0) } }
        func firstWithSuffix(_ suffixes: [String]) -> String? {
            fileNames.sorted().first { name in suffixes.contains { name.hasSuffix($0) } }
        }
        var found: [DetectedEcosystem] = []
        func add(_ ecosystem: Ecosystem, _ marker: String?) {
            if let marker { found.append(DetectedEcosystem(ecosystem: ecosystem, marker: marker)) }
        }
        add(.maven, first(["pom.xml"]))
        add(.gradle, first(["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]))
        add(.swiftPM, first(["Package.swift"]))
        add(.xcode, firstWithSuffix([".xcworkspace", ".xcodeproj"]))
        add(.dotnet, firstWithSuffix([".sln", ".csproj", ".fsproj", ".vbproj"]))
        add(.cmake, first(["CMakeLists.txt"]))
        add(.npm, first(["package.json"]))
        add(.cargo, first(["Cargo.toml"]))
        add(.go, first(["go.mod"]))
        add(.composer, first(["composer.json"]))
        add(.bundler, first(["Gemfile"]))
        add(.lazarus, firstWithSuffix([".lpi"]))
        return found
    }

    /// Detects in a real folder.
    static func detect(projectRoot: String) -> [DetectedEcosystem] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectRoot)) ?? []
        return detect(fileNames: names)
    }

    /// The common tasks of an ecosystem. npm scripts are listed by `ProjectTasks` already, so `.npm` gives only the
    /// install/outdated entries here; `fileNames` picks the package manager (pnpm, yarn, bun).
    static func tasks(for detected: DetectedEcosystem, fileNames: [String] = []) -> [ProjectTask] {
        let source = detected.ecosystem.displayName
        func task(_ name: String, _ command: String) -> ProjectTask {
            ProjectTask(name: name, command: command, cwd: nil, source: source)
        }
        switch detected.ecosystem {
        case .maven:
            return ["clean", "compile", "test", "package", "verify", "install", "dependency:tree",
                    "versions:display-dependency-updates"].map { task("mvn \($0)", "mvn \($0)") }
        case .gradle:
            let tool = fileNames.contains("gradlew") ? "./gradlew" : "gradle"
            return ["build", "test", "clean", "dependencies", "dependencyUpdates"].map { task("\(tool) \($0)", "\(tool) \($0)") }
        case .swiftPM:
            return [task("swift build", "swift build"), task("swift test", "swift test"),
                    task("swift package resolve", "swift package resolve"),
                    task("swift package update", "swift package update"),
                    task("swift package show-dependencies", "swift package show-dependencies")]
        case .xcode:
            return [task("Open in Xcode", "open -a Xcode '\(detected.marker)'"),
                    task("xcodebuild -list", "xcodebuild -list"),
                    task("xcodebuild build", "xcodebuild build"),
                    task("xcodebuild test", "xcodebuild test"),
                    task("simctl list devices", "xcrun simctl list devices available")]
        case .dotnet:
            return ["build", "test", "restore", "clean", "list package --outdated"].map { task("dotnet \($0)", "dotnet \($0)") }
        case .cmake:
            return [task("cmake configure (compile_commands.json)", "cmake -S . -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON"),
                    task("cmake build", "cmake --build build"),
                    task("ctest", "ctest --test-dir build")]
        case .npm:
            let manager = fileNames.contains("pnpm-lock.yaml") ? "pnpm"
                : fileNames.contains("yarn.lock") ? "yarn"
                : (fileNames.contains("bun.lockb") || fileNames.contains("bun.lock")) ? "bun" : "npm"
            return [task("\(manager) install", "\(manager) install"), task("\(manager) outdated", "\(manager) outdated")]
        case .cargo:
            return ["build", "test", "run", "check", "clippy", "outdated"].map { task("cargo \($0)", "cargo \($0)") }
        case .go:
            return [task("go build", "go build ./..."), task("go test", "go test ./..."),
                    task("go mod tidy", "go mod tidy"), task("go list updates", "go list -u -m all")]
        case .composer:
            return ["install", "update", "outdated", "dump-autoload"].map { task("composer \($0)", "composer \($0)") }
        case .bundler:
            return ["install", "update", "outdated", "exec rake"].map { task("bundle \($0)", "bundle \($0)") }
        case .lazarus:
            return [task("lazbuild", "lazbuild '\(detected.marker)'")]
        }
    }

    /// Tasks of every ecosystem found in `projectRoot`, plus CMake presets and `.sln` projects.
    static func allTasks(projectRoot: String) -> [ProjectTask] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectRoot)) ?? []
        var result: [ProjectTask] = []
        for detected in detect(fileNames: names) {
            result += tasks(for: detected, fileNames: names)
            if detected.ecosystem == .cmake,
               let data = FileManager.default.contents(atPath: (projectRoot as NSString).appendingPathComponent("CMakePresets.json")) {
                result += cmakePresetTasks(from: data)
            }
        }
        return result
    }

    // MARK: CMake

    private struct CMakePresets: Decodable {
        struct Preset: Decodable { let name: String; let hidden: Bool? }
        let configurePresets: [Preset]?
        let buildPresets: [Preset]?
    }

    /// Visible configure and build presets of `CMakePresets.json`.
    static func cmakePresetTasks(from data: Data) -> [ProjectTask] {
        guard let file = try? JSONDecoder().decode(CMakePresets.self, from: data) else { return [] }
        let configure = (file.configurePresets ?? []).filter { $0.hidden != true }.map {
            ProjectTask(name: "cmake --preset \($0.name)", command: "cmake --preset \($0.name)", cwd: nil, source: "CMake")
        }
        let build = (file.buildPresets ?? []).filter { $0.hidden != true }.map {
            ProjectTask(name: "cmake --build --preset \($0.name)", command: "cmake --build --preset \($0.name)", cwd: nil, source: "CMake")
        }
        return configure + build
    }

    /// The other half of a C-family pair: `foo.h` ↔ `foo.cpp`, picking the first candidate that `exists`.
    static func counterpart(of path: String, exists: (String) -> Bool) -> String? {
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.lowercased()
        let headers = ["h", "hpp", "hh", "hxx"]
        let sources = ["c", "cpp", "cc", "cxx", "m", "mm"]
        let targets: [String]
        if headers.contains(ext) { targets = sources } else if sources.contains(ext) { targets = headers } else { return nil }
        let base = url.deletingPathExtension()
        for target in targets {
            let candidate = base.appendingPathExtension(target).path
            if exists(candidate) { return candidate }
        }
        return nil
    }
}

/// Parsers for `xcodebuild` and `simctl` output.
enum XcodeBridge {
    struct Listing: Equatable, Sendable {
        var targets: [String] = []
        var configurations: [String] = []
        var schemes: [String] = []
    }

    /// Reads `xcodebuild -list` output (the Targets, Build Configurations and Schemes sections).
    static func parseList(_ output: String) -> Listing {
        var listing = Listing()
        var section = ""
        for raw in output.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasSuffix(":") && !raw.hasPrefix("        ") {
                section = String(line.dropLast())
                continue
            }
            switch section {
            case "Targets": listing.targets.append(line)
            case "Build Configurations": listing.configurations.append(line)
            case "Schemes": listing.schemes.append(line)
            default: break
            }
        }
        return listing
    }

    /// Problems in `xcodebuild` output: `/path/File.swift:12:5: error: message` lines (compilers) — linker and
    /// "xcodebuild: error:" lines have no file and are returned with `file == nil`.
    static func parseLog(_ output: String) -> [Problem] {
        var problems: [Problem] = []
        var seen = Set<String>()
        for raw in output.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let problem = parseCompilerLine(line) {
                let key = "\(problem.file ?? ""):\(problem.line):\(problem.column ?? 0):\(problem.message)"
                if seen.insert(key).inserted { problems.append(problem) }
            } else if line.hasPrefix("xcodebuild: error:") {
                problems.append(Problem(file: nil, line: 0, column: nil, severity: .error,
                                        message: String(line.dropFirst("xcodebuild: error:".count)).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("ld: error:") || line.hasPrefix("ld: warning:") {
                let isError = line.hasPrefix("ld: error:")
                problems.append(Problem(file: nil, line: 0, column: nil, severity: isError ? .error : .warning,
                                        message: String(line.dropFirst(isError ? 10 : 12)).trimmingCharacters(in: .whitespaces)))
            }
        }
        return problems
    }

    private static func parseCompilerLine(_ line: String) -> Problem? {
        for (marker, severity) in [(": error: ", ProblemSeverity.error), (": warning: ", .warning), (": note: ", .info)] {
            guard let range = line.range(of: marker) else { continue }
            let location = line[..<range.lowerBound]
            let parts = location.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count >= 3, let lineNumber = Int(parts[parts.count - 2]), let column = Int(parts[parts.count - 1]),
                  location.hasPrefix("/") || location.hasPrefix(".") else { continue }
            let file = parts.dropLast(2).joined(separator: ":")
            return Problem(file: file, line: lineNumber, column: column, severity: severity,
                           message: String(line[range.upperBound...]))
        }
        return nil
    }

    struct Simulator: Equatable, Sendable {
        var name: String
        var udid: String
        var state: String
        var runtime: String
    }

    /// Reads `xcrun simctl list devices` output.
    static func parseSimulators(_ output: String) -> [Simulator] {
        var runtime = ""
        var result: [Simulator] = []
        for raw in output.components(separatedBy: "\n") {
            if raw.hasPrefix("-- ") && raw.hasSuffix(" --") {
                runtime = String(raw.dropFirst(3).dropLast(3))
                continue
            }
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasSuffix(")"), let stateOpen = line.lastIndex(of: "(") else { continue }
            let state = String(line[line.index(after: stateOpen)..<line.index(before: line.endIndex)])
            let head = line[..<stateOpen].trimmingCharacters(in: .whitespaces)
            guard head.hasSuffix(")"), let idOpen = head.lastIndex(of: "(") else { continue }
            let udid = String(head[head.index(after: idOpen)..<head.index(before: head.endIndex)])
            guard udid.count == 36, udid.filter({ $0 == "-" }).count == 4 else { continue }
            let name = head[..<idOpen].trimmingCharacters(in: .whitespaces)
            result.append(Simulator(name: name, udid: udid, state: state, runtime: runtime))
        }
        return result
    }
}
