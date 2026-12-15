import SwiftUI
#if os(macOS)

/// A Spotlight-style panel that floats near the top of the window (Open Quickly, Command Palette, Go to Line).
///
/// HIG / WWDC25: transient navigation controls float above the content on Liquid Glass; content itself never uses
/// glass. With Reduce Transparency the panel is opaque. Escape or a click outside the panel closes it.
private struct FloatingPaletteModifier<Palette: View>: ViewModifier {
    @Binding var isPresented: Bool
    let width: CGFloat
    let palette: () -> Palette

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if isPresented {
                ZStack(alignment: .top) {
                    // Click-outside catcher; invisible to VoiceOver (Escape and the Cancel action close the panel).
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { isPresented = false }
                        .accessibilityHidden(true)

                    panel
                        .padding(.top, HIGMetrics.groupSpacing * 2)
                }
                .transition(.opacity)
            }
        }
        .animationIfAllowed(.easeOut(duration: 0.15), value: isPresented)
    }

    @ViewBuilder private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: HIGMetrics.floatingPanelRadius, style: .continuous)
        let body = palette()
            .frame(width: width)
            .clipShape(shape)
            .onExitCommand { isPresented = false }
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { isPresented = false }
        if reduceTransparency {
            body
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor)))
                .shadow(radius: 12, y: 4)
        } else {
            body.glassEffect(.regular, in: shape)
        }
    }
}

extension View {
    /// Shows `palette` as a floating glass panel at the top of this view while `isPresented` is true.
    func floatingPalette<Palette: View>(isPresented: Binding<Bool>, width: CGFloat = 560,
                                        @ViewBuilder palette: @escaping () -> Palette) -> some View {
        modifier(FloatingPaletteModifier(isPresented: isPresented, width: width, palette: palette))
    }
}
#endif
