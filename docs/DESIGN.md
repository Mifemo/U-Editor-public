# U-Editor design rules

U-Editor follows Apple's [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines)
for macOS and the macOS 26 (Tahoe) Liquid Glass design. This page records how the guidelines are applied, so new UI
stays consistent. The code lives in `Targets/U-EditorCore/Sources/DesignSystem/`.

Sources: HIG pages *Designing for macOS, Windows, Toolbars, Sidebars, Split views, The menu bar, Keyboards,
Settings, Typography, Color, Dark Mode, Materials, SF Symbols, Buttons, Alerts, Sheets, Popovers, Search fields,
Progress indicators, Accessibility*; WWDC25 *Get to know the new design system* (356) and *Build a SwiftUI app with
the new design* (323); WWDC24 *Tailor macOS windows with SwiftUI* (10148); WWDC22 *Bring multiple windows to your
SwiftUI app* (10061).

## Platform

- macOS 26 or later, built with Xcode 26. Standard SwiftUI/AppKit components draw Liquid Glass themselves; the app
  adds glass only to custom floating controls.

## Windows

| Window | Structure |
|---|---|
| Editor (`WindowGroup`) | `NavigationSplitView` (sidebar + detail), `.inspector` for Preview / AI Chat, unified customizable toolbar (`.toolbar(id:)`, `.toolbarRole(.editor)`), title = document, subtitle = project, proxy icon via `representedURL`, edited dot via `isDocumentEdited` |
| Welcome (`Window`) | hidden title bar, fixed size, not restored, closes when something opens (Xcode's pattern) |
| Settings (`Settings`) | `TabView` of `Tab`s with SF Symbols, grouped `Form`s, last pane remembered, sized to content |
| Keyboard Shortcuts (`Window`) | searchable list generated from `AppShortcuts` |
| Help | `NavigationSplitView` with a searchable sidebar |

- Never draw custom window chrome; never put a Settings button in the toolbar.
- Every toolbar item has a menu equivalent; unavailable items are disabled, not hidden.
- Focus mode hides the toolbar and offers a visible way back (glass "Exit Focus Mode" button, ⌥⌘↩).

## Layout metrics (`HIGMetrics`)

| Token | Value | Use |
|---|---|---|
| `tightSpacing` | 4 | icon and label, badge |
| `controlSpacing` | 8 | related controls |
| `barPadding` | 12 | padding inside bars and around bezeled controls |
| `groupSpacing` | 20 | between groups, window margins |
| `minimumHitTarget` / `defaultHitTarget` | 20 / 28 | pointer targets |
| sidebar width | 180 / 240 / 420 | min / ideal / max |
| inspector width | 260 … 900 | min … max |

## Typography

Text styles only, never fixed point sizes (except the editor, console and terminal fonts people choose in Settings).

| Old size | Style |
|---|---|
| 26 | `.largeTitle` |
| 22 | `.title` |
| 17 | `.title2` |
| 15 | `.title3` |
| 13 bold | `.headline` |
| 13 | `.body` |
| 12 | `.callout` |
| 11 | `.subheadline` |
| 10 | `.caption` / `.footnote` (nothing smaller) |

Titles, buttons, menu items, section headers: Title Case. Toggles, descriptions, alert messages: sentence case.
Headers are never ALL CAPS. Use "…" (not "...") on commands that need more input.

## Color and materials

- Semantic colors only: `.primary/.secondary` styles, `.tint`, `.separator`, `.fill.quaternary`, `.selection`,
  `NSColor.textBackgroundColor`, `controlBackgroundColor`. System colors (`.red`, `.orange`, `.green`) for status.
- Never convey state by color alone: pair it with a symbol and text (errors, warnings, Git status, debugger state,
  unsaved documents, provider status).
- Bars use `.background(.bar)`; content (editor, preview, lists) is never glass.
- Liquid Glass: `.glassEffect` for floating palettes (`FloatingPalette`) and the completion list, `.buttonStyle(.glass)`
  for the Focus mode exit button. Reduce Transparency switches palettes to an opaque background.
- The app-wide appearance (Settings › Appearance) is applied through `NSApp.appearance`, so every window agrees.

## Controls

- Icon-only buttons are `IconButton` / `IconToggle`: a `Label` (VoiceOver reads it), `.labelStyle(.iconOnly)`, and a
  help tag that names the shortcut.
- Mutually exclusive choices are segmented `Picker`s (navigator, inspector, bottom area, layouts, modes); related
  buttons go in a `ControlGroup`.
- Empty states are `ContentUnavailableView` (with `.search(text:)` for searches) and say what to do next.
- Progress: `ProgressView().controlSize(.small)` in a fixed place (toolbar activity item), never `scaleEffect`.
- No `onTapGesture` as a button: use `Button` (or list selection), so keyboard and VoiceOver work.

## Alerts, sheets and palettes (`Alerts`, `FloatingPalette`)

- Alerts are sheets on the window when there is one; titles say what happened; buttons are specific verbs.
- A destructive button is red (`hasDestructiveAction` / `role: .destructive`) and never the default; Escape cancels.
- Don't fake results (the API key screen has no fake "Test Connection").
- Transient search UI (Open Quickly, Search Symbols, Command Palette, Go to Line) floats at the top of the window on
  glass: ↑/↓ choose, Return runs, Escape or a click outside closes.

## Menus and shortcuts (`EditorCommands`, `AppShortcuts`)

- Order: App, File, Edit, View, Format, Navigate, Editor, Product, Debug, Window, Help. Export is File ▸ Export As;
  Find, Spelling and Grammar, Substitutions, Transformations and Speech are standard Edit submenus.
- Show/Hide titles and checkmarks come from the focused window (`focusedSceneValue(\.editorCommandState)`).
- Standard shortcuts keep their macOS meaning (⌘B/I/U, ⌘W close tab, ⇧⌘W close window, ⇧⌘S Duplicate,
  ⌥⇧⌘S Save As, ⇧⌘P Page Setup, ⌘; spelling, ⌃⌘S sidebar, ⌃⌘I inspector, ⌥⌘T toolbar). IDE commands follow Xcode
  (⇧⌘O Open Quickly, ⌘. Stop, F6–F8 stepping, ⇧⌘A code actions). `AppShortcutsTests` fails on duplicates.

## Accessibility checklist

- Every control reachable with Full Keyboard Access; lists support arrow keys and type-select.
- Every icon-only control has a label; decorative images are `accessibilityHidden`; composite rows are combined.
- Selected states use `.isSelected`; hover-only actions also exist in context menus or as accessibility actions.
- Animations go through `Motion` (`Motion.animate`, `.animationIfAllowed`) and stop with Reduce Motion.
- Check Light/Dark, Increase Contrast, Reduce Transparency, Reduce Motion and VoiceOver before shipping UI.
