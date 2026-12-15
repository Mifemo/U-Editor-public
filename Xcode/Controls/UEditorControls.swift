import AppIntents
import SwiftUI
import WidgetKit

/// Controls people can add to Control Center and the menu bar (macOS 26).
@main
struct UEditorControls: WidgetBundle {
    var body: some Widget {
        NewDocumentControl()
        TodaysNoteControl()
    }
}

struct NewDocumentControl: ControlWidget {
    static let kind = "com.mifemo.ueditor.controls.new-document"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: NewDocumentControlIntent()) {
                Label("New Document", systemImage: "doc.badge.plus")
            }
        }
        .displayName("New U-Editor Document")
        .description("Opens U-Editor with a new document.")
    }
}

struct TodaysNoteControl: ControlWidget {
    static let kind = "com.mifemo.ueditor.controls.todays-note"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: TodaysNoteControlIntent()) {
                Label("Today’s Note", systemImage: "calendar")
            }
        }
        .displayName("Today’s Note")
        .description("Opens today’s daily note in U-Editor.")
    }
}
