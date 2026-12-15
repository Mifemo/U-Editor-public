import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A parameter of a scripting command.
public struct SDEFParameter: Sendable, Equatable {
    public var name: String
    public var type: String
    public var isOptional: Bool
    public var summary: String

    public init(name: String, type: String = "", isOptional: Bool = false, summary: String = "") {
        self.name = name
        self.type = type
        self.isOptional = isOptional
        self.summary = summary
    }
}

/// A command or event of a scripting suite.
public struct SDEFCommand: Sendable, Equatable {
    public var name: String
    public var code: String
    public var summary: String
    public var directParameter: SDEFParameter?
    public var parameters: [SDEFParameter]
    public var resultType: String?
    public var isEvent: Bool

    public init(name: String, code: String = "", summary: String = "", directParameter: SDEFParameter? = nil,
                parameters: [SDEFParameter] = [], resultType: String? = nil, isEvent: Bool = false) {
        self.name = name
        self.code = code
        self.summary = summary
        self.directParameter = directParameter
        self.parameters = parameters
        self.resultType = resultType
        self.isEvent = isEvent
    }

    /// An AppleScript-style signature: `open file, with properties record`.
    public var signature: String {
        var text = name
        if let direct = directParameter {
            text += " " + (direct.type.isEmpty ? "specifier" : direct.type)
        }
        for parameter in parameters {
            let part = parameter.type.isEmpty ? parameter.name : "\(parameter.name) \(parameter.type)"
            text += parameter.isOptional ? " [\(part)]" : " \(part)"
        }
        if let resultType, !resultType.isEmpty { text += " → \(resultType)" }
        return text
    }
}

/// A class (object type) of a scripting suite.
public struct SDEFClass: Sendable, Equatable {
    public var name: String
    public var code: String
    public var inherits: String?
    public var summary: String
    public var properties: [SDEFParameter]
    public var elements: [String]

    public init(name: String, code: String = "", inherits: String? = nil, summary: String = "",
                properties: [SDEFParameter] = [], elements: [String] = []) {
        self.name = name
        self.code = code
        self.inherits = inherits
        self.summary = summary
        self.properties = properties
        self.elements = elements
    }
}

/// An enumeration of a scripting suite.
public struct SDEFEnumeration: Sendable, Equatable {
    public var name: String
    public var values: [String]

    public init(name: String, values: [String] = []) {
        self.name = name
        self.values = values
    }
}

/// A suite: a group of commands, classes and enumerations.
public struct SDEFSuite: Sendable, Equatable {
    public var name: String
    public var code: String
    public var summary: String
    public var commands: [SDEFCommand] = []
    public var classes: [SDEFClass] = []
    public var enumerations: [SDEFEnumeration] = []

    public init(name: String, code: String = "", summary: String = "") {
        self.name = name
        self.code = code
        self.summary = summary
    }
}

/// A parsed scripting dictionary (`.sdef`).
public struct SDEFDictionary: Sendable, Equatable {
    public var title: String
    public var suites: [SDEFSuite]

    public init(title: String = "", suites: [SDEFSuite] = []) {
        self.title = title
        self.suites = suites
    }

    public var commandCount: Int { suites.reduce(0) { $0 + $1.commands.count } }
}

/// Parses the XML of an `.sdef` scripting dictionary (what `sdef /Applications/Foo.app` prints).
public enum SDEFParser {
    /// Nil when the data is not well-formed XML.
    public static func parse(_ data: Data) -> SDEFDictionary? {
        let parser = XMLParser(data: data)
        let builder = Builder()
        parser.delegate = builder
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return nil }
        return builder.dictionary
    }

    public static func parse(_ text: String) -> SDEFDictionary? {
        parse(Data(text.utf8))
    }

    /// Case-insensitive filter over suite, command, class and enumeration names; an empty query returns everything.
    public static func filter(_ dictionary: SDEFDictionary, query: String) -> SDEFDictionary {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return dictionary }
        var result = SDEFDictionary(title: dictionary.title)
        for var suite in dictionary.suites {
            if suite.name.lowercased().contains(needle) {
                result.suites.append(suite)
                continue
            }
            suite.commands = suite.commands.filter { $0.name.lowercased().contains(needle) }
            suite.classes = suite.classes.filter { $0.name.lowercased().contains(needle) }
            suite.enumerations = suite.enumerations.filter { $0.name.lowercased().contains(needle) }
            if !suite.commands.isEmpty || !suite.classes.isEmpty || !suite.enumerations.isEmpty {
                result.suites.append(suite)
            }
        }
        return result
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var dictionary = SDEFDictionary()
        private var suite: SDEFSuite?
        private var command: SDEFCommand?
        private var cls: SDEFClass?
        private var enumeration: SDEFEnumeration?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes a: [String: String] = [:]) {
            switch elementName {
            case "dictionary":
                dictionary.title = a["title"] ?? ""
            case "suite":
                suite = SDEFSuite(name: a["name"] ?? "", code: a["code"] ?? "", summary: a["description"] ?? "")
            case "command", "event":
                command = SDEFCommand(name: a["name"] ?? "", code: a["code"] ?? "", summary: a["description"] ?? "",
                                      isEvent: elementName == "event")
            case "direct-parameter":
                command?.directParameter = SDEFParameter(name: "direct", type: a["type"] ?? "",
                                                         isOptional: a["optional"] == "yes",
                                                         summary: a["description"] ?? "")
            case "parameter":
                command?.parameters.append(SDEFParameter(name: a["name"] ?? "", type: a["type"] ?? "",
                                                         isOptional: a["optional"] == "yes",
                                                         summary: a["description"] ?? ""))
            case "result":
                command?.resultType = a["type"]
            case "class", "record-type":
                cls = SDEFClass(name: a["name"] ?? "", code: a["code"] ?? "", inherits: a["inherits"],
                                summary: a["description"] ?? "")
            case "property":
                cls?.properties.append(SDEFParameter(name: a["name"] ?? "", type: a["type"] ?? "",
                                                     isOptional: a["access"] == "r",
                                                     summary: a["description"] ?? ""))
            case "element":
                if let type = a["type"] { cls?.elements.append(type) }
            case "enumeration":
                enumeration = SDEFEnumeration(name: a["name"] ?? "")
            case "enumerator":
                if let name = a["name"] { enumeration?.values.append(name) }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            switch elementName {
            case "command", "event":
                if let command { suite?.commands.append(command) }
                command = nil
            case "class", "record-type":
                if let cls { suite?.classes.append(cls) }
                cls = nil
            case "enumeration":
                if let enumeration { suite?.enumerations.append(enumeration) }
                enumeration = nil
            case "suite":
                if let suite { dictionary.suites.append(suite) }
                suite = nil
            default:
                break
            }
        }
    }
}
