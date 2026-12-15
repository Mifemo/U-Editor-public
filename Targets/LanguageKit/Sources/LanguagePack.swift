import Foundation

// MARK: - JSON value

/// A JSON document of any shape. Used for pack fields whose content is defined by an external tool
/// (LSP `initializationOptions`, DAP launch templates), so they stay `Sendable` and `Equatable`.
public enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// The value as JSON text (keys sorted), or nil if it cannot be encoded.
    public var jsonString: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The value as Foundation objects (`NSNull`, `NSNumber`, `String`, `[Any]`, `[String: Any]`).
    public var foundationObject: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        case .array(let value): return value.map { $0.foundationObject }
        case .object(let value): return value.mapValues { $0.foundationObject }
        }
    }

    /// The members when this is an object.
    public var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }
}

// MARK: - Tolerant decoding helper

extension KeyedDecodingContainer {
    /// The value for `key`, or nil when it is missing, null or of an unexpected type (a bad optional field must not
    /// make the whole pack unusable).
    fileprivate func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        guard let value = try? decodeIfPresent(type, forKey: key) else { return nil }
        return value
    }
}

// MARK: - LanguagePack

/// One language described as data: how to recognize it, highlight it and which tools serve it. The source of truth
/// is `Targets/LanguageKit/Packs/<id>.json`; `Scripts/gen-packs.sh` embeds the files into `Packs.generated.swift`.
/// Only `id`, `name` and `extensions` are required; unknown keys are ignored and malformed optional fields are dropped.
public struct LanguagePack: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var aliases: [String] = []
    public var extensions: [String]
    public var filenames: [String] = []
    /// Extensions this pack only claims weakly: another pack may own them (`extensions`); this pack is chosen for
    /// such a file only when one of its `contentHints` matches the content, or when no pack owns the extension.
    public var weakExtensions: [String]?
    /// Regular expressions (ICU syntax, matched per line: `^` and `$` anchor at line boundaries) tried against the
    /// start of a file's content to tell this language from others sharing an extension. Invalid ones are ignored.
    public var contentHints: [String]?
    /// Simple globs matched against the path: `*` (no `/`), `**` (any depth), `?`. A pattern without `/` is matched
    /// against the file name (`*.dockerfile`, `docker-compose*.yml`), one with `/` against the path's tail
    /// (`.github/workflows/*.yml`).
    public var pathPatterns: [String]?
    /// Interpreter names found in a `#!` line (`python3`, `node`, `Rscript`).
    public var shebangs: [String] = []
    public var comment: Comment?
    /// Bracket pairs, each `[open, close]`.
    public var brackets: [[String]] = []
    /// Name of the vendored tree-sitter grammar.
    public var treeSitter: String?
    public var lexer: Lexer?
    public var lsp: LSP?
    public var dap: DAP?
    public var format: Format?
    public var lint: Lint?
    /// Optional auto-fixer run on save (ruff check --fix, eslint --fix, …); same shape as `format`.
    public var fix: Format?
    /// Command line (task variables allowed) that runs the current file.
    public var run: String?
    public var build: String?
    public var test: String?
    public var repl: Repl?
    public var inspector: String?
    /// URL template for documentation lookup (`${word}` allowed).
    public var docs: String?
    /// File name of the bundled snippet set.
    public var snippets: String?
    public var columns: Columns?

    public init(id: String, name: String, extensions: [String]) {
        self.id = id
        self.name = name
        self.extensions = extensions
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, aliases, extensions, filenames, weakExtensions, contentHints, pathPatterns, shebangs, comment, brackets, treeSitter, lexer, lsp, dap
        case format, lint, fix, run, build, test, repl, inspector, docs, snippets, columns
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        extensions = try c.decode([String].self, forKey: .extensions)
        aliases = c.lenient([String].self, .aliases) ?? []
        filenames = c.lenient([String].self, .filenames) ?? []
        weakExtensions = c.lenient([String].self, .weakExtensions)
        contentHints = c.lenient([String].self, .contentHints)
        pathPatterns = c.lenient([String].self, .pathPatterns)
        shebangs = c.lenient([String].self, .shebangs) ?? []
        comment = c.lenient(Comment.self, .comment)
        brackets = c.lenient([[String]].self, .brackets) ?? []
        treeSitter = c.lenient(String.self, .treeSitter)
        lexer = c.lenient(Lexer.self, .lexer)
        lsp = c.lenient(LSP.self, .lsp)
        dap = c.lenient(DAP.self, .dap)
        format = c.lenient(Format.self, .format)
        lint = c.lenient(Lint.self, .lint)
        fix = c.lenient(Format.self, .fix)
        run = c.lenient(String.self, .run)
        build = c.lenient(String.self, .build)
        test = c.lenient(String.self, .test)
        repl = c.lenient(Repl.self, .repl)
        inspector = c.lenient(String.self, .inspector)
        docs = c.lenient(String.self, .docs)
        snippets = c.lenient(String.self, .snippets)
        columns = c.lenient(Columns.self, .columns)
    }

    /// Decodes a pack from JSON text.
    public static func decode(json: String) throws -> LanguagePack {
        try JSONDecoder().decode(LanguagePack.self, from: Data(json.utf8))
    }

    /// The bracket pairs as (open, close); entries that are not two strings are skipped.
    public var bracketPairs: [(open: String, close: String)] {
        brackets.compactMap { $0.count == 2 ? (open: $0[0], close: $0[1]) : nil }
    }

    // MARK: Nested types

    /// An install hint per platform (a shell command or a short instruction).
    public struct Install: Codable, Sendable, Equatable {
        public var mac: String?
        public var linux: String?

        public init(mac: String? = nil, linux: String? = nil) {
            self.mac = mac
            self.linux = linux
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            mac = c.lenient(String.self, .mac)
            linux = c.lenient(String.self, .linux)
        }

        private enum CodingKeys: String, CodingKey { case mac, linux }

        /// The hint for the platform this code runs on.
        public var current: String? {
            #if os(macOS)
            return mac ?? linux
            #else
            return linux ?? mac
            #endif
        }
    }

    public struct Comment: Codable, Sendable, Equatable {
        public var line: String?
        /// `[open, close]`
        public var block: [String]?

        public init(line: String? = nil, block: [String]? = nil) {
            self.line = line
            self.block = block
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            line = c.lenient(String.self, .line)
            block = c.lenient([String].self, .block)
        }

        private enum CodingKeys: String, CodingKey { case line, block }

        public var blockPair: (open: String, close: String)? {
            guard let block, block.count == 2 else { return nil }
            return (open: block[0], close: block[1])
        }
    }

    /// Word lists for the generic lexer (languages without a tree-sitter grammar, and as the fallback).
    public struct Lexer: Codable, Sendable, Equatable {
        public var keywords: [String] = []
        public var types: [String] = []
        public var builtins: [String] = []
        /// Words highlighted as constants (`true`, `NULL`); nil keeps the lexer's defaults.
        public var constants: [String]?
        public var strings: [String] = ["\"", "'"]
        public var caseInsensitive: Bool = false

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            keywords = c.lenient([String].self, .keywords) ?? []
            types = c.lenient([String].self, .types) ?? []
            builtins = c.lenient([String].self, .builtins) ?? []
            constants = c.lenient([String].self, .constants)
            strings = c.lenient([String].self, .strings) ?? ["\"", "'"]
            caseInsensitive = c.lenient(Bool.self, .caseInsensitive) ?? false
        }

        private enum CodingKeys: String, CodingKey { case keywords, types, builtins, constants, strings, caseInsensitive }
    }

    public struct LSP: Codable, Sendable, Equatable {
        public var cmd: String
        public var args: [String] = []
        /// Other executables that speak the same protocol with the same arguments (tried when `cmd` is missing).
        public var alternatives: [String] = []
        public var initOptions: JSONValue?
        public var install: Install?

        public init(cmd: String, args: [String] = []) {
            self.cmd = cmd
            self.args = args
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try c.decode(String.self, forKey: .cmd)
            args = c.lenient([String].self, .args) ?? []
            alternatives = c.lenient([String].self, .alternatives) ?? []
            initOptions = c.lenient(JSONValue.self, .initOptions)
            install = c.lenient(Install.self, .install)
        }

        private enum CodingKeys: String, CodingKey { case cmd, args, alternatives, initOptions, install }
    }

    public struct DAP: Codable, Sendable, Equatable {
        public var cmd: String
        public var args: [String] = []
        /// Adapter type (`lldb-dap`, `debugpy`, `pwa-node`).
        public var type: String?
        /// Launch configuration template (task variables allowed).
        public var launch: JSONValue?
        public var install: Install?

        public init(cmd: String, args: [String] = []) {
            self.cmd = cmd
            self.args = args
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try c.decode(String.self, forKey: .cmd)
            args = c.lenient([String].self, .args) ?? []
            type = c.lenient(String.self, .type)
            launch = c.lenient(JSONValue.self, .launch)
            install = c.lenient(Install.self, .install)
        }

        private enum CodingKeys: String, CodingKey { case cmd, args, type, launch, install }
    }

    public struct Format: Codable, Sendable, Equatable {
        public var cmd: String
        public var args: [String] = []
        /// True when the tool rewrites the file on disk; false when it reads stdin and writes the result to stdout.
        public var inPlace: Bool = false
        public var install: Install?

        public init(cmd: String, args: [String] = [], inPlace: Bool = false) {
            self.cmd = cmd
            self.args = args
            self.inPlace = inPlace
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try c.decode(String.self, forKey: .cmd)
            args = c.lenient([String].self, .args) ?? []
            inPlace = c.lenient(Bool.self, .inPlace) ?? false
            install = c.lenient(Install.self, .install)
        }

        private enum CodingKeys: String, CodingKey { case cmd, args, inPlace, install }
    }

    public struct Lint: Codable, Sendable, Equatable {
        public var cmd: String
        public var args: [String] = []
        /// Regular expression with the named groups `file`, `line`, `col`, `sev`, `msg`, applied to every output line.
        public var matcher: String?
        public var install: Install?

        public init(cmd: String, args: [String] = [], matcher: String? = nil) {
            self.cmd = cmd
            self.args = args
            self.matcher = matcher
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try c.decode(String.self, forKey: .cmd)
            args = c.lenient([String].self, .args) ?? []
            matcher = c.lenient(String.self, .matcher)
            install = c.lenient(Install.self, .install)
        }

        private enum CodingKeys: String, CodingKey { case cmd, args, matcher, install }
    }

    public struct Repl: Codable, Sendable, Equatable {
        public var cmd: String
        /// Used when `cmd` is not installed.
        public var fallback: String?

        public init(cmd: String, fallback: String? = nil) {
            self.cmd = cmd
            self.fallback = fallback
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try c.decode(String.self, forKey: .cmd)
            fallback = c.lenient(String.self, .fallback)
        }

        private enum CodingKeys: String, CodingKey { case cmd, fallback }
    }

    public struct Columns: Codable, Sendable, Equatable {
        public var rulers: [Int] = []
        /// Fixed-form source (Fortran 77, COBOL): columns 1-6 are labels, the rest is code.
        public var fixedForm: Bool = false

        public init(rulers: [Int] = [], fixedForm: Bool = false) {
            self.rulers = rulers
            self.fixedForm = fixedForm
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rulers = c.lenient([Int].self, .rulers) ?? []
            fixedForm = c.lenient(Bool.self, .fixedForm) ?? false
        }

        private enum CodingKeys: String, CodingKey { case rulers, fixedForm }
    }
}
