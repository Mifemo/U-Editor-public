import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Build, run and stop actions and the process launching behind them.
extension MacOSEditorView {
    /// Runs the project build (swift build) and streams output to the console, parsing compiler errors.
    func buildProject() {
        guard !isBuilding, !isRunning else { return }
        // The build reads the files on disk: unsaved edits would be ignored.
        guard saveNamedDocuments() else { return }
        let workDir = effectiveWorkingDirectory()
        guard let plan = RunPlan.buildPlan(workingDirectory: workDir, activeFile: selectedFile,
                                           custom: RunConfigurationStore.commands(for: workDir).build) else {
            consoleOutput.append("❌ Nothing to build: no build system found. Set a command in Product ▸ Run Configuration…")
            return
        }
        isBuilding = true
        prepareConsoleForProcess()
        consoleOutput.append("🔨 \(plan.summary)")
        launchProcess(command: plan.command,
                      args: plan.arguments,
                      cwd: plan.workingDirectory,
                      finishedLabel: "Build") { [self] in
            isBuilding = false
        }
    }

    /// Builds if needed and runs the project, streaming output to the console.
    func runProject() {
        guard !isRunning, !isBuilding else { return }
        guard saveNamedDocuments() else { return }
        let workDir = effectiveWorkingDirectory()
        guard let plan = RunPlan.runPlan(workingDirectory: workDir, activeFile: selectedFile,
                                         custom: RunConfigurationStore.commands(for: workDir).run) else {
            consoleOutput.append("❌ Don't know how to run this file. Save it with a recognized extension or set a command in Product ▸ Run Configuration…")
            return
        }
        isRunning = true
        prepareConsoleForProcess()
        consoleOutput.append("▶️ \(plan.summary)")
        launchProcess(command: plan.command,
                      args: plan.arguments,
                      cwd: plan.workingDirectory,
                      finishedLabel: "Run") { [self] in
            isRunning = false
        }
    }

    /// Runs the project's tests (Product ▸ Test) and streams the output to the console. The command is the project's
    /// test runner or the `test` command of the active file's language pack (see `RunPlan.testPlan`).
    func testProject() {
        guard !isBuilding, !isRunning else { return }
        guard saveNamedDocuments() else { return }
        let workDir = effectiveWorkingDirectory()
        guard let plan = RunPlan.testPlan(workingDirectory: workDir, activeFile: selectedFile) else {
            showBottomPanel(.console)
            consoleOutput.append("❌ Nothing to test: no test command found for this project or language. Add one to the language pack or in Product ▸ Run Task…")
            return
        }
        isRunning = true
        prepareConsoleForProcess()
        consoleOutput.append("▶️ \(plan.summary)")
        launchProcess(command: plan.command,
                      args: plan.arguments,
                      cwd: plan.workingDirectory,
                      finishedLabel: "Test") { [self] in
            isRunning = false
        }
    }

    /// Shows the console and, if enabled in Settings, clears it before a build or run.
    func prepareConsoleForProcess() {
        if UserDefaults.standard.bool(forKey: SettingsKey.clearConsoleOnBuild) { consoleOutput.removeAll() }
        // What this process prints starts here (its problems are read from it when it ends).
        processOutputStart = consoleOutput.count
        buildIssues = []
        // The console only exists in Project mode; without it the output would be invisible.
        showBottomPanel(.console)
    }

    /// The directory to build/run in: the project folder, else the folder of the open file, else the home directory.
    func effectiveWorkingDirectory() -> String {
        if !currentProjectPath.isEmpty { return currentProjectPath }
        if let file = selectedFile {
            return URL(fileURLWithPath: file).deletingLastPathComponent().path
        }
        return FileManager.default.homeDirectoryForCurrentUser.path
    }

    /// Terminates the running build/run process.
    func stopBuild() {
        guard let runner = activeRunner else {
            isBuilding = false
            isRunning = false
            return
        }
        consoleOutput.append("⏹️ Stopping…")
        Task {
            await runner.terminate()
            await MainActor.run {
                // A new build or run may have started meanwhile: only reset the state of this one.
                guard self.activeRunner == nil || self.activeRunner === runner else { return }
                self.activeRunner = nil
                self.isBuilding = false
                self.isRunning = false
                self.consoleOutput.append("⏹️ Stopped")
            }
        }
    }

    /// Spawn a process, stream its output into the bottom console
    /// panel, and hold the runner in `activeRunner` so `stopBuild()`
    /// can terminate it.
    func launchProcess(command: String,
                               args: [String],
                               cwd: String,
                               finishedLabel: String,
                               onFinish: @escaping @MainActor () -> Void) {
        Task {
            let runner = ProcessRunner(workingDirectory: URL(fileURLWithPath: cwd))
            await MainActor.run { self.activeRunner = runner }

            await runner.onLine { line in
                Task { @MainActor in
                    consoleOutput.append(line.text)
                }
            }
            await runner.onExit { exitCode in
                Task { @MainActor in
                    // The exit of a process that was stopped and replaced must not reset the new run.
                    guard self.activeRunner == nil || self.activeRunner === runner else { return }
                    self.activeRunner = nil
                    if exitCode == 0 {
                        consoleOutput.append("✅ \(finishedLabel) completed")
                    } else {
                        consoleOutput.append("⚠️ \(finishedLabel) exited with code \(exitCode)")
                        // 127: the shell didn't find the program.
                        if exitCode == 127 {
                            consoleOutput.append("ℹ️ A program was not found. Settings ▸ Languages lists missing tools and how to install them.")
                        }
                    }
                    collectBuildIssues()
                    onFinish()
                }
            }

            do {
                // PATH and other variables of the user's shell setup (nvm, pyenv, …), as in a terminal.
                let environment = await ShellEnvironment.resolved()
                try await runner.launch(command: command, arguments: args, environment: environment)
            } catch {
                await MainActor.run {
                    self.activeRunner = nil
                    consoleOutput.append("❌ \(finishedLabel) failed: \(error.localizedDescription)")
                    onFinish()
                }
            }
        }
    }
}

#endif
