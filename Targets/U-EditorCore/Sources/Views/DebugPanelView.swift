import SwiftUI
#if os(macOS)

/// Bottom panel ▸ Debug: controls, call stack and variables of the paused program (Debug Adapter Protocol).
struct DebugPanelView: View {
    let controller: DebuggerController?
    let frames: [StackFrame]
    var isPaused: Bool
    /// Changes on every pause, so variables are reloaded even when the frame ids stay the same.
    var pauseCount = 0
    var onStart: () -> Void
    var onStop: () -> Void
    var onStep: (DebugStep) -> Void
    var onSelectFrame: (StackFrame) -> Void

    @State private var selectedFrameId: Int?
    @State private var scopes: [Scope] = []
    @State private var scopeError: String?
    /// What the adapter offers to break on, and which of it is switched on (see `ExceptionBreakpointSettings`).
    @State private var exceptionFilters: [DAPExceptionBreakpointFilter] = []
    @State private var enabledExceptionFilters: Set<String> = []
    @State private var adapterName = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                if controller == nil {
                    Button(action: onStart) { Label("Start Debugging", systemImage: "ladybug") }
                    Text("Click a line number to set a breakpoint.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ControlGroup {
                        if isPaused {
                            IconButton("Continue", systemImage: "play.fill", shortcut: AppShortcuts.continueDebugging.display) {
                                onStep(.continueRun)
                            }
                        } else {
                            IconButton("Pause", systemImage: "pause.fill") { onStep(.pause) }
                        }
                        IconButton("Step Over", systemImage: "arrow.turn.down.right", shortcut: AppShortcuts.stepOver.display) {
                            onStep(.over)
                        }
                        .disabled(!isPaused)
                        IconButton("Step Into", systemImage: "arrow.down.to.line", shortcut: AppShortcuts.stepInto.display) {
                            onStep(.into)
                        }
                        .disabled(!isPaused)
                        IconButton("Step Out", systemImage: "arrow.up.to.line", shortcut: AppShortcuts.stepOut.display) {
                            onStep(.out)
                        }
                        .disabled(!isPaused)
                    }
                    .fixedSize()
                    IconButton("Stop Debugging", systemImage: "stop.fill", action: onStop)
                    if !exceptionFilters.isEmpty {
                        Menu {
                            ForEach(exceptionFilters) { filter in
                                Toggle(filter.label, isOn: exceptionBinding(filter.filter))
                                    .help(filter.description ?? filter.label)
                            }
                        } label: {
                            Label("Exception Breakpoints", systemImage: "exclamationmark.octagon")
                                .labelStyle(.iconOnly)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Choose which exceptions pause the program")
                    }
                    // State as symbol and text, not color alone.
                    Label(isPaused ? "Paused" : "Running", systemImage: isPaused ? "pause.circle.fill" : "play.circle.fill")
                        .font(.callout)
                        .foregroundStyle(isPaused ? Color.orange : Color.green)
                }
                Spacer()
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, 5)
            .background(.bar)
            Divider()
            HSplitView {
                callStack.frame(minWidth: 180, idealWidth: 260)
                variables.frame(minWidth: 220)
                DebugWatchView(controller: controller, frameId: selectedFrameId, isPaused: isPaused,
                               pauseCount: pauseCount)
                    .frame(minWidth: 220, idealWidth: 280)
            }
        }
        .onChange(of: frames.map(\.id)) { ids in
            selectedFrameId = ids.first
        }
        .onAppear { selectedFrameId = frames.first?.id }
        .task(id: ScopeReload(frameId: selectedFrameId, pause: pauseCount, isPaused: isPaused)) { await loadScopes() }
        .task(id: controller.map { ObjectIdentifier($0) }) { await loadExceptionFilters() }
    }

    private func exceptionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { enabledExceptionFilters.contains(id) },
            set: { isOn in
                if isOn { enabledExceptionFilters.insert(id) } else { enabledExceptionFilters.remove(id) }
                applyExceptionFilters()
            }
        )
    }

    /// Remembers the enabled filters and, in a live session, sends them to the adapter.
    private func applyExceptionFilters() {
        let ids = exceptionFilters.map { $0.filter }.filter { enabledExceptionFilters.contains($0) }
        ExceptionBreakpointSettings.save(ids, adapter: adapterName)
        guard let controller else { return }
        Task { try? await controller.setExceptionBreakpoints(filterIDs: ids) }
    }

    private func loadExceptionFilters() async {
        exceptionFilters = []
        guard let controller else { return }
        // The adapter reports its filters once it has initialized, a moment after the session starts.
        for _ in 0..<60 {
            let filters = await controller.exceptionFilters()
            if !filters.isEmpty {
                let name = await controller.adapterName()
                adapterName = name
                enabledExceptionFilters = Set(ExceptionBreakpointSettings.effective(
                    available: filters, chosen: ExceptionBreakpointSettings.chosen(adapter: name)))
                exceptionFilters = filters
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
        }
    }

    /// What the variables depend on.
    private struct ScopeReload: Equatable {
        var frameId: Int?
        var pause: Int
        var isPaused: Bool
    }

    private var callStack: some View {
        List(frames, selection: $selectedFrameId) { frame in
            VStack(alignment: .leading, spacing: 1) {
                Text(frame.name).font(.callout.monospaced()).lineLimit(1)
                Text("\((frame.source?.path as NSString?)?.lastPathComponent ?? frame.source?.name ?? "?"):\(frame.line)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .tag(frame.id)
        }
        .listStyle(.inset)
        // Double-click or Return shows the frame's source (selecting a frame already loads its variables).
        .contextMenu(forSelectionType: Int.self) { _ in } primaryAction: { ids in
            if let id = ids.first, let frame = frames.first(where: { $0.id == id }) { onSelectFrame(frame) }
        }
        .overlay {
            if frames.isEmpty {
                ContentUnavailableView(controller == nil ? "Not Debugging" : "Running",
                                       systemImage: controller == nil ? "ladybug" : "play.circle",
                                       description: Text(controller == nil ? "Start debugging to see the call stack."
                                                         : "The call stack appears when the program pauses."))
            }
        }
    }

    private var variables: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if let scopeError {
                    Label(scopeError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                ForEach(scopes) { scope in
                    VariableTreeRow(controller: controller, name: scope.name, value: "", type: nil,
                                    reference: scope.variablesReference, depth: 0, startExpanded: !scope.expensive)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func loadScopes() async {
        scopeError = nil
        guard let controller, let frameId = selectedFrameId, isPaused else {
            scopes = []
            return
        }
        if let frame = frames.first(where: { $0.id == frameId }) { onSelectFrame(frame) }
        do {
            scopes = try await controller.scopes(frameId: frameId)
        } catch {
            scopes = []
            scopeError = error.localizedDescription
        }
    }
}

/// A variable (or scope) with its children loaded when expanded.
private struct VariableTreeRow: View {
    let controller: DebuggerController?
    let name: String
    let value: String
    let type: String?
    let reference: Int
    let depth: Int
    var startExpanded = false

    @State private var expanded = false
    @State private var children: [Variable] = []
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if reference > 0 {
                    Button(action: toggle) {
                        Label(expanded ? "Collapse" : "Expand", systemImage: expanded ? "chevron.down" : "chevron.right")
                            .labelStyle(.iconOnly)
                            .imageScale(.small)
                            .frame(width: 12)
                    }
                    .buttonStyle(.borderless)
                } else {
                    Spacer().frame(width: 12)
                }
                Text(name).font(.callout.monospaced()).fontWeight(depth == 0 ? .semibold : .regular)
                if !value.isEmpty {
                    Text("=").foregroundStyle(.secondary)
                    Text(value).font(.callout.monospaced()).foregroundStyle(.tint)
                        .lineLimit(1).textSelection(.enabled)
                }
                if let type, !type.isEmpty {
                    Text(type).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(depth) * 14)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: expanded ? "Collapse" : "Expand") { toggle() }
            if expanded {
                ForEach(children) { child in
                    VariableTreeRow(controller: controller, name: child.name, value: child.value, type: child.type,
                                    reference: child.variablesReference ?? 0, depth: depth + 1)
                }
            }
        }
        .onAppear { if startExpanded && !expanded { toggle() } }
    }

    private func toggle() {
        guard reference > 0 else { return }
        expanded.toggle()
        guard expanded, !loaded, let controller else { return }
        Task {
            let loadedChildren = (try? await controller.variables(variablesReference: reference)) ?? []
            await MainActor.run {
                children = loadedChildren
                loaded = true
            }
        }
    }
}
#endif
