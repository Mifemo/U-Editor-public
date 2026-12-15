import SwiftUI

/// Real PTY-backed terminal. Spawns the user's `$SHELL`, streams its
/// output, sends keystrokes back, and renders ANSI colors.
public struct TerminalView: View {
    @Environment(\.dynamicColors) var colors
    /// The console font size from Settings › Console (terminal text follows it).
    @AppStorage(SettingsKey.consoleFontSize) private var fontSize = 11.0
    @StateObject private var session: PTYSession
    @State private var inputText: String = ""
    @State private var startError: String?

    private let workingDirectory: String?

    public init(workingDirectory: String? = nil) {
        self.workingDirectory = workingDirectory
        _session = StateObject(wrappedValue: PTYSession(workingDirectory: workingDirectory))
    }

    public var body: some View {
        VStack(spacing: 0) {
            outputArea
            Divider()
            inputBar
        }
        .background(colors.backgroundColor)
        .onAppear { startIfNeeded() }
        .onDisappear { session.terminate() }
    }

    private var outputArea: some View {
        ScrollViewReader { proxy in
            ScrollView([.vertical], showsIndicators: true) {
                renderedOutput
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .id("terminal-tail")
            }
            .background(colors.backgroundColor)
            .onChange(of: session.output.count) {
                // Auto-scroll to bottom.
                proxy.scrollTo("terminal-tail", anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private var renderedOutput: some View {
        if let err = startError {
            Text("Failed to start terminal: \(err)")
                .font(.system(size: CGFloat(fontSize), design: .monospaced))
                .foregroundStyle(.red)
        } else if session.output.isEmpty {
            Text(session.isRunning ? "Starting shell…" : "Terminal stopped")
                .font(.system(size: CGFloat(fontSize), design: .monospaced))
                .foregroundStyle(.secondary)
        } else {
            // Strip control chars we don't render (cursor moves, etc.)
            // and parse SGR color codes into segments.
            let cleaned = sanitize(session.output)
            let segments = ANSIParser.parse(cleaned)
            renderSegments(segments)
        }
    }

    private func renderSegments(_ segments: [FormattedSegment]) -> Text {
        var result = Text("")
        for segment in segments {
            var t = Text(segment.text)
                .font(.system(size: CGFloat(fontSize), design: .monospaced))
            for attr in segment.attributes {
                t = attr.apply(to: t)
            }
            result = result + t
        }
        return result
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            Text(session.isRunning ? "$" : "•")
                .font(.system(size: CGFloat(fontSize), weight: .semibold, design: .monospaced))
                .foregroundStyle(session.isRunning ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.red))
                .accessibilityLabel(session.isRunning ? "Shell running" : "Shell exited")

            TextField(session.isRunning ? "Type a command…" : "Shell exited", text: $inputText)
                .font(.system(size: CGFloat(fontSize), design: .monospaced))
                .textFieldStyle(.plain)
                .disabled(!session.isRunning)
                .onSubmit { submitInput() }

            if session.isRunning {
                IconButton("Interrupt", systemImage: "stop.circle", shortcut: "⌃C") { session.interrupt() }
                IconButton("Clear Screen", systemImage: "trash") { session.clear() }
            } else {
                Button("Restart") { startIfNeeded() }
                    .buttonStyle(.borderless)
            }
        }
        .controlSize(.small)
        .padding(HIGMetrics.controlSpacing)
        .background(.bar)
    }

    private func submitInput() {
        guard session.isRunning else { return }
        session.write(inputText + "\n")
        inputText = ""
    }

    private func startIfNeeded() {
        guard !session.isRunning else { return }
        startError = nil
        do {
            let shell = UserDefaults.standard.string(forKey: SettingsKey.terminalShell) ?? ""
            // A shell chosen in Settings that was uninstalled since falls back to the login shell.
            let usable = !shell.isEmpty && FileManager.default.isExecutableFile(atPath: shell)
            try session.start(shellPath: usable ? shell : nil)
        } catch {
            startError = error.localizedDescription
        }
    }

    /// Drop control sequences the lightweight renderer can't display:
    /// cursor moves, screen clears, OSC/DEC sequences. ANSI SGR (colors)
    /// is intentionally preserved so the parser can render it.
    private func sanitize(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        var i = raw.startIndex
        while i < raw.endIndex {
            let c = raw[i]
            if c == "\u{1B}" {
                // ESC ... — pass through SGR (ends with 'm'), skip the rest.
                let rest = raw[i...]
                if let endIdx = findSequenceEnd(in: rest) {
                    let seq = rest[..<rest.index(after: endIdx)]
                    if seq.last == "m" {
                        out.append(contentsOf: seq)
                    }
                    // Otherwise: silently drop the sequence.
                    i = rest.index(after: endIdx)
                    continue
                } else {
                    // Malformed — drop and stop scanning.
                    break
                }
            } else if c == "\u{07}" {
                // BEL — ignore.
            } else if c == "\r" {
                // Carriage return without LF: keep as-is so prompts that
                // overwrite the line still show *something*.
                out.append(c)
            } else {
                out.append(c)
            }
            i = raw.index(after: i)
        }
        return out
    }

    private func findSequenceEnd(in s: Substring) -> Substring.Index? {
        // ESC [ ... <terminator>  where terminator is a letter @-~.
        // Also handle ESC ] ... BEL (OSC) and ESC ( / ESC = / ESC > (1-char).
        var idx = s.index(after: s.startIndex) // skip ESC
        guard idx < s.endIndex else { return nil }
        let second = s[idx]
        if second == "[" {
            idx = s.index(after: idx)
            while idx < s.endIndex {
                let ch = s[idx]
                if ch.isLetter || ch == "~" || ch == "@" {
                    return idx
                }
                idx = s.index(after: idx)
            }
            return nil
        } else if second == "]" {
            // OSC: terminate at BEL (0x07) or ESC \
            idx = s.index(after: idx)
            while idx < s.endIndex {
                if s[idx] == "\u{07}" { return idx }
                idx = s.index(after: idx)
            }
            return nil
        } else {
            // Single-char ESC sequence.
            return idx
        }
    }
}
