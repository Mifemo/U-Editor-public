import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// The window-wide status bar at the very bottom of the window (below the console/terminal panel).
///
/// It has a fixed height: an earlier version lived inside the editor column and contained plain `Divider`s, which
/// stretch vertically, so the bar grew and floated in the middle of the free space when the console was hidden.
struct EditorStatusBar: View {
    var cursor: EditorCursor
    var lineCount: Int
    var characterCount: Int
    var errors: Int
    var warnings: Int
    var diagnosticMessage: String?
    var lspStatus: String
    var languageName: String
    var indentation: String
    var fileFormat = TextFileFormat()
    /// False for untitled documents (they are saved as UTF-8 with LF).
    var canChangeFormat = false
    var onLineEnding: (TextFileFormat.LineEnding) -> Void = { _ in }
    var onConvertEncoding: (String.Encoding) -> Void = { _ in }
    var onReopenWithEncoding: (String.Encoding) -> Void = { _ in }
    var isSaved: Bool
    var hasDocument: Bool
    /// `git blame` of the caret line (empty outside repositories).
    var blame: String = ""
    /// Commit details of the caret line, shown in a popover when set and `showsBlameDetails`.
    var blameDetails: GitBlame.Details? = nil
    var showsBlameDetails = false
    /// Asks the owner to load the details and show the popover (nil hides the click action).
    var onShowBlameDetails: (() -> Void)? = nil
    /// Asks the owner to close the popover.
    var onHideBlameDetails: (() -> Void)? = nil
    /// Progress toward the document's word goal (front matter `goal:`), e.g. "350 / 1,000 words (35 %)".
    var goal: String? = nil
    var onGoToLine: () -> Void = {}
    var onShowProblems: () -> Void = {}
    /// Vim mode: the mode and what is pending (nil when Vim mode is off).
    var vim: VimStatus? = nil

    var body: some View {
        HStack(spacing: HIGMetrics.controlSpacing + 2) {
            if hasDocument, let vim {
                vimIndicator(vim)
                separator
            }
            if hasDocument {
                Button(action: onGoToLine) {
                    Text("Ln \(cursor.line + 1), Col \(cursor.column + 1)")
                        .monospacedDigit()
                }
                .buttonStyle(.plain)
                .help("Go to Line… (⌘L)")
                .accessibilityLabel("Line \(cursor.line + 1), Column \(cursor.column + 1)")
                .accessibilityHint("Opens Go to Line")

                if cursor.selectionLength > 0 {
                    separator
                    Text(cursor.selectedLineCount > 1
                         ? "\(cursor.selectionLength) selected (\(cursor.selectedLineCount) lines)"
                         : "\(cursor.selectionLength) selected")
                        .monospacedDigit()
                }
                separator
                Text("^[\(lineCount) line](inflect: true)")
                    .monospacedDigit()
                separator
                Text("^[\(characterCount) character](inflect: true)")
                    .monospacedDigit()
                if let goal {
                    separator
                    Label(goal, systemImage: "flag.checkered")
                        .monospacedDigit()
                        .help("Word goal from the front matter (goal: …)")
                }
            }

            if errors > 0 || warnings > 0 {
                separator
                Button(action: onShowProblems) {
                    HStack(spacing: 6) {
                        if errors > 0 {
                            Label("\(errors)", systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                        }
                        if warnings > 0 {
                            Label("\(warnings)", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .monospacedDigit()
                }
                .buttonStyle(.plain)
                .help("Go to the First Problem")
                .accessibilityLabel(Text("^[\(errors) error](inflect: true), ^[\(warnings) warning](inflect: true)"))
            }

            if let diagnosticMessage {
                separator
                Text(diagnosticMessage)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(diagnosticMessage)
            } else if !blame.isEmpty {
                separator
                Button { onShowBlameDetails?() } label: {
                    Label(blame, systemImage: "person.crop.circle")
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(.plain)
                .help("Last change of this line (git blame). Click for commit details")
                .accessibilityHint("Shows the commit details")
                .popover(isPresented: blameDetailsBinding, arrowEdge: .top) {
                    if let blameDetails { BlameDetailsView(details: blameDetails) }
                }
            }

            Spacer(minLength: HIGMetrics.controlSpacing)

            if !lspStatus.isEmpty {
                Text(lspStatus)
                    .lineLimit(1)
                separator
            }
            if hasDocument {
                Text(indentation)
                separator
                FileFormatMenus(format: fileFormat, isEnabled: canChangeFormat, onLineEnding: onLineEnding,
                                onConvert: onConvertEncoding, onReopen: onReopenWithEncoding)
                separator
                Text(languageName)
                if !isSaved {
                    separator
                    // Text, not just a colored dot (HIG: never rely on color alone).
                    Text("Edited")
                        .foregroundStyle(.primary)
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, HIGMetrics.barPadding)
        .frame(height: 22)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status Bar")
    }

    /// "NORMAL" with the pending keys, the recording state, the command line or the last message after it.
    private func vimIndicator(_ vim: VimStatus) -> some View {
        HStack(spacing: 6) {
            Text(vim.modeText)
                .font(.subheadline.monospaced().weight(.semibold))
                .foregroundStyle(.primary)
            if !vim.detailText.isEmpty {
                if vim.isError, vim.commandLine == nil, vim.pending.isEmpty {
                    Label(vim.detailText, systemImage: "exclamationmark.triangle")
                        .labelStyle(.titleAndIcon)
                } else {
                    Text(vim.detailText)
                        .monospaced()
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Vim \(vim.mode.label.lowercased()) mode")
        .accessibilityValue(vim.detailText)
        .help("Vim mode (Editor ▸ Vim Mode)")
    }

    private var blameDetailsBinding: Binding<Bool> {
        Binding(get: { showsBlameDetails && blameDetails != nil },
                set: { if !$0 { onHideBlameDetails?() } })
    }

    /// A short vertical separator with a fixed height (a plain `Divider` would stretch the bar).
    private var separator: some View {
        Divider()
            .frame(height: 12)
            .accessibilityHidden(true)
    }
}

#endif

/// The popover of the status bar's blame item: who changed the line, when, and the commit message.
struct BlameDetailsView: View {
    let details: GitBlame.Details

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(details.subject.isEmpty ? "(no message)" : details.subject)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(who)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !details.body.isEmpty {
                ScrollView {
                    Text(details.body)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 140)
            }
            HStack {
                Text(details.shortSha)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer()
                Button("Copy Hash") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(details.sha, forType: .string)
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 320, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var who: String {
        var text = details.author
        if !details.email.isEmpty { text += " <\(details.email)>" }
        if let date = details.date { text += " · " + GitBlame.relativeDate(date) }
        return text
    }
}
