import Foundation

/// The zones of a fixed-form source line (COBOL, Fortran 77): 1-6 sequence/label, 7 indicator, 8-72 code, 73+ ignored.
public enum FixedFormZone: String, Sendable, Equatable {
    case sequence, indicator, code, identification
}

public enum FixedForm {
    /// Zone of a 1-based column; `codeEnd` is the last code column (72 by default).
    public static func zone(ofColumn column: Int, codeEnd: Int = 72) -> FixedFormZone {
        if column <= 6 { return .sequence }
        if column == 7 { return .indicator }
        return column <= codeEnd ? .code : .identification
    }

    /// True when the line is a comment: `*` or `/` in column 7 (COBOL), or `C`, `c`, `*`, `!` in column 1 (Fortran).
    public static func isComment(_ line: String, cobol: Bool = true) -> Bool {
        let chars = Array(line)
        if cobol { return chars.count > 6 && (chars[6] == "*" || chars[6] == "/") }
        guard let first = chars.first else { return false }
        return first == "C" || first == "c" || first == "*" || first == "!"
    }

    /// Number of characters beyond `codeEnd` on a non-comment line, or 0.
    public static func overflow(_ line: String, codeEnd: Int = 72, cobol: Bool = true) -> Int {
        guard !isComment(line, cobol: cobol) else { return 0 }
        let trimmed = line.reversed().drop(while: { $0 == " " || $0 == "\t" || $0 == "\r" })
        return max(0, trimmed.count - codeEnd)
    }
}

/// Finds COBOL copybooks named by `COPY` statements.
public enum CobolCopybook {
    /// Extensions tried after the bare name, in order.
    public static let extensions = ["cpy", "cbl", "cob", "copy", "cobol"]

    /// The copybook named by a `COPY` statement on this line (`COPY CUSTOMER.`, `COPY "CUST-REC" OF LIB.`), or nil.
    public static func copyName(inLine line: String) -> String? {
        if FixedForm.isComment(line), line.count > 6 { return nil }
        let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "." || $0 == "," })
        guard let index = words.firstIndex(where: { $0.uppercased() == "COPY" }), index + 1 < words.count else {
            return nil
        }
        let name = words[index + 1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return name.isEmpty ? nil : name
    }

    /// Candidate file names for a copybook, most likely first.
    public static func candidateNames(for name: String) -> [String] {
        var names = [name]
        for ext in extensions {
            names.append(name + "." + ext)
            names.append(name + "." + ext.uppercased())
            names.append(name.lowercased() + "." + ext)
        }
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// The first existing copybook in `directories` (the file's folder first, then the configured search paths).
    public static func resolve(_ name: String, in directories: [String], fileExists: (String) -> Bool) -> String? {
        for directory in directories {
            for candidate in candidateNames(for: name) {
                let path = directory.hasSuffix("/") ? directory + candidate : directory + "/" + candidate
                if fileExists(path) { return path }
            }
        }
        return nil
    }
}
