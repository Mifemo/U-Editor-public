import UEditorKit

/// Entry point of the Xcode-built app bundle (the SwiftPM executable has the same file in Targets/U-EditorApp).
@main
enum AppMain {
    @MainActor
    static func main() {
        U_EditorApp.main()
    }
}
