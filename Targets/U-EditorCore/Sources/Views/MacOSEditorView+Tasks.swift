import SwiftUI
#if os(macOS)
import AppKit

/// Product ▸ Run Task…: the project's tasks (see `ProjectTasks`) in a palette; the chosen one runs in the console.
extension MacOSEditorView {
    var taskPaletteCommands: [PaletteCommand] {
        let root = effectiveWorkingDirectory()
        var commands = ProjectTasks.load(projectRoot: root).map { task in
            PaletteCommand(id: "task.\(task.id)", title: task.name, category: task.source,
                           shortcut: task.command.count > 40 ? String(task.command.prefix(40)) + "…" : task.command) {
                runTask(task)
            }
        }
        commands.append(PaletteCommand(id: "task.edit", title: "Edit Tasks File…", category: "U-Editor") {
            editTasksFile()
        })
        return commands
    }

    func runTask(_ task: ProjectTask) {
        guard !isRunning, !isBuilding else { NSSound.beep(); return }
        guard saveNamedDocuments() else { return }
        let root = effectiveWorkingDirectory()
        let directory = task.cwd.map { ($0 as NSString).isAbsolutePath ? $0 : (root as NSString).appendingPathComponent($0) } ?? root
        // With a dev container open, the task runs in it (`docker exec`) instead of on this Mac.
        let inContainer = docker.devContainerCommand(task.command, localDirectory: directory)
        let plan = RunPlan.shell(inContainer ?? task.command, in: directory,
                                 summary: "\(task.name): \(task.command)" + (inContainer == nil ? "" : " (in the dev container)"))
        isRunning = true
        prepareConsoleForProcess()
        consoleOutput.append("▶️ \(plan.summary)")
        launchProcess(command: plan.command, args: plan.arguments, cwd: plan.workingDirectory,
                      finishedLabel: task.name) { [self] in
            isRunning = false
        }
    }

    /// Opens `.ueditor/tasks.json`, creating it from a template first.
    func editTasksFile() {
        let path = (effectiveWorkingDirectory() as NSString).appendingPathComponent(ProjectTasks.fileName)
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                     withIntermediateDirectories: true)
            try? ProjectTasks.template.write(toFile: path, atomically: true, encoding: .utf8)
        }
        openPath(path)
    }
}
#endif
