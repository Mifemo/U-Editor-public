import XCTest
import LanguageKit
@testable import UEditorKit

final class DependenciesTests: XCTestCase {
    func testNpmAndComposerManifests() {
        let npm = DependencyReader.npm(Data(#"{"dependencies":{"b":"^1.0.0","a":"2.0.0"},"devDependencies":{"t":"~3"}}"#.utf8))
        XCTAssertEqual(npm.map(\.name), ["a", "b", "t"])
        XCTAssertEqual(npm.last?.isDev, true)
        let composer = DependencyReader.composer(Data(#"{"require":{"php":">=8","ext-json":"*","x/y":"^1"},"require-dev":{"p/q":"^2"}}"#.utf8))
        XCTAssertEqual(composer.map(\.name), ["x/y", "p/q"])
    }

    func testCargoGoGemfile() {
        let cargo = DependencyReader.cargo("[package]\nname=\"x\"\n[dependencies]\nserde = \"1.0\"\ntokio = { version = \"1.2\", features = [\"full\"] }\n[dev-dependencies]\ntempfile = \"3\"\n")
        XCTAssertEqual(cargo.map(\.declared), ["1.0", "1.2", "3"])
        XCTAssertEqual(cargo.map(\.isDev), [false, false, true])
        let go = DependencyReader.goMod("module m\nrequire (\n\ta.com/x v1.0.0\n\tb.com/y v2.1.0 // indirect\n)\nrequire c.com/z v0.3.0\n")
        XCTAssertEqual(go.map(\.name), ["a.com/x", "b.com/y", "c.com/z"])
        XCTAssertEqual(go.map(\.isDev), [false, true, false])
        let gems = DependencyReader.gemfile("gem 'rails', '~> 7.0'\ngroup :development, :test do\n  gem \"rspec\"\nend\ngem 'puma'\n")
        XCTAssertEqual(gems.map(\.name), ["rails", "rspec", "puma"])
        XCTAssertEqual(gems.map(\.declared), ["~> 7.0", "", ""])
        XCTAssertEqual(gems.map(\.isDev), [false, true, false])
    }

    func testSwiftMavenDotnet() {
        let swift = DependencyReader.swiftPackage("""
        dependencies: [
            .package(url: "https://github.com/pointfreeco/swift-composable-architecture.git", from: "1.9.0"),
            .package(path: "../Local"),
        ],
        targets: [.target(name: "A", dependencies: [.package(url: "https://x/ignored", from: "1.0.0")])]
        """)
        XCTAssertEqual(swift.map(\.name), ["swift-composable-architecture", "Local"])
        XCTAssertEqual(swift.map(\.declared), ["1.9.0", "local"])
        let pom = "<dependencies><dependency><groupId>junit</groupId><artifactId>junit</artifactId><version>4.13</version><scope>test</scope></dependency></dependencies>"
        let maven = DependencyReader.maven(pom)
        XCTAssertEqual(maven.first?.name, "junit:junit")
        XCTAssertEqual(maven.first?.isDev, true)
        let dotnet = DependencyReader.dotnet(#"<ItemGroup><PackageReference Include="Newtonsoft.Json" Version="12.0.1" /></ItemGroup>"#)
        XCTAssertEqual(dotnet.first?.declared, "12.0.1")
    }

    func testOutdatedParsers() {
        XCTAssertEqual(DependencyReader.npmOutdated(Data(#"{"a":{"current":"1","wanted":"1","latest":"2.0.0"}}"#.utf8)), ["a": "2.0.0"])
        XCTAssertEqual(DependencyReader.composerOutdated(Data(#"{"installed":[{"name":"x/y","version":"1","latest":"2"}]}"#.utf8)), ["x/y": "2"])
        XCTAssertEqual(DependencyReader.goOutdated("m\na.com/x v1.0.0 [v1.2.0]\nb.com/y v2.0.0\n"), ["a.com/x": "v1.2.0"])
        XCTAssertEqual(DependencyReader.bundlerOutdated("rails (newest 7.1.0, installed 7.0.8, requested ~> 7.0)\n"), ["rails": "7.1.0"])
        XCTAssertEqual(DependencyReader.dotnetOutdated("   > Newtonsoft.Json   12.0.1   12.0.1   13.0.3\n"), ["Newtonsoft.Json": "13.0.3"])
        XCTAssertEqual(DependencyReader.cargoOutdated("Name  Project  Compat  Latest  Kind  Platform\n----  -------  ------  ------  ----  --------\nserde  1.0.0  1.0.9  2.0.0  Normal  ---\n"), ["serde": "2.0.0"])
    }

    func testApplyAndFailureMessage() {
        let items = [DependencyItem(name: "a", declared: "1"), DependencyItem(name: "b", declared: "2")]
        let applied = DependencyReader.apply(["a": "3", "b": "2"], to: items)
        XCTAssertEqual(applied.map(\.latest), ["3", nil])
        XCTAssertNil(DependencyReader.failureMessage(ToolResult(exitCode: 1, stdout: "{}"), tool: "npm"))
        XCTAssertNotNil(DependencyReader.failureMessage(ToolResult(exitCode: 127), tool: "go"))
        XCTAssertNotNil(DependencyReader.failureMessage(ToolResult(exitCode: 2, stderr: "boom\n"), tool: "go"))
    }

    func testXcodeArguments() {
        XCTAssertEqual(XcodeBridge.preferredContainer(fileNames: ["A.xcodeproj", "A.xcworkspace"]), "A.xcworkspace")
        XCTAssertEqual(XcodeBridge.arguments(action: "build", container: "A.xcodeproj", scheme: "App"),
                       ["build", "-project", "A.xcodeproj", "-scheme", "App"])
        XCTAssertEqual(XcodeBridge.shellQuoted("it's"), "'it'\\''s'")
    }

    func testWebAssetSignatureNoticesChanges() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ue-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let page = dir.appendingPathComponent("index.html")
        let css = dir.appendingPathComponent("style.css")
        try "<html>".write(to: page, atomically: true, encoding: .utf8)
        try "a{}".write(to: css, atomically: true, encoding: .utf8)
        let first = WebAssetSignature.compute(in: dir, excluding: page.path)
        XCTAssertEqual(first.count, 1)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: css.path)
        XCTAssertNotEqual(WebAssetSignature.compute(in: dir, excluding: page.path), first)
        XCTAssertEqual(WebAssetSignature.compute(in: dir).count, 2)
    }
}
