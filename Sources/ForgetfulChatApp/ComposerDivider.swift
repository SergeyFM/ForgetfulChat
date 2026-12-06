// ComposerDivider.swift — accessible in-memory composer resizing with explicit gesture-end preference persistence.
import AppKit
import SwiftUI

/// Bounds the preferred input height while leaving room for the header, actions and a readable transcript.
func composerHeightForViewport(_ preferred: Double, availableHeight: Double) -> Double {
    let safeHeight = availableHeight.isFinite ? availableHeight : 500
    let ceiling = min(600, max(54, safeHeight - 260))
    let safePreferred = preferred.isFinite ? preferred : 110
    return min(ceiling, max(54, safePreferred))
}

/// Lets pointer and accessibility users move the transcript/input boundary without persisting chat content.
@MainActor
struct ComposerDivider: View {
    @Binding var preferredHeight: Double
    let availableHeight: Double
    let onCommit: (Double) -> Void
    @State private var hovering = false

    /// Gives the neutral separator a broad native resize target and saves only after a completed drag or explicit adjustment.
    var body: some View {
        ComposerDividerSurface(
            preferredHeight: preferredHeight,
            availableHeight: availableHeight,
            onHeightChange: { preferredHeight = $0 },
            onCommit: onCommit
        )
            .frame(height: 20)
            .onHover { inside in
                guard inside != hovering else { return }
                hovering = inside
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            .onDisappear {
                if hovering { NSCursor.pop(); hovering = false }
            }
            .accessibilityElement()
            .accessibilityLabel("Resize message input")
            .accessibilityValue("\(Int(composerHeightForViewport(preferredHeight, availableHeight: availableHeight))) points")
            .accessibilityHint("Drag up to enlarge the input, or down to enlarge the conversation.")
            .accessibilityIdentifier("composer-divider")
            .accessibilityAdjustableAction { direction in
                let adjustment = direction == .increment ? 20.0 : -20.0
                preferredHeight = composerHeightForViewport(preferredHeight + adjustment, availableHeight: availableHeight)
                onCommit(preferredHeight)
            }
    }
}

/// Bridges the composer separator to AppKit so its cursor and drag behavior match native split-view dividers.
private struct ComposerDividerSurface: NSViewRepresentable {
    let preferredHeight: Double
    let availableHeight: Double
    let onHeightChange: (Double) -> Void
    let onCommit: (Double) -> Void

    /// Creates the transparent native view that owns the resize cursor and mouse tracking.
    func makeNSView(context: Context) -> NativeComposerDividerView {
        NativeComposerDividerView(preferredHeight: preferredHeight,
                                  availableHeight: availableHeight,
                                  onHeightChange: onHeightChange,
                                  onCommit: onCommit)
    }

    /// Refreshes the current height and callbacks without interrupting an active pointer drag.
    func updateNSView(_ view: NativeComposerDividerView, context: Context) {
        view.update(preferredHeight: preferredHeight,
                    availableHeight: availableHeight,
                    onHeightChange: onHeightChange,
                    onCommit: onCommit)
    }
}

/// Draws a neutral separator and applies bounded input-height changes from native mouse events.
final class NativeComposerDividerView: NSView {
    private var preferredHeight: Double
    private var availableHeight: Double
    private var onHeightChange: (Double) -> Void
    private var onCommit: (Double) -> Void
    private var dragStartHeight: Double?
    private var dragStartY: CGFloat?

    /// Initializes the separator with the current layout and its two height callbacks.
    init(preferredHeight: Double,
         availableHeight: Double,
         onHeightChange: @escaping (Double) -> Void,
         onCommit: @escaping (Double) -> Void) {
        self.preferredHeight = preferredHeight
        self.availableHeight = availableHeight
        self.onHeightChange = onHeightChange
        self.onCommit = onCommit
        super.init(frame: .zero)
    }

    /// This view is created programmatically and is never decoded from an archive.
    required init?(coder: NSCoder) { nil }

    /// Matches SwiftUI coordinates so dragging upward increases the composer height.
    override var isFlipped: Bool { true }

    /// Updates callbacks and constraints while leaving the initial drag baseline intact.
    func update(preferredHeight: Double,
                availableHeight: Double,
                onHeightChange: @escaping (Double) -> Void,
                onCommit: @escaping (Double) -> Void) {
        self.preferredHeight = preferredHeight
        self.availableHeight = availableHeight
        self.onHeightChange = onHeightChange
        self.onCommit = onCommit
        needsDisplay = true
    }

    /// Draws the same subdued system separator color used by native split views.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.separatorColor.setFill()
        NSBezierPath(rect: NSRect(x: bounds.minX, y: bounds.midY - 0.5, width: bounds.width, height: 1)).fill()
    }

    /// Advertises the standard vertical-resize cursor across the full hit target.
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    /// Captures the clamped height and pointer location when a resize begins.
    override func mouseDown(with event: NSEvent) {
        dragStartHeight = composerHeightForViewport(preferredHeight, availableHeight: availableHeight)
        dragStartY = event.locationInWindow.y
    }

    /// Adjusts the input height by the pointer movement and reapplies viewport bounds.
    override func mouseDragged(with event: NSEvent) {
        guard let dragStartHeight, let dragStartY else { return }
        // The divider moves during layout; window coordinates keep that movement out of the pointer delta.
        let currentY = event.locationInWindow.y
        let nextHeight = composerHeightForViewport(
            dragStartHeight + Double(currentY - dragStartY),
            availableHeight: availableHeight)
        preferredHeight = nextHeight
        onHeightChange(nextHeight)
    }

    /// Persists the final input height once and clears the active drag baseline.
    override func mouseUp(with event: NSEvent) {
        guard dragStartHeight != nil else { return }
        dragStartHeight = nil
        dragStartY = nil
        onCommit(preferredHeight)
    }
}
