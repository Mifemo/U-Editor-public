import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit
import SwiftTerm

/// One shell in a pseudo-terminal, emulated by SwiftTerm (VT100/xterm: colors, cursor movement, full-screen
/// programs such as vim, htop or less, mouse reporting).
@MainActor
final class TerminalSession: ObservableObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    @Published private(set) var title: String
    @Published private(set) var isRunning = true
    let view: LocalProcessTerminalView
    let workingDirectory: String?

    init(workingDirectory: String?, fontSize: Double) {
        self.workingDirectory = workingDirectory
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let shellName = (shell as NSString).lastPathComponent
        title = shellName
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 240))
        view.processDelegate = self
        view.optionAsMetaKey = false // ⌥ types special characters, as in Terminal.app's default
        applyAppearance(fontSize: fontSize)
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.append("TERM_PROGRAM=U-Editor")
        if let lang = ProcessInfo.processInfo.environment["LANG"] { environment.append("LANG=\(lang)") }
        else { environment.append("LANG=en_US.UTF-8") }
        // A login shell ("-zsh") reads the user's profile, as Terminal.app does.
        view.startProcess(executable: shell, args: [], environment: environment, execName: "-" + shellName,
                          currentDirectory: workingDirectory)
    }

    func applyAppearance(fontSize: Double) {
        view.font = NSFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
        view.nativeBackgroundColor = .textBackgroundColor
        view.nativeForegroundColor = .textColor
        view.caretColor = .controlAccentColor
    }

    /// Keeps `title` for the tab (Docker logs, a shell in a container) instead of the title the program sets.
    private(set) var hasPinnedTitle = false

    func pinTitle(_ title: String) {
        hasPinnedTitle = true
        self.title = title
    }

    /// Set when the tab runs a REPL (Send to REPL): the pack id of its language and how it takes input.
    var replLanguageId: String?
    var replLaunch: ReplLaunch?

    /// Types `text` into the shell (Run in Terminal).
    func send(_ text: String) {
        view.send(data: ArraySlice(Array(text.utf8)))
    }

    func terminate() {
        if isRunning { view.terminate() }
        isRunning = false
    }

    // MARK: LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        Task { @MainActor in if !title.isEmpty && !self.hasPinnedTitle { self.title = title } }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: SwiftTerm.TerminalView, exitCode: Int32?) {
        Task { @MainActor in self.isRunning = false }
    }
}

/// The terminal tabs of a window.
@MainActor
final class TerminalSessions: ObservableObject {
    @Published private(set) var sessions: [TerminalSession] = []
    @Published var selection: TerminalSession.ID?

    var selected: TerminalSession? { sessions.first { $0.id == selection } ?? sessions.first }

    @discardableResult
    func add(workingDirectory: String?, fontSize: Double) -> TerminalSession {
        let session = TerminalSession(workingDirectory: workingDirectory, fontSize: fontSize)
        sessions.append(session)
        selection = session.id
        return session
    }

    func close(_ id: TerminalSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].terminate()
        sessions.remove(at: index)
        if selection == id { selection = sessions.indices.contains(index) ? sessions[index].id : sessions.last?.id }
    }

    func closeAll() {
        for session in sessions { session.terminate() }
        sessions.removeAll()
        selection = nil
    }
}

/// The Terminal tab of the bottom area: a tab per shell (+ adds one, × or ⌘W-style close), the emulator below.
struct TerminalTabsView: View {
    @ObservedObject var sessions: TerminalSessions
    var workingDirectory: String?
    @AppStorage(SettingsKey.consoleFontSize) private var fontSize = 11.0

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            if let session = sessions.selected {
                TerminalSessionView(session: session)
                    .id(session.id)
            } else {
                ContentUnavailableView {
                    Label("No Terminal", systemImage: "apple.terminal")
                } actions: {
                    Button("New Terminal") { sessions.add(workingDirectory: workingDirectory, fontSize: fontSize) }
                }
            }
        }
        .onAppear {
            if sessions.sessions.isEmpty { sessions.add(workingDirectory: workingDirectory, fontSize: fontSize) }
        }
        .onChange(of: fontSize) { size in
            for session in sessions.sessions { session.applyAppearance(fontSize: size) }
        }
    }

    private var tabBar: some View {
        HStack(spacing: HIGMetrics.tightSpacing) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: HIGMetrics.tightSpacing) {
                    ForEach(sessions.sessions) { session in
                        TerminalTabButton(session: session, isSelected: session.id == sessions.selected?.id,
                                          select: { sessions.selection = session.id },
                                          close: { sessions.close(session.id) })
                    }
                }
            }
            IconButton("New Terminal", systemImage: "plus") {
                sessions.add(workingDirectory: workingDirectory, fontSize: fontSize)
            }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 3)
    }
}

private struct TerminalTabButton: View {
    @ObservedObject var session: TerminalSession
    let isSelected: Bool
    var select: () -> Void
    var close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: session.isRunning ? "apple.terminal" : "stop.circle")
                .accessibilityHidden(true)
            Text(session.title)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .help("Close Terminal")
            .accessibilityLabel("Close \(session.title)")
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(isSelected ? AnyShapeStyle(.selection.opacity(0.35)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .help(session.workingDirectory.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? session.title)
    }
}

/// Hosts the session's terminal view (kept alive by the session, so switching tabs keeps the shell's screen).
private struct TerminalSessionView: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        session.view.translatesAutoresizingMaskIntoConstraints = false
        session.view.removeFromSuperview()
        container.addSubview(session.view)
        NSLayoutConstraint.activate([
            session.view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            session.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            session.view.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            session.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        DispatchQueue.main.async { session.view.window?.makeFirstResponder(session.view) }
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif
