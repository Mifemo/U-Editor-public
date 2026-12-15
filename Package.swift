// swift-tools-version:5.9
import PackageDescription

// MARK: - Tree-sitter (vendored C sources in Targets/TreeSitter)

/// Grammars vendored in `Targets/TreeSitter/CTreeSitter<Suffix>/`: `parser.c` (+ `scanner.c` when present, picked up
/// by SwiftPM's default source scan), the `tree_sitter_<name>()` constructor exported from `include/`, and
/// `queries/highlights.scm` (excluded from the build; embedded in TreeSitterQueries.swift). The TypeScript grammars
/// carry no `queries/` folder.
let treeSitterGrammars: [(name: String, hasQueries: Bool)] = [
    ("Bash", true), ("C", true), ("CPP", true), ("CSharp", true), ("CSS", true), ("Fortran", true),
    ("HTML", true), ("JSON", true), ("Java", true), ("JavaScript", true), ("ObjC", true), ("Pascal", true),
    ("Python", true), ("Rust", true), ("Swift", true), ("TSX", false), ("TypeScript", false),
    // Added with Scripts/vendor-grammar.sh (P4). HCL and GraphQL carry hand-written queries (upstream ships none).
    ("CMake", true), ("Dart", true), ("Elixir", true), ("Go", true), ("GraphQL", true), ("HCL", true), ("Lua", true),
    ("MATLAB", true), ("Make", true), ("Nix", true), ("PHP", true), ("R", true), ("Ruby", true), ("TOML", true),
    ("YAML", true), ("Zig", true),
]

func treeSitterGrammarTarget(_ suffix: String, hasQueries: Bool) -> Target {
    .target(
        name: "CTreeSitter\(suffix)",
        path: "Targets/TreeSitter/CTreeSitter\(suffix)",
        exclude: hasQueries ? ["queries"] : [],
        publicHeadersPath: "include",
        cSettings: [
            .headerSearchPath("."),
        ]
    )
}

let package = Package(
    name: "U-Editor",
    platforms: [
        // macOS 26 Tahoe: the UI uses the Liquid Glass design and SwiftUI APIs introduced up to macOS 26.
        .macOS("26.0"),
        .iOS(.v15)
    ],
    products: [
        .executable(name: "U-Editor", targets: ["U-Editor-App"]),
        // The app as a library: the Xcode app target (project.yml) and the tests link it.
        .library(name: "UEditorKit", targets: ["UEditorKit"]),
        .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
        .executable(name: "U-Editor-CLI", targets: ["U-Editor-CLI"])
    ],
    dependencies: [
        // Local packages. The placeholder packages (AIProviders, DocumentFormats, GitIntegration, LSPClient,
        // TerminalUI, UEditorTesting) are intentionally not linked: they are empty and the real code lives in the
        // two executable targets. Add them back when code moves into them.
        
        // TCA for state management
        // Use 1.21+ for Swift 6.3 strict concurrency support
        .package(url: "https://github.com/pointfreeco/swift-composable-architecture.git", from: "1.21.0"),
        
        // Utilities
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.2.0"),

        // Terminal emulator (VT100/xterm) for the Terminal panel. MIT license.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", "1.20.0"..<"1.99.0"),
    ],
    targets: [
        // Markdown/LaTeX document core ported from Xcode-Markdown: parser, HTML/A4 renderers, exporters
        // (PDF, RTF, Word, Pages, LaTeX), importers (HTML, RTF, Word, Pages, LaTeX), templates, TOC, statistics.
        // Text model and editing logic (buffer, find/replace) shared by the app and the CLI.
        .target(
            name: "TextEngineLib",
            path: "Targets/TextEngineLib"
        ),

        .target(
            name: "MarkdownCore",
            dependencies: [],
            path: "Targets/MarkdownCore"
        ),

        // Language packs (JSON data embedded by Scripts/gen-packs.sh), task variables, problem matchers and the tool
        // probe. Foundation only, so the same source builds on macOS and Linux. The pack JSON files live in
        // Targets/LanguageKit/Packs, outside the target's source folder.
        .target(
            name: "LanguageKit",
            dependencies: [],
            path: "Targets/LanguageKit/Sources"
        ),

        // Document formats (registry, zip, JSON/plist/XML/subtitles/calendar/bibliography/mail readers). Foundation only,
        // so the same source builds on macOS and Linux.
        .target(
            name: "FormatKit",
            dependencies: [],
            path: "Targets/FormatKit/Sources"
        ),

        // The app's code (views, editor, LSP, Git, AI, ...). `U-Editor-App` and the Xcode app target only start it.
        .target(
            name: "UEditorKit",
            dependencies: [
                "TextEngineLib",
                "LanguageKit",
                "FormatKit",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                "MarkdownCore",
                .product(name: "SwiftTerm", package: "SwiftTerm", condition: .when(platforms: [.macOS])),
                // Tree-sitter runtime + grammars (TreeSitterHighlighter).
                "CTreeSitter",
                "CTreeSitterBash", "CTreeSitterC", "CTreeSitterCPP", "CTreeSitterCSharp", "CTreeSitterCSS",
                "CTreeSitterFortran", "CTreeSitterHTML", "CTreeSitterJSON", "CTreeSitterJava", "CTreeSitterJavaScript",
                "CTreeSitterObjC", "CTreeSitterPascal", "CTreeSitterPython", "CTreeSitterRust", "CTreeSitterSwift",
                "CTreeSitterTSX", "CTreeSitterTypeScript",
                "CTreeSitterCMake", "CTreeSitterDart", "CTreeSitterElixir", "CTreeSitterGo", "CTreeSitterGraphQL",
                "CTreeSitterHCL", "CTreeSitterLua", "CTreeSitterMATLAB", "CTreeSitterMake", "CTreeSitterNix",
                "CTreeSitterPHP", "CTreeSitterR", "CTreeSitterRuby", "CTreeSitterTOML", "CTreeSitterYAML",
                "CTreeSitterZig",
            ],
            path: "Targets/U-EditorCore"
        ),

        // The SwiftPM-built app executable (`swift run U-Editor`, Scripts/build-macos-app.sh).
        .executableTarget(
            name: "U-Editor-App",
            dependencies: ["UEditorKit"],
            path: "Targets/U-EditorApp"
        ),
        
        // CLI tool
        .executableTarget(
            name: "U-Editor-CLI",
            dependencies: [
                "TextEngineLib",
                "LanguageKit",
                "FormatKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Targets/U-Editor-CLI"
        ),
        
        // Tree-sitter C runtime v0.25.10 (lib/src + lib/include of the upstream repository). Only `lib.c` is
        // compiled: it is an amalgamation that #includes the other .c files. 0.25 is needed for the grammars
        // generated with ABI 15 (bash, c, cpp, c-sharp, css, fortran, javascript, python, rust); it still loads
        // ABI 13/14 grammars. The defines match upstream's own Package.swift.
        .target(
            name: "CTreeSitter",
            path: "Targets/TreeSitter/CTreeSitter",
            sources: ["lib.c"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .define("_POSIX_C_SOURCE", to: "200112L"),
                .define("_DEFAULT_SOURCE"),
                .define("_DARWIN_C_SOURCE"),
            ]
        ),

        .testTarget(
            name: "MarkdownCoreTests",
            dependencies: ["MarkdownCore"],
            path: "Tests/MarkdownCoreTests"
        ),

        .testTarget(
            name: "LanguageKitTests",
            dependencies: ["LanguageKit"],
            path: "Tests/LanguageKitTests"
        ),

        .testTarget(
            name: "FormatKitTests",
            dependencies: ["FormatKit"],
            path: "Tests/FormatKitTests"
        ),

        .testTarget(
            name: "TextEngineTests",
            dependencies: ["TextEngineLib"],
            path: "Tests/TextEngineTests"
        ),
        
        // Unit tests of the app logic (parsers, git backend against a temporary repository, session store, ...).
        .testTarget(
            name: "U-EditorAppTests",
            dependencies: ["UEditorKit", "LanguageKit"],
            path: "Tests/AppTests"
        ),

        // Unit tests of the CLI services (formatter, converters, scaffolding).
        .testTarget(
            name: "U-EditorCLIUnitTests",
            dependencies: [
                "U-Editor-CLI",
                "LanguageKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Tests/CLIUnitTests"
        ),

        .testTarget(
            name: "CLIIntegrationTests",
            dependencies: [],
            path: "Tests/U-Editor-CLITests"
        ),
    ]
)

// The vendored tree-sitter grammars (one C target each, see `treeSitterGrammars`).
package.targets.append(contentsOf: treeSitterGrammars.map { treeSitterGrammarTarget($0.name, hasQueries: $0.hasQueries) })
