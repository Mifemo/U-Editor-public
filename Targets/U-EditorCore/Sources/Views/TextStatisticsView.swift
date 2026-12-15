import SwiftUI
import MarkdownCore
#if os(macOS)
import AppKit

/// Editor ▸ Show Text Statistics (⌥⌘I): counts, reading time and readability of the document and of the selection
/// (ported from Xcode-Markdown's TextStatisticsPanel).
struct TextStatisticsView: View {
    let text: String
    var selection: String = ""
    var onClose: () -> Void

    @State private var scope = 0

    private var analyzed: String { scope == 1 && !selection.isEmpty ? selection : text }

    var body: some View {
        let stats = TextStatistics(text: analyzed)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "chart.bar.doc.horizontal")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Text Statistics")
                    .font(.title2.weight(.semibold))
                Spacer()
                if !selection.isEmpty {
                    Picker("", selection: $scope) {
                        Text("Document").tag(0)
                        Text("Selection").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                section("Counts")
                row("Words", "\(stats.wordCount)")
                row("Characters", "\(stats.characterCount)")
                row("Characters without spaces", "\(stats.characterCountNoSpaces)")
                row("Sentences", "\(stats.sentenceCount)")
                row("Paragraphs", "\(stats.paragraphCount)")
                row("Lines", "\(analyzed.isEmpty ? 0 : analyzed.split(separator: "\n", omittingEmptySubsequences: false).count)")

                section("Time")
                row("Reading time", stats.readingTimeFormatted)
                row("Speaking time", Self.minutes(Double(stats.wordCount) / 150))

                section("Readability")
                row("Flesch reading ease", String(format: "%.1f", stats.fleschReadingEase))
                row("Flesch–Kincaid grade", String(format: "%.1f", stats.fleschKincaidGradeLevel))
                row("Assessment", stats.readabilityDescription)
                row("Words per sentence", String(format: "%.1f", stats.averageWordsPerSentence))
                row("Characters per word", String(format: "%.1f", stats.averageCharactersPerWord))
            }

            HStack {
                Text("Reading time assumes 238 words per minute, speaking time 150.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { copySummary(stats) }
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder
    private func section(_ title: String) -> some View {
        GridRow {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 6)
                .gridCellColumns(2)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
            Text(value)
                .monospacedDigit()
                .fontWeight(.medium)
                .textSelection(.enabled)
        }
    }

    static func minutes(_ value: Double) -> String {
        let seconds = Int((value * 60).rounded())
        if seconds < 60 { return "\(seconds) s" }
        return "\(seconds / 60) min \(seconds % 60) s"
    }

    private func copySummary(_ stats: TextStatistics) {
        let summary = """
        Words: \(stats.wordCount)
        Characters: \(stats.characterCount)
        Sentences: \(stats.sentenceCount)
        Paragraphs: \(stats.paragraphCount)
        Reading time: \(stats.readingTimeFormatted)
        Flesch reading ease: \(String(format: "%.1f", stats.fleschReadingEase))
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
    }
}
#endif
