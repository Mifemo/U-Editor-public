import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Animations that respect System Settings › Accessibility › Display › Reduce Motion (HIG Accessibility: replace
/// movement with a fade or no animation when people ask for less motion).
enum Motion {
    static var reduceMotion: Bool {
        #if os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return false
        #endif
    }

    /// `withAnimation` that skips the animation when Reduce Motion is on.
    @discardableResult
    static func animate<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
        if reduceMotion { return try body() }
        return try withAnimation(animation, body)
    }
}

private struct ReduceMotionAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// `.animation(_:value:)` that is switched off while Reduce Motion is on.
    func animationIfAllowed<Value: Equatable>(_ animation: Animation?, value: Value) -> some View {
        modifier(ReduceMotionAnimation(animation: animation, value: value))
    }
}
