import Foundation
import LanguageKit

/// Comprehensive registry mapping all supported programming languages to their LSP servers and properties.
/// The table below is the built-in fallback; a language pack (`LanguageKit`) with the same id replaces the server
/// command of its entry, and a pack with a server but no entry here adds a language.
struct LanguageRegistry {
    /// Built-in entries with the server of their language pack, then the languages that exist only as packs.
    static let allLanguages: [LanguageInfo] = curatedLanguages + packOnlyLanguages

    /// Language ids and extension lookup for the editor stay on the curated table, so ids do not change when a pack
    /// is added (`md` stays `md`).
    private static let curatedLanguages: [LanguageInfo] = builtInLanguages.map { info -> LanguageInfo in
        guard let lsp = LanguagePackStore.shared.pack(id: info.language)?.lsp else { return info }
        return LanguageInfo(
            language: info.language,
            extensions: info.extensions,
            serverName: lsp.cmd,
            serverCommand: lsp.cmd,
            serverArguments: lsp.args,
            mimeTypes: info.mimeTypes,
            tier: info.tier,
            features: info.features
        )
    }

    private static let packOnlyLanguages: [LanguageInfo] = {
        let known = Set(builtInLanguages.map { $0.language })
        return LanguagePackStore.shared.packs.compactMap { pack -> LanguageInfo? in
            guard !known.contains(pack.id), let lsp = pack.lsp else { return nil }
            return LanguageInfo(
                language: pack.id,
                extensions: pack.extensions.map { $0.lowercased() },
                serverName: lsp.cmd,
                serverCommand: lsp.cmd,
                serverArguments: lsp.args,
                mimeTypes: [],
                tier: .tier3,
                features: [.completion, .hover, .diagnostics]
            )
        }
    }()

    private static let builtInLanguages: [LanguageInfo] = [
        // Tier 1: Core languages with well-maintained LSP servers
        LanguageInfo(
            language: "typescript",
            extensions: ["ts", "tsx"],
            serverName: "typescript-language-server",
            serverCommand: "typescript-language-server",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/typescript"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .rename, .codeAction, .diagnostics]
        ),
        LanguageInfo(
            language: "javascript",
            extensions: ["js", "jsx", "mjs", "cjs"],
            serverName: "typescript-language-server",
            serverCommand: "typescript-language-server",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/javascript", "text/javascript"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .rename, .codeAction, .diagnostics]
        ),
        LanguageInfo(
            language: "css",
            extensions: ["css", "scss", "less"],
            serverName: "vscode-css-language-server",
            serverCommand: "vscode-css-language-server",
            serverArguments: ["--stdio"],
            mimeTypes: ["text/css", "text/scss", "text/less"],
            tier: .tier1,
            features: [.completion, .hover, .diagnostics]
        ),
        LanguageInfo(
            language: "html",
            extensions: ["html", "htm", "xhtml"],
            serverName: "vscode-html-language-server",
            serverCommand: "vscode-html-language-server",
            serverArguments: ["--stdio"],
            mimeTypes: ["text/html"],
            tier: .tier1,
            features: [.completion, .hover, .diagnostics]
        ),
        LanguageInfo(
            language: "python",
            extensions: ["py", "pyw", "pyi"],
            serverName: "pyright",
            serverCommand: "pyright",
            serverArguments: ["--stdio"],
            mimeTypes: ["text/x-python"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "go",
            extensions: ["go"],
            serverName: "gopls",
            serverCommand: "gopls",
            serverArguments: ["serve"],
            mimeTypes: ["text/x-go"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .rename, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "rust",
            extensions: ["rs"],
            serverName: "rust-analyzer",
            serverCommand: "rust-analyzer",
            serverArguments: [],
            mimeTypes: ["text/x-rust"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .rename, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "c",
            extensions: ["c", "h"],
            serverName: "clangd",
            serverCommand: "clangd",
            serverArguments: ["--header-insertion=iwyu"],
            mimeTypes: ["text/x-csrc", "text/x-chdr"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "cpp",
            extensions: ["cpp", "cc", "cxx", "hpp", "hh", "h++", "hxx"],
            serverName: "clangd",
            serverCommand: "clangd",
            serverArguments: ["--header-insertion=iwyu"],
            mimeTypes: ["text/x-c++src", "text/x-c++hdr"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "objc",
            extensions: ["m", "mm", "h"],
            serverName: "clangd",
            serverCommand: "clangd",
            serverArguments: [],
            mimeTypes: ["text/x-objective-c", "text/x-objective-c++"],
            tier: .tier1,
            features: [.completion, .hover, .definition, .references, .diagnostics]
        ),

        // Tier 2: Important languages with mature LSP support
        LanguageInfo(
            language: "swift",
            extensions: ["swift"],
            serverName: "sourcekit-lsp",
            serverCommand: "sourcekit-lsp",
            serverArguments: [],
            mimeTypes: ["text/x-swift"],
            tier: .tier2,
            features: [.completion, .hover, .definition, .diagnostics]
        ),
        LanguageInfo(
            language: "java",
            extensions: ["java"],
            serverName: "java",
            serverCommand: "java",
            serverArguments: ["-jar", "/path/to/eclipse-jdt-ls.jar"],
            mimeTypes: ["text/x-java"],
            tier: .tier2,
            features: [.completion, .hover, .definition, .references, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "kotlin",
            extensions: ["kt", "kts"],
            serverName: "kotlin-language-server",
            serverCommand: "kotlin-language-server",
            serverArguments: [],
            mimeTypes: ["text/x-kotlin"],
            tier: .tier2,
            features: [.completion, .hover, .diagnostics]
        ),
        LanguageInfo(
            language: "csharp",
            extensions: ["cs"],
            serverName: "OmniSharp",
            serverCommand: "OmniSharp",
            serverArguments: ["-lsp"],
            mimeTypes: ["text/x-csharp"],
            tier: .tier2,
            features: [.completion, .hover, .definition, .references, .rename, .diagnostics, .codeAction]
        ),
        LanguageInfo(
            language: "ruby",
            extensions: ["rb", "erb", "gemfile"],
            serverName: "solargraph",
            serverCommand: "solargraph",
            serverArguments: ["stdio"],
            mimeTypes: ["text/x-ruby"],
            tier: .tier2,
            features: [.completion, .hover, .definition, .diagnostics]
        ),
        LanguageInfo(
            language: "php",
            extensions: ["php", "phtml", "php3", "php4", "php5", "php7", "php8"],
            serverName: "intelephense",
            serverCommand: "intelephense",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/x-php"],
            tier: .tier2,
            features: [.completion, .hover, .definition, .references, .diagnostics]
        ),
        LanguageInfo(
            language: "shell",
            extensions: ["sh", "bash", "zsh"],
            serverName: "bash-language-server",
            serverCommand: "bash-language-server",
            serverArguments: ["start"],
            mimeTypes: ["text/x-shellscript"],
            tier: .tier2,
            features: [.completion, .hover, .diagnostics]
        ),

        // Tier 3: Extended language support
        LanguageInfo(
            language: "r",
            extensions: ["r", "R", "Rmd"],
            serverName: "R",
            serverCommand: "R",
            serverArguments: ["--slave", "-e", "languageserver::run()"],
            mimeTypes: ["text/x-r-source"],
            tier: .tier3,
            features: [.completion, .hover, .diagnostics]
        ),
        LanguageInfo(
            language: "fortran",
            extensions: ["f", "f90", "f95", "f03", "f08"],
            serverName: "fortls",
            serverCommand: "fortls",
            serverArguments: [],
            mimeTypes: ["text/x-fortran"],
            tier: .tier3,
            features: [.completion, .hover, .diagnostics]
        ),
        LanguageInfo(
            language: "pascal",
            extensions: ["pas", "pp", "lpr"],
            serverName: "fpc-lsp",
            serverCommand: "fpc-lsp",
            serverArguments: [],
            mimeTypes: ["text/x-pascal"],
            tier: .tier3,
            features: [.completion, .diagnostics]
        ),
        LanguageInfo(
            language: "turbo-pascal",
            extensions: ["tp", "pas"],
            serverName: "fpc-lsp",
            serverCommand: "fpc-lsp",
            serverArguments: [],
            mimeTypes: ["text/x-pascal"],
            tier: .tier3,
            features: [.diagnostics]
        ),
        LanguageInfo(
            language: "visualbasic",
            extensions: ["vb", "vbs"],
            serverName: "OmniSharp",
            serverCommand: "OmniSharp",
            serverArguments: ["-lsp"],
            mimeTypes: ["text/x-vb"],
            tier: .tier3,
            features: [.completion, .diagnostics]
        ),
        LanguageInfo(
            language: "assembly",
            extensions: ["s", "S", "asm"],
            serverName: "asm-lsp",
            serverCommand: "asm-lsp",
            serverArguments: [],
            mimeTypes: ["text/x-asm"],
            tier: .tier3,
            features: [.diagnostics]
        ),

        // Tier 4: Data and markup languages (limited interactive features)
        LanguageInfo(
            language: "json",
            extensions: ["json", "jsonc"],
            serverName: "vscode-json-languageserver",
            serverCommand: "vscode-json-languageserver",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/json"],
            tier: .tier4,
            features: [.completion, .hover, .diagnostics, .validation]
        ),
        LanguageInfo(
            language: "yaml",
            extensions: ["yaml", "yml"],
            serverName: "yaml-language-server",
            serverCommand: "yaml-language-server",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/x-yaml"],
            tier: .tier4,
            features: [.completion, .hover, .diagnostics, .validation]
        ),
        LanguageInfo(
            language: "xml",
            extensions: ["xml", "xsl", "xsd", "dtd"],
            serverName: "xml-languageserver",
            serverCommand: "xml-languageserver",
            serverArguments: ["--stdio"],
            mimeTypes: ["application/xml", "text/xml"],
            tier: .tier4,
            features: [.completion, .hover, .diagnostics, .validation]
        ),
        LanguageInfo(
            language: "toml",
            extensions: ["toml"],
            serverName: "taplo",
            serverCommand: "taplo",
            serverArguments: ["lsp", "stdio"],
            mimeTypes: ["application/toml"],
            tier: .tier4,
            features: [.completion, .hover, .diagnostics, .validation]
        ),
        LanguageInfo(
            language: "basic",
            extensions: ["bas", "basic"],
            serverName: nil, // No standard LSP server
            serverCommand: nil,
            serverArguments: [],
            mimeTypes: ["text/x-basic"],
            tier: .tier4,
            features: [] // Syntax highlighting only
        ),
    ]

    /// Find language info by language name; a pack alias (`md`, `ts`) finds the language of its pack.
    static func findLanguage(_ name: String) -> LanguageInfo? {
        let key = name.lowercased()
        if let info = allLanguages.first(where: { $0.language.lowercased() == key }) { return info }
        guard let pack = LanguagePackStore.shared.pack(alias: key) else { return nil }
        return allLanguages.first { $0.language.lowercased() == pack.id.lowercased() }
    }

    /// Find language info by file extension
    static func findLanguageByExtension(_ ext: String) -> LanguageInfo? {
        let normalizedExt = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return allLanguages.first { $0.extensions.contains(normalizedExt) }
    }

    /// Get language ID from file extension
    static func languageIdForExtension(_ ext: String) -> String? {
        let normalizedExt = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return curatedLanguages.first { $0.extensions.contains(normalizedExt) }?.language
    }
}

// MARK: - LanguageInfo

/// Static description of a language: file extensions, language server command and arguments, support tier and LSP features.
struct LanguageInfo {
    let language: String
    let extensions: [String]
    let serverName: String?
    let serverCommand: String?
    let serverArguments: [String]
    let mimeTypes: [String]
    let tier: LanguageTier
    let features: [LSPFeature]

    var isSupported: Bool {
        serverCommand != nil
    }
}

/// Support level: 1 core and fully tested, 2 important, 3 extended, 4 data/markup languages.
enum LanguageTier: Int {
    case tier1 = 1 // Core languages, fully tested
    case tier2 = 2 // Important, well-supported
    case tier3 = 3 // Extended support
    case tier4 = 4 // Data/markup languages
}

/// LSP features a language entry is expected to provide.
enum LSPFeature {
    case completion
    case hover
    case definition
    case typeDefinition
    case implementation
    case references
    case rename
    case codeAction
    case diagnostics
    case formatting
    case documentSymbol
    case workspaceSymbol
    case validation // For data/markup languages
}
