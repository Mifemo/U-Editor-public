import ArgumentParser
import FormatKit
import Foundation

/// `u-editor convert <in> <out>`: converts between document formats chosen by the file extensions
/// (docx, odt, xlsx, ods, pptx, odp, epub, doc, xls, ppt, gdoc… to md/txt/csv/tsv; iWork preview to pdf).
struct ConvertCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "convert",
        abstract: "Convert a document by file extension (docx, xlsx, pptx, odt, epub… to md, csv…)",
        discussion: """
        The input and output formats come from the file extensions: `u-editor convert report.docx report.md`, \
        `u-editor convert data.xlsx data.csv`. Legacy doc/xls/ppt need LibreOffice (soffice) or, for doc on macOS, textutil. \
        Exit code 2 when the conversion is not supported.
        """
    )

    @Argument(help: "Input file")
    var input: String

    @Argument(help: "Output file; its extension selects the format")
    var output: String

    mutating func run() throws {
        let inputURL = URL(fileURLWithPath: input)
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            throw CLIError.fileNotFound(path: input)
        }
        do {
            try FormatConverter.convert(input: inputURL, output: URL(fileURLWithPath: output))
        } catch let error as FormatError {
            throw CLIError.exportError(message: error.description)
        }
        print("Wrote \(output)")
    }
}
