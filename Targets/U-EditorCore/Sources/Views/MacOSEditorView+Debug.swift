import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Minimal debugger front end on top of `DebuggerController` (Debug Adapter Protocol): breakpoints per file, start/stop,
// continue and stepping. State changes and stack frames are written to the console; the editor jumps to the
// line where the program paused. How the program is launched comes from the language pack's `dap.launch` template and
// the project's `.u-editor/launch.json` / `.vscode/launch.json` (see `DebugLaunchPlanner`).
extension MacOSEditorView {
    /// DAP breakpoints are 1-based (the client announces `linesStartAt1`); the editor's cursor line is 0-based.
    /// Conditions, hit counts and log messages come from Edit Breakpoint….
    private func sourceBreakpoints(_ lines: Set<Int>, in path: String) -> [SourceBreakpoint] {
        let options = breakpointOptions[path] ?? [:]
        return lines.sorted().map { line in
            let option = options[line] ?? BreakpointOptions()
            return SourceBreakpoint(line: line, column: nil, condition: option.condition.nilIfEmpty,
                                    hitCondition: option.hitCondition.nilIfEmpty, logMessage: option.logMessage.nilIfEmpty)
        }
    }

    /// Debug ▸ Edit Breakpoint…: the condition, hit count and log message of the breakpoint on the caret line.
    func editBreakpoint() {
        guard let file = selectedFile else { return }
        let line = cursorLine + 1
        if !(breakpointLines[file] ?? []).contains(line) { toggleBreakpoint(line: line) }
        guard (breakpointLines[file] ?? []).contains(line) else { return }
        editingBreakpoint = BreakpointEditTarget(path: file, line: line,
                                                 options: breakpointOptions[file]?[line] ?? BreakpointOptions())
    }

    func saveBreakpointOptions(_ target: BreakpointEditTarget, _ options: BreakpointOptions) {
        var forFile = breakpointOptions[target.path] ?? [:]
        forFile[target.line] = options.isPlain ? nil : options
        breakpointOptions[target.path] = forFile
        if let controller = debugController {
            let breakpoints = sourceBreakpoints(breakpointLines[target.path] ?? [], in: target.path)
            Task { _ = try? await controller.setBreakpoints(fileURI: target.path, breakpoints: breakpoints) }
        }
    }

    /// The 0-based line where the program is paused, if it is in the open file.
    var executionLine: Int? {
        guard isDebugPaused, let frame = debugFrames.first, let path = frame.source?.path, path == selectedFile else {
            return nil
        }
        return max(0, frame.line - 1)
    }

    /// Adds or removes a breakpoint on `line` (1-based; default: the cursor line) of the open file and, while
    /// debugging, tells the adapter. Clicking a line number in the gutter calls this too.
    func toggleBreakpoint(line requestedLine: Int? = nil) {
        guard let file = selectedFile else {
            consoleOutput.append("❌ Save the file first: breakpoints belong to a file")
            return
        }
        let line = requestedLine ?? (cursorLine + 1)
        var lines = breakpointLines[file] ?? []
        if lines.remove(line) == nil {
            lines.insert(line)
            consoleOutput.append("● Breakpoint set at \((file as NSString).lastPathComponent):\(line)")
        } else {
            consoleOutput.append("○ Breakpoint removed at \((file as NSString).lastPathComponent):\(line)")
        }
        breakpointLines[file] = lines

        if let controller = debugController {
            let breakpoints = sourceBreakpoints(lines, in: file)
            Task { _ = try? await controller.setBreakpoints(fileURI: file, breakpoints: breakpoints) }
        }
    }

    /// Starts the debug adapter for the open file's language, launches the file the way the language pack and the
    /// project's launch.json say, and sends all breakpoints and the enabled exception filters once the adapter is ready.
    func startDebugging() {
        guard debugController == nil else {
            consoleOutput.append("A debug session is already running")
            return
        }
        guard let file = selectedFile, let language = editorLanguageId else {
            consoleOutput.append("❌ Open a saved source file to debug it")
            return
        }
        guard saveNamedDocuments() else { return }
        // The debug panel belongs to Project mode: switch now rather than in the middle of a pause.
        if !isProjectMode { switchMode(to: .project) }
        let controller = DebuggerController()
        debugController = controller
        let allBreakpoints = breakpointLines.mapValues { $0 }
        let requests = allBreakpoints.filter { !$0.value.isEmpty }.map { ($0.key, sourceBreakpoints($0.value, in: $0.key)) }
        // `${workspace}` is the project folder; a file opened on its own counts its folder as the project.
        let directory = (file as NSString).deletingLastPathComponent
        let workspace = currentProjectPath.isEmpty ? directory : currentProjectPath
        let variables = TaskVariables(file: file, workspace: workspace)
        let context = LaunchContext(variables: variables, lineNumber: cursorLine + 1)
        let configurations = LaunchConfigurationFile.load(workspace: workspace)
        let pack = LanguagePackStore.shared.pack(forPath: file) ?? LanguagePackStore.shared.pack(forLanguageId: language)

        Task {
            await controller.subscribeToStateChanges { state in
                Task { @MainActor in debugStateChanged(state, controller: controller) }
            }
            do {
                try await controller.initialize(language: language, configurations: configurations, variables: variables)
                guard let adapter = await controller.adapterInfo() else { throw DAPError.debuggerNotRunning }
                let launch = DebugLaunchPlanner.resolveLaunch(adapter: adapter, pack: pack, configurations: configurations,
                                                              context: context)
                // Breakpoints and exception filters are sent when the adapter says it is ready for them.
                let filters = await controller.exceptionFilters()
                let enabledFilters = ExceptionBreakpointSettings.effective(
                    available: filters, chosen: ExceptionBreakpointSettings.chosen(adapter: adapter.name))
                try await controller.start(launch) {
                    for (path, breakpoints) in requests {
                        _ = try await controller.setBreakpoints(fileURI: path, breakpoints: breakpoints)
                    }
                    if !filters.isEmpty {
                        try await controller.setExceptionBreakpoints(filterIDs: enabledFilters)
                    }
                }
            } catch {
                await MainActor.run {
                    consoleOutput.append("❌ Debugger: \(error.localizedDescription)")
                    debugController = nil
                }
                try? await controller.shutdown()
            }
        }
    }

    /// Ends the debug session and stops the adapter.
    func stopDebugging() {
        guard let controller = debugController else { return }
        debugController = nil
        isDebugPaused = false
        debugFrames = []
        Task {
            try? await controller.shutdown()
            await MainActor.run { consoleOutput.append("■ Debugging stopped") }
        }
    }

    /// Resumes (`continue`) or steps the paused thread.
    func debugStep(_ step: DebugStep) {
        guard let controller = debugController else {
            consoleOutput.append("No debug session is running")
            return
        }
        Task {
            do {
                switch step {
                case .continueRun:
                    try await controller.`continue`()
                case .pause:
                    // Before the first stop the controller knows no thread yet: ask the adapter.
                    var thread = await controller.getThreadId()
                    if thread == nil { thread = try await controller.threads().first?.id }
                    guard let thread else { return }
                    try await controller.pause(threadId: thread)
                case .over, .into, .out:
                    guard let thread = await controller.getThreadId() else { return }
                    switch step {
                    case .over: try await controller.next(threadId: thread)
                    case .into: try await controller.stepIn(threadId: thread)
                    default: try await controller.stepOut(threadId: thread)
                    }
                }
            } catch {
                await MainActor.run { consoleOutput.append("❌ Debugger: \(error.localizedDescription)") }
            }
        }
    }

    /// Reports state changes in the console; when the program pauses, prints the top frames and jumps to the line.
    @MainActor
    func debugStateChanged(_ state: DebuggerState, controller: DebuggerController) {
        // Late events of a session that was already stopped (or replaced) must not touch the current one.
        guard controller === debugController else { return }
        switch state {
        case .initializing: consoleOutput.append("Debugger starting…")
        case .initialized: consoleOutput.append("Debugger ready")
        case .running:
            consoleOutput.append("▶ Running")
            isDebugPaused = false
            debugFrames = []
        case .error(let message): consoleOutput.append("❌ Debugger: \(message)")
        case .idle: break
        case .stopped(let exitCode):
            consoleOutput.append("■ Program finished" + (exitCode.map { " (exit code \($0))" } ?? ""))
            debugController = nil
            isDebugPaused = false
            debugFrames = []
            Task { try? await controller.shutdown() }
        case .paused(let reason, let threadId):
            consoleOutput.append("⏸ Paused: \(reason)")
            isDebugPaused = true
            showBottomPanel(.debug)
            Task {
                guard let trace = try? await controller.stackTrace(threadId: threadId) else { return }
                await MainActor.run {
                    debugFrames = trace.stackFrames
                    // Frame ids can stay the same across steps: the panel reloads its variables on every pause.
                    debugPauseCount += 1
                    for frame in trace.stackFrames.prefix(5) {
                        let file = (frame.source?.path as NSString?)?.lastPathComponent ?? frame.source?.name ?? "?"
                        consoleOutput.append("   \(frame.name)  \(file):\(frame.line)")
                    }
                }
                if let top = trace.stackFrames.first, let path = top.source?.path {
                    if path != selectedFile {
                        await MainActor.run { pendingScrollLine = top.line - 1 }
                        await loadFileAsync(at: path)
                    } else {
                        await MainActor.run { scrollEditorToLine(top.line - 1) }
                    }
                }
            }
        }
    }
}

/// Stepping commands of the debugger menu.
enum DebugStep {
    case continueRun, pause, over, into, out
}

#endif
