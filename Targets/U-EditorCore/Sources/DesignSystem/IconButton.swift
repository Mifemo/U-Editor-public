import SwiftUI

/// An icon-only button built on `Label`, so VoiceOver reads its title, the toolbar's "Icon and Text" mode works, and
/// the tooltip names the command (HIG: give every icon-only control a label and a help tag).
struct IconButton: View {
    let title: String
    let systemImage: String
    /// Shown in the tooltip, e.g. "⌘S".
    var shortcut: String? = nil
    var role: ButtonRole? = nil
    let action: () -> Void

    init(_ title: String, systemImage: String, shortcut: String? = nil, role: ButtonRole? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help(helpText(title, shortcut))
    }
}

/// The on/off variant of `IconButton`: a button-style `Toggle`, so the system draws the "on" state and VoiceOver
/// reports it.
struct IconToggle: View {
    let title: String
    let systemImage: String
    var shortcut: String? = nil
    @Binding var isOn: Bool

    init(_ title: String, systemImage: String, shortcut: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(title, systemImage: systemImage)
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help(helpText(title, shortcut))
    }
}

/// "Save (⌘S)" or "Save".
func helpText(_ title: String, _ shortcut: String?) -> String {
    shortcut.map { "\(title) (\($0))" } ?? title
}
