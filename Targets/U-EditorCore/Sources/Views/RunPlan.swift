import Foundation
import LanguageKit

#if os(macOS)

// MARK: - Run / Build planning

/// Picks the command for Build and Run: a custom command saved for the project (Product ▸ Run Configuration…),
/// the project's build system, or — for Run — the active file's language. Commands run in a login shell
/// (`zsh -lc`) with the environment of the user's interactive shell (`ShellEnvironment`), so the PATH set up in
/// `~/.zshrc` and friends (Homebrew, nvm, pyenv, cargo, …) applies.
struct RunPlan: Equatable {
    let command: String
    let arguments: [String]
    let workingDirectory: String
    let summary: String

    /// A shell command line run with the user's login shell environment.
    static func shell(_ commandLine: String, in directory: String, summary: String? = nil) -> RunPlan {
        RunPlan(command: "/bin/zsh", arguments: ["-lc", commandLine], workingDirectory: directory,
                summary: summary ?? commandLine)
    }

    /// `text` single-quoted for the shell.
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: Build

    static func buildPlan(workingDirectory: String, activeFile: String?, custom: String? = nil) -> RunPlan? {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return shell(custom, in: workingDirectory)
        }
        let has = { (name: String) in FileManager.default.fileExists(atPath: (workingDirectory as NSString).appendingPathComponent(name)) }
        if has("Package.swift") { return shell("swift build", in: workingDirectory) }
        if has("Cargo.toml") { return shell("cargo build", in: workingDirectory) }
        if has("go.mod") { return shell("go build ./...", in: workingDirectory) }
        if has("package.json"), let script = packageScript(in: workingDirectory, preferring: ["build"]) {
            return shell("\(nodeRunner(in: workingDirectory)) run \(script)", in: workingDirectory)
        }
        if has("CMakeLists.txt") { return shell("cmake -S . -B build && cmake --build build", in: workingDirectory) }
        if has("Makefile") || has("makefile") || has("GNUmakefile") { return shell("make", in: workingDirectory) }
        if has("pom.xml") { return shell("mvn -q package", in: workingDirectory) }
        if has("gradlew") { return shell("./gradlew build", in: workingDirectory) }
        if has("build.gradle") || has("build.gradle.kts") { return shell("gradle build", in: workingDirectory) }
        if let project = firstFile(in: workingDirectory, withExtension: "csproj") ?? firstFile(in: workingDirectory, withExtension: "sln") {
            return shell("dotnet build \(quoted(project))", in: workingDirectory)
        }
        if let project = firstFile(in: workingDirectory, withExtension: "xcodeproj") {
            return shell("xcodebuild -project \(quoted(project)) build", in: workingDirectory)
        }
        if let file = activeFile, ["tex", "latex"].contains((file as NSString).pathExtension.lowercased()) {
            let directory = (file as NSString).deletingLastPathComponent
            return shell("latexmk -pdf -interaction=nonstopmode \(quoted((file as NSString).lastPathComponent))", in: directory)
        }
        if let file = activeFile,
           let line = packCommand(file: file, workspace: workingDirectory, relativeFile: false, { $0.build }) {
            return shell(line, in: workingDirectory)
        }
        return nil
    }

    // MARK: Test

    /// The command for Product ▸ Test, run in the project folder: the project's own test runner (Swift package,
    /// Cargo, Go, a package.json "test" script), else the `test` command of the active file's language pack, else
    /// pytest when the project looks like a Python one. `custom` is a command saved for the project.
    static func testPlan(workingDirectory: String, activeFile: String?, custom: String? = nil) -> RunPlan? {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return shell(custom, in: workingDirectory)
        }
        let has = { (name: String) in FileManager.default.fileExists(atPath: (workingDirectory as NSString).appendingPathComponent(name)) }
        if has("Package.swift") || has("Cargo.toml") || has("go.mod"),
           let framework = TestFramework.detect(in: workingDirectory) {
            return shell(framework.runAllCommand, in: workingDirectory)
        }
        if has("package.json"), let script = packageScript(in: workingDirectory, preferring: ["test"]) {
            return shell("\(nodeRunner(in: workingDirectory)) run \(script)", in: workingDirectory)
        }
        if let file = activeFile,
           let line = packCommand(file: file, workspace: workingDirectory, relativeFile: false, { $0.test }) {
            return shell(line, in: workingDirectory)
        }
        if let framework = TestFramework.detect(in: workingDirectory) {
            return shell(framework.runAllCommand, in: workingDirectory)
        }
        return nil
    }

    // MARK: Language packs

    /// A command line of the language pack for `file` (`run`, `build` or `test`) with the task variables expanded
    /// and quoted for the shell, or nil when the file has no pack or the pack defines none. With `relativeFile`,
    /// `${file}` is the bare file name, for commands that run in the file's folder.
    static func packCommand(file: String, workspace: String?, relativeFile: Bool,
                            _ select: (LanguagePack) -> String?) -> String? {
        guard let pack = LanguagePackStore.shared.pack(forPath: file), let template = select(pack) else { return nil }
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let variables = TaskVariables(file: file, workspace: workspace)
        let expanded = variables.expandForShell(trimmed, fileRelativeToDirectory: relativeFile)
        // The Python interpreter picked for the project (Environment pane) replaces the pack's `python3`.
        if pack.id == "python", let interpreter = PythonInterpreterSelection.selected(forWorkspace: workspace) {
            return interpreter.rewriting(runCommand: expanded)
        }
        return expanded
    }

    // MARK: Run

    static func runPlan(workingDirectory: String, activeFile: String?, custom: String? = nil) -> RunPlan? {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return shell(custom, in: workingDirectory)
        }
        let has = { (name: String) in FileManager.default.fileExists(atPath: (workingDirectory as NSString).appendingPathComponent(name)) }
        if has("Package.swift") { return shell("swift run", in: workingDirectory) }
        if has("Cargo.toml") { return shell("cargo run", in: workingDirectory) }
        if has("go.mod") { return shell("go run .", in: workingDirectory) }
        if has("package.json"), let script = packageScript(in: workingDirectory, preferring: ["start", "dev", "serve"]) {
            return shell("\(nodeRunner(in: workingDirectory)) run \(script)", in: workingDirectory)
        }
        guard let file = activeFile else { return nil }
        return filePlan(for: file)
    }

    /// Runs (compiling first where needed) a single file by its extension.
    static func filePlan(for file: String) -> RunPlan? {
        let ext = (file as NSString).pathExtension.lowercased()
        let directory = (file as NSString).deletingLastPathComponent
        let name = (file as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        // "./" keeps a name like "-test.py" from being read as an option.
        let source = quoted(name.hasPrefix("-") ? "./" + name : name)
        let binary = quoted(NSTemporaryDirectory() + "u-editor-run-" + stem)
        // A language pack's `run` command (python3 ${file}, Rscript ${file}, …) comes first; the table below is the
        // built-in fallback for languages without a pack.
        if let packLine = packCommand(file: file, workspace: directory, relativeFile: true, { $0.run }) {
            return shell(packLine, in: directory)
        }
        let line: String
        switch ext {
        case "py": line = "python3 \(source)"
        case "js", "mjs", "cjs": line = "node \(source)"
        case "ts", "mts": line = "npx --yes tsx \(source)"
        case "rb": line = "ruby \(source)"
        case "sh", "bash": line = "bash \(source)"
        case "zsh": line = "zsh \(source)"
        case "fish": line = "fish \(source)"
        case "swift": line = "swift \(source)"
        case "go": line = "go run \(source)"
        case "php": line = "php \(source)"
        case "pl": line = "perl \(source)"
        case "lua": line = "lua \(source)"
        case "r": line = "Rscript \(source)"
        case "jl": line = "julia \(source)"
        case "dart": line = "dart run \(source)"
        case "ex", "exs": line = "elixir \(source)"
        case "hs": line = "runghc \(source)"
        case "scala", "sc": line = "scala-cli run \(source)"
        case "groovy": line = "groovy \(source)"
        case "ps1": line = "pwsh -File \(source)"
        case "applescript", "scpt": line = "osascript \(source)"
        case "java": line = "java \(source)"
        case "kt", "kts":
            line = ext == "kts"
                ? "kotlinc -script \(source)"
                : "kotlinc \(source) -include-runtime -d \(binary).jar && java -jar \(binary).jar"
        case "c": line = "cc -std=c17 -Wall -O0 -g \(source) -o \(binary) && \(binary)"
        case "cpp", "cc", "cxx": line = "c++ -std=c++20 -Wall -O0 -g \(source) -o \(binary) && \(binary)"
        case "m": line = "clang -fobjc-arc -framework Foundation \(source) -o \(binary) && \(binary)"
        case "mm": line = "clang++ -fobjc-arc -framework Foundation \(source) -o \(binary) && \(binary)"
        case "rs": line = "rustc -o \(binary) \(source) && \(binary)"
        case "f90", "f95", "f03", "f": line = "gfortran \(source) -o \(binary) && \(binary)"
        case "pas": line = "fpc -o\(binary) \(source) && \(binary)"
        case "cs": line = "dotnet run --project ."
        case "html", "htm": line = "open \(source)"
        case "tex": line = "latexmk -pdf -interaction=nonstopmode \(source) && open \(quoted(stem + ".pdf"))"
        case "md", "markdown": return nil
        default: return nil
        }
        return shell(line, in: directory)
    }

    // MARK: Helpers

    /// The first of `preferring` defined in package.json's "scripts".
    static func packageScript(in directory: String, preferring names: [String]) -> String? {
        let url = URL(fileURLWithPath: directory).appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scripts = json["scripts"] as? [String: Any] else { return nil }
        return names.first { scripts[$0] != nil }
    }

    /// pnpm / yarn / bun / npm by the lock file present.
    static func nodeRunner(in directory: String) -> String {
        let has = { (name: String) in FileManager.default.fileExists(atPath: (directory as NSString).appendingPathComponent(name)) }
        if has("pnpm-lock.yaml") { return "pnpm" }
        if has("yarn.lock") { return "yarn" }
        if has("bun.lockb") || has("bun.lock") { return "bun" }
        return "npm"
    }

    static func firstFile(in directory: String, withExtension ext: String) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return names.sorted().first { ($0 as NSString).pathExtension.lowercased() == ext }
    }
}

/// Custom Build and Run commands per project folder (Product ▸ Run Configuration…).
enum RunConfigurationStore {
    static let key = "run.configurations"

    static func commands(for project: String, defaults: UserDefaults = .standard) -> (build: String, run: String) {
        let all = defaults.dictionary(forKey: key) as? [String: [String: String]] ?? [:]
        let entry = all[project] ?? [:]
        return (entry["build"] ?? "", entry["run"] ?? "")
    }

    static func save(build: String, run: String, for project: String, defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: key) as? [String: [String: String]] ?? [:]
        let trimmedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRun = run.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBuild.isEmpty && trimmedRun.isEmpty {
            all.removeValue(forKey: project)
        } else {
            all[project] = ["build": trimmedBuild, "run": trimmedRun]
        }
        defaults.set(all, forKey: key)
    }
}

#endif
