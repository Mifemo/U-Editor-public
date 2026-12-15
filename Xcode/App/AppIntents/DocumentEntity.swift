import AppIntents
import UEditorKit

/// A recently opened document or project folder, offered as a parameter in Shortcuts.
struct DocumentEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Document")
    static let defaultQuery = DocumentQuery()

    /// The file's absolute path.
    let id: String

    var name: String { (id as NSString).lastPathComponent }
    var folder: String { ((id as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(folder)", image: .init(systemName: "doc.text"))
    }
}

struct DocumentQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [DocumentEntity] {
        identifiers.filter { FileManager.default.fileExists(atPath: $0) }.map(DocumentEntity.init(id:))
    }

    func suggestedEntities() async throws -> [DocumentEntity] {
        IntentBridge.recentDocuments.map(DocumentEntity.init(id:))
    }

    func entities(matching string: String) async throws -> [DocumentEntity] {
        IntentBridge.recentDocuments
            .filter { ($0 as NSString).lastPathComponent.localizedCaseInsensitiveContains(string) }
            .map(DocumentEntity.init(id:))
    }
}

/// A recently opened project folder.
struct ProjectEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Project")
    static let defaultQuery = ProjectQuery()

    let id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\((id as NSString).lastPathComponent)",
                              subtitle: "\((id as NSString).abbreviatingWithTildeInPath)",
                              image: .init(systemName: "folder"))
    }
}

struct ProjectQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ProjectEntity] {
        identifiers.filter { FileManager.default.fileExists(atPath: $0) }.map(ProjectEntity.init(id:))
    }

    func suggestedEntities() async throws -> [ProjectEntity] {
        IntentBridge.recentProjects.map(ProjectEntity.init(id:))
    }

    func entities(matching string: String) async throws -> [ProjectEntity] {
        IntentBridge.recentProjects
            .filter { ($0 as NSString).lastPathComponent.localizedCaseInsensitiveContains(string) }
            .map(ProjectEntity.init(id:))
    }
}
