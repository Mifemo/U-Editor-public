import XCTest
@testable import UEditorKit

final class EcosystemTests: XCTestCase {
    func testDetectsMarkers() {
        let found = EcosystemDetector.detect(fileNames: ["pom.xml", "Package.swift", "App.xcodeproj", "My.sln", "go.mod", "Gemfile", "x.lpi", "README.md"])
        XCTAssertEqual(found.map(\.ecosystem), [.maven, .swiftPM, .xcode, .dotnet, .go, .bundler, .lazarus])
        XCTAssertEqual(found.first { $0.ecosystem == .xcode }?.marker, "App.xcodeproj")
        XCTAssertTrue(EcosystemDetector.detect(fileNames: ["main.c"]).isEmpty)
    }

    func testGradleWrapperAndNpmManager() {
        let gradle = EcosystemDetector.tasks(for: DetectedEcosystem(ecosystem: .gradle, marker: "build.gradle"), fileNames: ["gradlew"])
        XCTAssertEqual(gradle.first?.command, "./gradlew build")
        let npm = EcosystemDetector.tasks(for: DetectedEcosystem(ecosystem: .npm, marker: "package.json"), fileNames: ["yarn.lock"])
        XCTAssertEqual(npm.first?.command, "yarn install")
    }

    func testCMakePresetsSkipHidden() {
        let json = #"{"configurePresets":[{"name":"dev"},{"name":"base","hidden":true}],"buildPresets":[{"name":"dev"}]}"#
        let tasks = EcosystemDetector.cmakePresetTasks(from: Data(json.utf8))
        XCTAssertEqual(tasks.map(\.command), ["cmake --preset dev", "cmake --build --preset dev"])
    }

    func testCounterpart() {
        let existing: Set<String> = ["/p/a.cpp", "/p/b.h"]
        XCTAssertEqual(EcosystemDetector.counterpart(of: "/p/a.h", exists: existing.contains), "/p/a.cpp")
        XCTAssertEqual(EcosystemDetector.counterpart(of: "/p/b.c", exists: existing.contains), "/p/b.h")
        XCTAssertNil(EcosystemDetector.counterpart(of: "/p/a.txt", exists: existing.contains))
        XCTAssertNil(EcosystemDetector.counterpart(of: "/p/c.h", exists: existing.contains))
    }

    func testXcodebuildList() {
        let out = """
        Information about project "App":
            Targets:
                App
                AppTests

            Build Configurations:
                Debug
                Release

            Schemes:
                App
        """
        let listing = XcodeBridge.parseList(out)
        XCTAssertEqual(listing.targets, ["App", "AppTests"])
        XCTAssertEqual(listing.configurations, ["Debug", "Release"])
        XCTAssertEqual(listing.schemes, ["App"])
    }

    func testXcodebuildLog() {
        let out = """
        /Users/me/App/Foo.swift:12:5: error: cannot find 'x' in scope
        /Users/me/App/Foo.swift:12:5: error: cannot find 'x' in scope
        /Users/me/App/Bar.swift:3:1: warning: unused variable
        ld: error: undefined symbol
        xcodebuild: error: Scheme Nope is not currently configured
        CompileSwift normal arm64
        """
        let problems = XcodeBridge.parseLog(out)
        XCTAssertEqual(problems.count, 4)
        XCTAssertEqual(problems[0].file, "/Users/me/App/Foo.swift")
        XCTAssertEqual(problems[0].line, 12)
        XCTAssertEqual(problems[0].column, 5)
        XCTAssertEqual(problems[1].severity, .warning)
        XCTAssertNil(problems[2].file)
        XCTAssertEqual(problems[3].message, "Scheme Nope is not currently configured")
    }

    func testSimulators() {
        let out = """
        == Devices ==
        -- iOS 17.5 --
            iPhone 15 (A1B2C3D4-0000-1111-2222-333344445555) (Shutdown)
            iPad Air (A1B2C3D4-0000-1111-2222-333344446666) (Booted)
        """
        let sims = XcodeBridge.parseSimulators(out)
        XCTAssertEqual(sims.map(\.name), ["iPhone 15", "iPad Air"])
        XCTAssertEqual(sims[1].state, "Booted")
        XCTAssertEqual(sims[0].runtime, "iOS 17.5")
    }

    func testColorSwatches() {
        let css = "a { color: #fff; background: #1a2b3c80; border: rgb(255, 0, 0); x: rgba(0 0 0 / 50%); id: #abcdefg }"
        let colors = ColorSwatches.find(in: css)
        XCTAssertEqual(colors.count, 4)
        XCTAssertEqual(colors[0].red, 1, accuracy: 0.001)
        XCTAssertEqual(colors[1].alpha, 128.0 / 255, accuracy: 0.001)
        XCTAssertEqual(colors[2].green, 0)
        XCTAssertEqual(colors[3].alpha, 0.5, accuracy: 0.001)
    }
}
