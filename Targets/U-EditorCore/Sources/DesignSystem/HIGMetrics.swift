import SwiftUI

/// Layout values taken from Apple's Human Interface Guidelines for macOS (Layout, Accessibility, Sidebars,
/// Split Views). Use these instead of ad-hoc numbers so spacing stays consistent across the app.
/// See docs/DESIGN.md for the rules behind them.
enum HIGMetrics {
    /// Space between tightly related elements (icon and title, a control and its badge).
    static let tightSpacing: CGFloat = 4
    /// Space between related controls (HIG: about 8 pt).
    static let controlSpacing: CGFloat = 8
    /// Padding around bezeled elements and inside compact bars (HIG Accessibility: about 12 pt).
    static let barPadding: CGFloat = 12
    /// Space between groups of controls and window-edge margins (HIG Layout: about 20 pt).
    static let groupSpacing: CGFloat = 20

    /// Smallest pointer target for a control (HIG: 20×20 pt minimum, 28×28 pt default).
    static let minimumHitTarget: CGFloat = 20
    static let defaultHitTarget: CGFloat = 28

    /// Sidebar column widths: the divider never disappears and rows never truncate early.
    static let sidebarMinWidth: CGFloat = 180
    static let sidebarIdealWidth: CGFloat = 240
    static let sidebarMaxWidth: CGFloat = 420

    /// Inspector column widths (Preview / AI Chat).
    static let inspectorMinWidth: CGFloat = 260
    static let inspectorMaxWidth: CGFloat = 900

    /// Corner radius of floating panels (palettes); matches the Liquid Glass panel shape on macOS 26.
    static let floatingPanelRadius: CGFloat = 16

    /// Width of the Settings window panes.
    static let settingsWidth: CGFloat = 650
}
