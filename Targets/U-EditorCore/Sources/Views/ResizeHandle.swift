import SwiftUI
#if os(macOS)
import AppKit

/// A splitter between two panes: a hairline with a wider invisible grab area, the system resize pointer and an
/// adjustable accessibility action.
///
/// The size is computed from the value at the start of the drag plus the total translation, so a drag never
/// "accelerates" (adding the cumulative translation on every change did).
struct ResizeHandle: View {
    enum Orientation {
        /// A vertical line between left/right panes (drag horizontally).
        case vertical
        /// A horizontal line between top/bottom panes (drag vertically).
        case horizontal
    }

    let orientation: Orientation
    @Binding var size: Double
    let range: ClosedRange<Double>
    /// +1 when dragging right/down grows the pane, -1 when it shrinks it.
    var direction: Double = 1

    /// What VoiceOver calls the divider, e.g. "Console Height".
    var accessibilityTitle: String = "Divider"

    @State private var startSize: Double?

    var body: some View {
        // A plain 1 pt separator like the system split view divider (HIG Split views); the grab area is wider.
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: orientation == .vertical ? 1 : nil, height: orientation == .horizontal ? 1 : nil)
            .frame(width: orientation == .vertical ? 7 : nil, height: orientation == .horizontal ? 7 : nil)
            .frame(maxWidth: orientation == .horizontal ? .infinity : nil, maxHeight: orientation == .vertical ? .infinity : nil)
            .contentShape(Rectangle())
            .pointerStyle(orientation == .vertical ? .columnResize : .rowResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = startSize ?? size
                        if startSize == nil { startSize = size }
                        let delta = orientation == .vertical ? value.translation.width : value.translation.height
                        size = clamped(start + direction * Double(delta))
                    }
                    .onEnded { _ in startSize = nil }
            )
            .padding(orientation == .vertical ? .horizontal : .vertical, -3)
            .zIndex(1)
            // Keyboard and VoiceOver users resize with the adjustable action (increment / decrement).
            .accessibilityElement()
            .accessibilityLabel(accessibilityTitle)
            .accessibilityValue("\(Int(size)) points")
            .accessibilityAdjustableAction { adjustment in
                switch adjustment {
                case .increment: size = clamped(size + 20)
                case .decrement: size = clamped(size - 20)
                @unknown default: break
                }
            }
    }

    private func clamped(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

#endif
