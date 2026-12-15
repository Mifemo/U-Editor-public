import SwiftUI

/// One line of the build/run console. Producers write plain strings with a leading status glyph ("❌ Build
/// failed"); the console shows the glyph as an SF Symbol with a system color instead (HIG: prefer SF Symbols, and
/// never use color as the only signal).
struct ConsoleLine: Equatable {
    enum Kind: Equatable {
        case error, warning, success, info, progress, stopped, paused, breakpointSet, breakpointRemoved, removed,
             reloaded, step, plain
    }

    let kind: Kind
    let text: String

    /// Prefix glyphs used by the console producers, longest first so "⚠️" wins over "⚠".
    private static let prefixes: [(String, Kind)] = [
        ("❌", .error), ("⚠️", .warning), ("⚠", .warning), ("✅", .success), ("✓", .success),
        ("ℹ️", .info), ("ℹ", .info), ("🔨", .progress), ("▶️", .progress), ("▶", .progress),
        ("⏹️", .stopped), ("⏹", .stopped), ("■", .stopped), ("⏸", .paused), ("●", .breakpointSet),
        ("○", .breakpointRemoved), ("🗑", .removed), ("↻", .reloaded), ("→", .step),
    ]

    init(_ raw: String) {
        for (prefix, kind) in Self.prefixes where raw.hasPrefix(prefix) {
            self.kind = kind
            self.text = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return
        }
        // Compiler output without a glyph.
        if raw.contains(": error:") {
            kind = .error
        } else if raw.contains(": warning:") {
            kind = .warning
        } else {
            kind = .plain
        }
        text = raw
    }

    var systemImage: String? {
        switch kind {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle"
        case .progress: return "play.fill"
        case .stopped: return "stop.fill"
        case .paused: return "pause.fill"
        case .breakpointSet: return "circle.fill"
        case .breakpointRemoved: return "circle"
        case .removed: return "trash"
        case .reloaded: return "arrow.clockwise"
        case .step: return "arrow.right"
        case .plain: return nil
        }
    }

    var tint: Color {
        switch kind {
        case .error: return .red
        case .warning: return .orange
        case .success: return .green
        case .breakpointSet, .breakpointRemoved: return .blue
        default: return .secondary
        }
    }

    /// Spoken before the text so VoiceOver does not depend on the symbol's color.
    var accessibilityPrefix: String? {
        switch kind {
        case .error: return "Error"
        case .warning: return "Warning"
        case .success: return "Done"
        default: return nil
        }
    }
}

/// Renders a `ConsoleLine` in the console's monospaced font.
struct ConsoleLineView: View {
    let line: ConsoleLine
    let fontSize: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HIGMetrics.tightSpacing + 2) {
            if let symbol = line.systemImage {
                Image(systemName: symbol)
                    .foregroundStyle(line.tint)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(line.text)
                .foregroundStyle(line.kind == .error ? AnyShapeStyle(Color.red)
                                 : line.kind == .warning ? AnyShapeStyle(Color.orange) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                .textSelection(.enabled)
        }
        .font(.system(size: fontSize, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(line.accessibilityPrefix.map { "\($0): \(line.text)" } ?? line.text)
    }
}
