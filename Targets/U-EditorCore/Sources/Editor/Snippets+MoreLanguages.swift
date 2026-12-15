import Foundation

// Built-in starter snippets for more languages (the first tier lives in Snippets.swift). Each set is a short kit:
// a declaration, a loop, a conditional and the usual output call. Bodies use the `Snippet` syntax.
extension SnippetLibrary {

    /// Ruby: definitions, blocks and exception handling.
    static let rubySnippets: [Snippet] = [
        starter("def", "def", "Method", "def ${1:name}(${2})\n    $0\nend"),
        starter("class", "class", "Class", "class ${1:Name}\n    $0\nend"),
        starter("module", "module", "Module", "module ${1:Name}\n    $0\nend"),
        starter("each", "each", "Block iteration", "${1:items}.each do |${2:item}|\n    $0\nend"),
        starter("if", "if", "If statement", "if ${1:condition}\n    $0\nend"),
        starter("begin", "begin/rescue", "Rescue block", "begin\n    $0\nrescue ${1:StandardError} => ${2:error}\n    ${3:raise}\nend"),
        starter("p", "p", "Print a value (inspect)", "p ${1:value}")
    ]

    /// PHP: functions, classes, loops and exceptions. `$$` keeps the PHP sigil literal.
    static let phpSnippets: [Snippet] = [
        starter("function", "function", "Function", "function ${1:name}(${2}) {\n    $0\n}"),
        starter("class", "class", "Class", "class ${1:Name}\n{\n    $0\n}"),
        starter("ctor", "__construct", "Constructor", "public function __construct(${1}) {\n    $0\n}"),
        starter("foreach", "foreach", "Loop over an array", "foreach ($${1:items} as $${2:item}) {\n    $0\n}"),
        starter("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        starter("try", "try/catch", "Exception handling", "try {\n    $0\n} catch (${1:Exception} $${2:e}) {\n    ${3}\n}"),
        starter("echo", "echo", "Print a value", "echo ${1:value};"),
        starter("namespace", "namespace", "Namespace", "namespace ${1:App};")
    ]

    /// Kotlin: functions, data classes, loops and `when`.
    static let kotlinSnippets: [Snippet] = [
        starter("main", "main", "Main function", "fun main() {\n    ${1:println(\"Hello\")}\n}"),
        starter("fun", "fun", "Function", "fun ${1:name}(${2}): ${3:Unit} {\n    $0\n}"),
        starter("class", "class", "Class", "class ${1:Name} {\n    $0\n}"),
        starter("data", "data class", "Data class", "data class ${1:Name}(val ${2:value}: ${3:String})"),
        starter("for", "for", "Loop over a collection", "for (${1:item} in ${2:items}) {\n    $0\n}"),
        starter("when", "when", "When expression", "when (${1:value}) {\n    ${2:else} -> $0\n}"),
        starter("println", "println", "Print a line", "println(${1:value})")
    ]

    /// C#: classes, methods, properties, loops and exceptions.
    static let csharpSnippets: [Snippet] = [
        starter("class", "class", "Class", "class ${1:Name}\n{\n    $0\n}"),
        starter("method", "method", "Method", "public ${1:void} ${2:Name}(${3})\n{\n    $0\n}"),
        starter("prop", "prop", "Auto property", "public ${1:string} ${2:Name} { get; set; }"),
        starter("foreach", "foreach", "Loop over a collection", "foreach (var ${1:item} in ${2:items})\n{\n    $0\n}"),
        starter("try", "try/catch", "Exception handling", "try\n{\n    $0\n}\ncatch (${1:Exception} ${2:ex})\n{\n    ${3}\n}"),
        starter("namespace", "namespace", "Namespace", "namespace ${1:App}\n{\n    $0\n}"),
        starter("cw", "Console.WriteLine", "Print a line", "Console.WriteLine(${1:value});"),
        starter("var", "var", "Local variable", "var ${1:name} = ${2:value};")
    ]

    /// Dart: entry point, functions, async functions, loops and printing.
    static let dartSnippets: [Snippet] = [
        starter("main", "main", "Main function", "void main() {\n    ${1:print('Hello');}\n}"),
        starter("fun", "function", "Function", "${1:void} ${2:name}(${3}) {\n    $0\n}"),
        starter("async", "async function", "Async function", "Future<${1:void}> ${2:name}() async {\n    $0\n}"),
        starter("class", "class", "Class", "class ${1:Name} {\n    $0\n}"),
        starter("for", "for in", "Loop over a collection", "for (final ${1:item} in ${2:items}) {\n    $0\n}"),
        starter("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        starter("print", "print", "Print a value", "print(${1:value});"),
        starter("final", "final", "Final variable", "final ${1:name} = ${2:value};")
    ]

    /// Lua: functions, loops and module requires.
    static let luaSnippets: [Snippet] = [
        starter("function", "function", "Function", "function ${1:name}(${2})\n    $0\nend"),
        starter("lfn", "local function", "Local function", "local function ${1:name}(${2})\n    $0\nend"),
        starter("if", "if", "If statement", "if ${1:condition} then\n    $0\nend"),
        starter("ipairs", "for ipairs", "Loop over a list", "for ${1:_}, ${2:item} in ipairs(${3:items}) do\n    $0\nend"),
        starter("fori", "numeric for", "Counting loop", "for ${1:i} = ${2:1}, ${3:n} do\n    $0\nend"),
        starter("print", "print", "Print a value", "print(${1:value})"),
        starter("require", "require", "Require a module", "local ${1:name} = require(\"${2:module}\")")
    ]

    /// Shorthand for a `Snippet`, keeping the tables above one line per snippet.
    private static func starter(_ trigger: String, _ title: String, _ detail: String, _ body: String) -> Snippet {
        Snippet(trigger: trigger, title: title, detail: detail, body: body)
    }
}
