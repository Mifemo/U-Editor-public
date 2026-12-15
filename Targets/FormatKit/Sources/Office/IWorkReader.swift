import Foundation

/// iWork packages (.pages, .numbers, .key): the bundled preview PDF, and text from the pre-2013 `index.xml`.
/// The newer `.iwa` protobuf storage is not decoded; those files only give their preview.
public enum IWorkReader {
    public static func previewPDF(from archive: any ZipArchive) -> Data? {
        let names = (try? archive.entryNames()) ?? []
        for candidate in ["preview.pdf", "QuickLook/Preview.pdf"] {
            if let name = names.first(where: { $0.lowercased() == candidate.lowercased() }),
               let data = try? archive.read(name), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    /// Paragraph text of an `index.xml` document; empty when the package uses the newer storage.
    public static func markdown(from archive: any ZipArchive) -> String {
        guard let root = OfficeArchive.parseXML(archive, "index.xml") else { return "" }
        var blocks = MDBlocks()
        for p in root.descendants("p") {
            let text = p.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { blocks.add(OfficeMarkdown.escape(text)) }
        }
        let text = blocks.joined()
        return text.isEmpty ? "" : text + "\n"
    }
}
