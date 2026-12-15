import Foundation
import LanguageKit

/// One declared dependency. `latest` is set once an outdated check found a newer version.
struct DependencyItem: Identifiable, Equatable, Sendable {
    var name: String
    /// The version or range as written in the manifest ("" when it has none or is not literal).
    var declared: String
    var latest: String?
    /// Development, test or indirect dependency.
    var isDev = false

    var id: String { (isDev ? "dev:" : "") + name }
    var isOutdated: Bool { latest != nil }
}

/// The dependencies of one ecosystem found in the project folder.
struct DependencySection: Identifiable, Equatable, Sendable {
    var ecosystem: Ecosystem
    /// File name of the manifest the items were read from (relative to the project folder).
    var manifest: String
    var items: [DependencyItem]
    /// True when `DependencyReader.outdatedCommand` knows a tool for this ecosystem.
    var canCheckOutdated: Bool

    var id: String { ecosystem.rawValue }
}

/// Reads dependency lists from manifests and "outdated" output from package managers. Pure text handling, so the
/// parsers are testable without the tools. No regular expressions.
enum DependencyReader {
    // MARK: Sections

    static func supports(_ ecosystem: Ecosystem) -> Bool {
        switch ecosystem {
        case .npm, .cargo, .go, .composer, .bundler, .swiftPM, .maven, .dotnet: return true
        case .gradle, .xcode, .cmake, .lazarus: return false
        }
    }

    /// Dependencies of every supported ecosystem in `projectRoot` (ecosystems without any are left out).
    static func sections(projectRoot: String) -> [DependencySection] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectRoot)) ?? []
        var result: [DependencySection] = []
        for detected in EcosystemDetector.detect(fileNames: names) where supports(detected.ecosystem) {
            var manifest = detected.marker
            if detected.ecosystem == .dotnet && manifest.hasSuffix(".sln") {
                // A solution lists projects, not packages: read the first project file next to it.
                guard let project = names.sorted().first(where: { name in
                    [".csproj", ".fsproj", ".vbproj"].contains { name.hasSuffix($0) }
                }) else { continue }
                manifest = project
            }
            let path = (projectRoot as NSString).appendingPathComponent(manifest)
            guard let data = FileManager.default.contents(atPath: path) else { continue }
            let items = parse(detected.ecosystem, manifest: data)
            if items.isEmpty { continue }
            result.append(DependencySection(ecosystem: detected.ecosystem, manifest: manifest, items: items,
                                            canCheckOutdated: outdatedCommand(for: detected.ecosystem, fileNames: names) != nil))
        }
        return result
    }

    /// The dependencies a manifest declares.
    static func parse(_ ecosystem: Ecosystem, manifest data: Data) -> [DependencyItem] {
        let text = String(decoding: data, as: UTF8.self)
        switch ecosystem {
        case .npm: return npm(data)
        case .composer: return composer(data)
        case .cargo: return cargo(text)
        case .go: return goMod(text)
        case .bundler: return gemfile(text)
        case .swiftPM: return swiftPackage(text)
        case .maven: return maven(text)
        case .dotnet: return dotnet(text)
        case .gradle, .xcode, .cmake, .lazarus: return []
        }
    }

    // MARK: Manifests

    /// `package.json`: dependencies, devDependencies and optionalDependencies.
    static func npm(_ data: Data) -> [DependencyItem] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        return jsonSection(object["dependencies"], dev: false) + jsonSection(object["optionalDependencies"], dev: false)
            + jsonSection(object["devDependencies"], dev: true)
    }

    /// `composer.json`: require and require-dev without `php` and `ext-*`.
    static func composer(_ data: Data) -> [DependencyItem] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        return jsonSection(object["require"], dev: false) + jsonSection(object["require-dev"], dev: true)
    }

    private static func jsonSection(_ value: Any?, dev: Bool) -> [DependencyItem] {
        guard let map = value as? [String: Any] else { return [] }
        var items: [DependencyItem] = []
        for key in map.keys.sorted() {
            if key == "php" || key.hasPrefix("ext-") || key.hasPrefix("lib-") { continue }
            items.append(DependencyItem(name: key, declared: (map[key] as? String) ?? "", latest: nil, isDev: dev))
        }
        return items
    }

    /// `Cargo.toml`: `[dependencies]`, `[dev-dependencies]` and `[build-dependencies]` entries (also `[workspace.dependencies]`).
    static func cargo(_ toml: String) -> [DependencyItem] {
        var section = ""
        var items: [DependencyItem] = []
        for raw in toml.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                section = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                continue
            }
            let isDev = section == "dev-dependencies" || section == "build-dependencies"
            guard section == "dependencies" || section == "workspace.dependencies" || isDev,
                  !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let name = line[..<equals].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if name.isEmpty { continue }
            var declared = ""
            if value.hasPrefix("\"") {
                declared = firstQuoted(value) ?? ""
            } else if value.hasPrefix("{") {
                declared = firstQuoted(value, after: "version") ?? ""
            }
            items.append(DependencyItem(name: name, declared: declared, latest: nil, isDev: isDev))
        }
        return items
    }

    /// `go.mod`: `require` lines and blocks; `// indirect` ones count as development.
    static func goMod(_ text: String) -> [DependencyItem] {
        var inBlock = false
        var items: [DependencyItem] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("require (") { inBlock = true; continue }
            if inBlock && line == ")" { inBlock = false; continue }
            var spec: String
            if inBlock {
                spec = line
            } else if line.hasPrefix("require ") {
                spec = String(line.dropFirst("require ".count))
            } else {
                continue
            }
            let indirect = spec.contains("// indirect")
            if let comment = spec.range(of: "//") { spec = String(spec[..<comment.lowerBound]) }
            let parts = spec.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            items.append(DependencyItem(name: String(parts[0]), declared: String(parts[1]), latest: nil, isDev: indirect))
        }
        return items
    }

    /// `Gemfile`: `gem 'name', 'version'` lines; gems in `development` / `test` groups count as development.
    static func gemfile(_ text: String) -> [DependencyItem] {
        var inDevGroup = false
        var items: [DependencyItem] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("group ") && (line.contains(":development") || line.contains(":test")) && line.hasSuffix("do") {
                inDevGroup = true
                continue
            }
            if line == "end" { inDevGroup = false; continue }
            guard line.hasPrefix("gem ") else { continue }
            let strings = quotedStrings(in: line)
            guard let name = strings.first else { continue }
            var declared = ""
            if strings.count > 1, let first = strings[1].first, "~><=0123456789".contains(first) { declared = strings[1] }
            let dev = inDevGroup || line.contains(":development") || line.contains(":test")
            items.append(DependencyItem(name: name, declared: declared, latest: nil, isDev: dev))
        }
        return items
    }

    /// `Package.swift`: `.package(url:…)` and `.package(path:…)` entries before the targets.
    static func swiftPackage(_ text: String) -> [DependencyItem] {
        var head = text
        if let targets = text.range(of: "targets:") { head = String(text[..<targets.lowerBound]) }
        let pieces = head.components(separatedBy: ".package(")
        var items: [DependencyItem] = []
        var seen = Set<String>()
        for piece in pieces.dropFirst() {
            let chunk = String(piece.prefix(400))
            let strings = quotedStrings(in: chunk)
            guard let location = strings.first else { continue }
            var declared = strings.count > 1 ? strings[1] : ""
            if chunk.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("path:") { declared = "local" }
            var name = location
            while name.hasSuffix("/") { name.removeLast() }
            name = (name as NSString).lastPathComponent
            if name.hasSuffix(".git") { name = String(name.dropLast(4)) }
            if name.isEmpty || !seen.insert(name).inserted { continue }
            items.append(DependencyItem(name: name, declared: declared, latest: nil))
        }
        return items
    }

    /// `pom.xml`: `<dependency>` blocks as "group:artifact"; test scope counts as development.
    static func maven(_ pom: String) -> [DependencyItem] {
        var items: [DependencyItem] = []
        var cursor = pom.startIndex
        while let open = pom.range(of: "<dependency>", range: cursor..<pom.endIndex),
              let close = pom.range(of: "</dependency>", range: open.upperBound..<pom.endIndex) {
            let block = String(pom[open.upperBound..<close.lowerBound])
            cursor = close.upperBound
            guard let artifact = tagText("artifactId", in: block) else { continue }
            let name = (tagText("groupId", in: block).map { $0 + ":" } ?? "") + artifact
            items.append(DependencyItem(name: name, declared: tagText("version", in: block) ?? "", latest: nil,
                                        isDev: tagText("scope", in: block) == "test"))
        }
        return items
    }

    /// `*.csproj`: `<PackageReference Include="X" Version="1.0" />` elements.
    static func dotnet(_ xml: String) -> [DependencyItem] {
        var items: [DependencyItem] = []
        var cursor = xml.startIndex
        while let open = xml.range(of: "<PackageReference", range: cursor..<xml.endIndex),
              let end = xml.range(of: ">", range: open.upperBound..<xml.endIndex) {
            let tag = String(xml[open.upperBound..<end.lowerBound])
            cursor = end.upperBound
            guard let name = firstQuoted(tag, after: "Include=") else { continue }
            items.append(DependencyItem(name: name, declared: firstQuoted(tag, after: "Version=") ?? "", latest: nil))
        }
        return items
    }

    // MARK: Outdated

    /// The command (run through `env`, in the project folder) that lists outdated packages, nil when the ecosystem has none.
    static func outdatedCommand(for ecosystem: Ecosystem, fileNames: [String]) -> [String]? {
        switch ecosystem {
        case .npm:
            return fileNames.contains("pnpm-lock.yaml") ? ["pnpm", "outdated", "--format", "json"] : ["npm", "outdated", "--json"]
        case .composer: return ["composer", "outdated", "--direct", "--format=json", "--no-interaction"]
        case .go: return ["go", "list", "-u", "-m", "all"]
        case .bundler: return ["bundle", "outdated", "--parseable"]
        case .dotnet: return ["dotnet", "list", "package", "--outdated"]
        case .cargo: return ["cargo", "outdated", "--root-deps-only"]
        case .maven, .gradle, .swiftPM, .xcode, .cmake, .lazarus: return nil
        }
    }

    /// Name → latest version from the output of `outdatedCommand`.
    static func parseOutdated(_ ecosystem: Ecosystem, output: String) -> [String: String] {
        switch ecosystem {
        case .npm: return npmOutdated(Data(output.utf8))
        case .composer: return composerOutdated(Data(output.utf8))
        case .go: return goOutdated(output)
        case .bundler: return bundlerOutdated(output)
        case .dotnet: return dotnetOutdated(output)
        case .cargo: return cargoOutdated(output)
        case .maven, .gradle, .swiftPM, .xcode, .cmake, .lazarus: return [:]
        }
    }

    /// `npm outdated --json` / `pnpm outdated --format json`: `{ "name": { "current", "wanted", "latest" } }`.
    static func npmOutdated(_ data: Data) -> [String: String] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (name, value) in object {
            if let entry = value as? [String: Any], let latest = entry["latest"] as? String { result[name] = latest }
        }
        return result
    }

    /// `composer outdated --format=json`: `{ "installed": [ { "name", "version", "latest" } ] }`.
    static func composerOutdated(_ data: Data) -> [String: String] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = object["installed"] as? [[String: Any]] else { return [:] }
        var result: [String: String] = [:]
        for entry in list {
            if let name = entry["name"] as? String, let latest = entry["latest"] as? String { result[name] = latest }
        }
        return result
    }

    /// `go list -u -m all`: `module v1.0.0 [v1.1.0]`.
    static func goOutdated(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3, let last = parts.last, last.hasPrefix("["), last.hasSuffix("]") else { continue }
            result[String(parts[0])] = String(last.dropFirst().dropLast())
        }
        return result
    }

    /// `bundle outdated --parseable`: `name (newest 1.2, installed 1.1, requested ~> 1.0)`.
    static func bundlerOutdated(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: "\n") {
            guard let marker = line.range(of: " (newest ") else { continue }
            let name = line[..<marker.lowerBound].trimmingCharacters(in: .whitespaces)
            let rest = line[marker.upperBound...]
            let latest = rest.prefix { $0 != "," && $0 != ")" }
            if !name.isEmpty && !latest.isEmpty { result[name] = String(latest) }
        }
        return result
    }

    /// `dotnet list package --outdated`: `   > Name   Requested   Resolved   Latest`.
    static func dotnetOutdated(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for raw in text.components(separatedBy: "\n") {
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 5, parts[0] == ">", let latest = parts.last else { continue }
            result[String(parts[1])] = String(latest)
        }
        return result
    }

    /// `cargo outdated` table: `Name Project Compat Latest Kind Platform`.
    static func cargoOutdated(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var inTable = false
        for raw in text.components(separatedBy: "\n") {
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "Name" && parts.contains("Latest") { inTable = true; continue }
            guard inTable, parts.count >= 4, parts[0] != "----" else { continue }
            let latest = String(parts[3])
            if latest == "---" || latest == "Removed" { continue }
            result[String(parts[0])] = latest
        }
        return result
    }

    /// Sets `latest` on items the map names, when it differs from what is declared.
    static func apply(_ latest: [String: String], to items: [DependencyItem]) -> [DependencyItem] {
        items.map { item in
            var copy = item
            if let newer = latest[item.name], newer != item.declared { copy.latest = newer } else { copy.latest = nil }
            return copy
        }
    }

    /// Why an outdated check did not give a usable answer; nil when it did. `npm`, `bundle` and others exit with 1 when
    /// something is outdated, so a non-zero exit with output is a normal result.
    static func failureMessage(_ result: ToolResult, tool: String) -> String? {
        if let error = result.launchError { return "\(tool): \(error)" }
        if result.timedOut { return "\(tool) took too long to answer." }
        if result.exitCode == 127 { return "\(tool) is not installed or not in the PATH." }
        if result.stderr.contains("no such command") && tool == "cargo" {
            return "cargo-outdated is not installed. Install it with: cargo install cargo-outdated"
        }
        if result.exitCode != 0 && result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let reason = result.stderr.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return "\(tool) failed" + (reason.map { ": " + $0.trimmingCharacters(in: .whitespaces) } ?? ".")
        }
        return nil
    }

    // MARK: Text helpers

    /// Every `"…"` or `'…'` string of `text`, in order.
    static func quotedStrings(in text: String) -> [String] {
        var result: [String] = []
        var current: String?
        var quote: Character = "\""
        for character in text {
            if let open = current {
                if character == quote {
                    result.append(open)
                    current = nil
                } else {
                    current = open + String(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
                current = ""
            }
        }
        return result
    }

    /// The first quoted string, or the first after `key`.
    static func firstQuoted(_ text: String, after key: String? = nil) -> String? {
        var rest = Substring(text)
        if let key {
            guard let range = text.range(of: key) else { return nil }
            rest = text[range.upperBound...]
        }
        return quotedStrings(in: String(rest)).first
    }

    /// The trimmed text of `<name>…</name>` in `block`.
    static func tagText(_ name: String, in block: String) -> String? {
        guard let open = block.range(of: "<\(name)>"),
              let close = block.range(of: "</\(name)>", range: open.upperBound..<block.endIndex) else { return nil }
        let text = block[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

// MARK: - Xcode scheme

extension XcodeBridge {
    /// The workspace (preferred) or project among the folder's file names, nil when there is none.
    static func preferredContainer(fileNames: [String]) -> String? {
        let sorted = fileNames.sorted()
        return sorted.first { $0.hasSuffix(".xcworkspace") } ?? sorted.first { $0.hasSuffix(".xcodeproj") }
    }

    /// `-workspace` for a workspace, else `-project`.
    static func containerFlag(for container: String) -> String {
        container.hasSuffix(".xcworkspace") ? "-workspace" : "-project"
    }

    /// Arguments of `xcodebuild <action>` for one scheme of `container`.
    static func arguments(action: String, container: String, scheme: String) -> [String] {
        [action, containerFlag(for: container), container, "-scheme", scheme]
    }

    /// Single-quotes `text` for `zsh -lc`.
    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

#if os(macOS)
import Combine

// MARK: - Models

/// The Navigator ▸ Dependencies list: manifests read off the main thread, and the outdated check through the package
/// managers' own CLIs (only when asked: they can be slow and need the network).
@MainActor
final class DependencyModel: ObservableObject {
    @Published private(set) var sections: [DependencySection] = []
    @Published private(set) var isChecking = false
    @Published private(set) var lastChecked: Date?
    /// What the last check reported when it failed or could not run.
    @Published var message: String?

    private var root = ""
    private var latest: [Ecosystem: [String: String]] = [:]

    /// Reads the manifests of `root` again; versions found by an earlier check stay marked.
    func reload(root: String) {
        if root != self.root {
            self.root = root
            latest = [:]
            lastChecked = nil
            message = nil
        }
        guard !root.isEmpty else { sections = []; return }
        Task { [self] in
            let loaded = await Task.detached(priority: .utility) { DependencyReader.sections(projectRoot: root) }.value
            guard self.root == root else { return }
            sections = merged(loaded)
        }
    }

    private func merged(_ loaded: [DependencySection]) -> [DependencySection] {
        loaded.map { section in
            var copy = section
            if let found = latest[section.ecosystem] { copy.items = DependencyReader.apply(found, to: section.items) }
            return copy
        }
    }

    /// Runs the outdated command of every ecosystem that has one.
    func checkForUpdates() {
        guard !isChecking, !root.isEmpty else { return }
        let root = self.root
        let targets = sections.filter { $0.canCheckOutdated }.map { $0.ecosystem }
        guard !targets.isEmpty else {
            message = "None of the package managers here can list updates."
            return
        }
        isChecking = true
        message = nil
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        Task { [self] in
            let outcome = await Task.detached(priority: .utility) { () -> ([Ecosystem: [String: String]], [String]) in
                var found: [Ecosystem: [String: String]] = [:]
                var problems: [String] = []
                for ecosystem in targets {
                    guard let command = DependencyReader.outdatedCommand(for: ecosystem, fileNames: names) else { continue }
                    let result = ToolRunner.run(executable: "/usr/bin/env", arguments: command, workingDirectory: root, timeout: 120)
                    if let problem = DependencyReader.failureMessage(result, tool: command[0]) {
                        problems.append(problem)
                    } else {
                        found[ecosystem] = DependencyReader.parseOutdated(ecosystem, output: result.stdout)
                    }
                }
                return (found, problems)
            }.value
            guard self.root == root else { isChecking = false; return }
            for (ecosystem, map) in outcome.0 { latest[ecosystem] = map }
            sections = merged(sections)
            lastChecked = Date()
            message = outcome.1.isEmpty ? nil : outcome.1.joined(separator: "\n")
            isChecking = false
        }
    }

    /// Count of dependencies with a newer version.
    var outdatedCount: Int { sections.reduce(0) { $0 + $1.items.filter { $0.isOutdated }.count } }
}

/// The schemes of the project's Xcode workspace or project (`xcodebuild -list`) and the one chosen for Build and Test.
@MainActor
final class XcodeSchemeModel: ObservableObject {
    @Published private(set) var schemes: [String] = []
    @Published private(set) var selected = ""
    @Published private(set) var isLoading = false
    @Published var message: String?
    /// File name of the workspace or project, nil when the folder has none.
    @Published private(set) var container: String?

    private var root = ""

    private func defaultsKey(_ root: String) -> String { "xcode.scheme." + root }

    func load(root: String) {
        self.root = root
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        container = XcodeBridge.preferredContainer(fileNames: names)
        schemes = []
        message = nil
        guard let container else { selected = ""; isLoading = false; return }
        isLoading = true
        let saved = UserDefaults.standard.string(forKey: defaultsKey(root)) ?? ""
        Task { [self] in
            let result = await Task.detached(priority: .utility) {
                ToolRunner.run(executable: "/usr/bin/env",
                               arguments: ["xcodebuild", "-list", XcodeBridge.containerFlag(for: container), container],
                               workingDirectory: root, timeout: 60)
            }.value
            guard self.root == root else { return }
            isLoading = false
            if result.launchError != nil || result.exitCode == 127 {
                message = "xcodebuild was not found. Install Xcode or run xcode-select --install."
                return
            }
            if result.exitCode != 0 {
                let reason = result.stderr.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                message = "xcodebuild -list failed" + (reason.map { ": " + $0 } ?? ".")
                return
            }
            schemes = XcodeBridge.parseList(result.stdout).schemes
            selected = schemes.contains(saved) ? saved : (schemes.first ?? "")
        }
    }

    func select(_ scheme: String) {
        selected = scheme
        UserDefaults.standard.set(scheme, forKey: defaultsKey(root))
    }
}
#endif
