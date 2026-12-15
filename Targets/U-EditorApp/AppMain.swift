import UEditorKit

/// Entry point of the SwiftPM-built app. The Xcode app target (project.yml) has its own copy of this file.
@main
enum AppMain {
    @MainActor
    static func main() {
        U_EditorApp.main()
    }
}
