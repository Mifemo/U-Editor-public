import SwiftUI
#if os(macOS)
import AppKit

/// Navigator ▸ Dependencies, the Xcode scheme actions (Product ▸ Packages) and live reload of the HTML preview.
extension MacOSEditorView {
    var dependencyPanel: some View {
        DependencyPanelView(model: dependencyTools, xcode: xcodeSchemes, root: currentProjectPath,
                            onOpen: { openPath($0) },
                            onXcodeAction: { runXcodeScheme($0) })
    }

    /// Runs `xcodebuild build|test|clean` for the scheme chosen in the panel. The console shows the output and the
    /// compiler errors reach Navigator ▸ Issues like those of any other build.
    func runXcodeScheme(_ action: String) {
        guard !isBuilding, !isRunning else { return }
        guard let container = xcodeSchemes.container, !xcodeSchemes.selected.isEmpty else {
            showSidebarTab(.dependencies)
            showErrorAlert("No Xcode scheme", detail: "Choose a scheme in Navigator ▸ Dependencies first.")
            return
        }
        guard saveNamedDocuments() else { return }
        let directory = effectiveWorkingDirectory()
        let arguments = XcodeBridge.arguments(action: action, container: container, scheme: xcodeSchemes.selected)
        let commandLine = (["xcodebuild"] + arguments).map { XcodeBridge.shellQuoted($0) }.joined(separator: " ")
        let label = action == "test" ? "Test" : (action == "clean" ? "Clean" : "Build")
        if action == "test" { isRunning = true } else { isBuilding = true }
        prepareConsoleForProcess()
        consoleOutput.append("🔨 xcodebuild \(arguments.joined(separator: " "))")
        launchProcess(command: "/bin/zsh", args: ["-lc", commandLine], cwd: directory, finishedLabel: label) { [self] in
            isBuilding = false
            isRunning = false
        }
    }

    /// Product ▸ Packages (the `ueDependencyCommand` notification) and the command palette.
    func dependencyCommand(_ raw: String) {
        switch raw {
        case "show": showSidebarTab(.dependencies)
        case "check":
            showSidebarTab(.dependencies)
            dependencyTools.reload(root: currentProjectPath)
            dependencyTools.checkForUpdates()
        case "xcodeBuild": runXcodeScheme("build")
        case "xcodeTest": runXcodeScheme("test")
        case "xcodeClean": runXcodeScheme("clean")
        default: break
        }
    }

    var dependencyPaletteCommands: [PaletteCommand] {
        [
            PaletteCommand(id: "view.dependencies", title: "Show Dependencies", category: "View") { dependencyCommand("show") },
            PaletteCommand(id: "deps.check", title: "Check for Dependency Updates", category: "Packages") { dependencyCommand("check") },
            PaletteCommand(id: "xcode.build", title: "Build Xcode Scheme", category: "Packages") { dependencyCommand("xcodeBuild") },
            PaletteCommand(id: "xcode.test", title: "Test Xcode Scheme", category: "Packages") { dependencyCommand("xcodeTest") },
            PaletteCommand(id: "xcode.clean", title: "Clean Xcode Scheme", category: "Packages") { dependencyCommand("xcodeClean") },
        ]
    }
}
#endif
