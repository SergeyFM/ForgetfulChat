// ReliableHelp.swift — refresh-stable, nonactivating hover bubbles for native and SwiftUI controls.
// Tracking never consumes input, and help windows are transient, RAM-only UI with no restoration.
import AppKit
import SwiftUI

extension View {
    /// Attaches accessible help and an independent native tracker that survives SwiftUI timer refreshes and disabled controls.
    func reliableHelp(_ text: String) -> some View {
        accessibilityHint(text).background(HelpTrackingSurface(text: text))
    }
}

/// Bridges control-sized tracking into SwiftUI without replacing its button or changing event handling.
private struct HelpTrackingSurface: NSViewRepresentable {
    let text: String

    /// Creates a transparent view whose tracking area does not participate in hit testing.
    func makeNSView(context: Context) -> HelpTrackingView { HelpTrackingView(text: text) }

    /// Updates dynamic Pause/Resume descriptions without restarting an unchanged hover deadline.
    func updateNSView(_ view: HelpTrackingView, context: Context) { view.helpText = text }
}

/// Tracks the visible control rectangle even when the containing window is not key; clicks pass through unchanged.
final class HelpTrackingView: NSView {
    var helpText: String {
        didSet { if inside { ReliableHelp.shared.enter(self, text: helpText) } }
    }
    private var area: NSTrackingArea?
    private var inside = false

    /// Creates one control-owned tracking view without an accessibility element of its own.
    init(text: String) {
        helpText = text
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    /// This programmatic tracking view is never restored from an archive.
    required init?(coder: NSCoder) { nil }

    /// Leaves mouse clicks, scrolling and pointer interaction with the underlying control intact.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Uses an automatically resized visible rectangle rather than reinstalling tracking on every layout update.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard area == nil else { return }
        let next = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(next)
        area = next
    }

    /// Starts one bounded hover delay on entry.
    override func mouseEntered(with event: NSEvent) { inside = true; ReliableHelp.shared.enter(self, text: helpText) }

    /// Recovers a hover after clicks/menu dismissal without resetting the deadline on ordinary pointer motion.
    override func mouseMoved(with event: NSEvent) { inside = true; ReliableHelp.shared.enter(self, text: helpText) }

    /// Dismisses only this view's bubble when leaving its rectangle.
    override func mouseExited(with event: NSEvent) { inside = false; ReliableHelp.shared.leave(self) }

    /// Retires a detached tracker before a replaced/deleted control can leave a stale window behind.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { inside = false; ReliableHelp.shared.leave(self) }
        super.viewWillMove(toWindow: newWindow)
    }
}

/// A help-only panel cannot steal keyboard focus or become a new main application window.
private final class HelpPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Owns at most one delayed request and one transient bubble across the app's controls.
@MainActor
final class ReliableHelp {
    static let shared = ReliableHelp()
    private weak var owner: HelpTrackingView?
    private var text = ""
    private var pending: DispatchWorkItem?
    private var panel: HelpPanel?
    private var inputMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var menuIsTracking = false

    /// Dismisses on input, app deactivation and menu tracking without consuming those events; notification observers use the main queue.
    private init() {
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            self?.dismiss()
            return event
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuIsTracking = true
                self?.dismiss()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuIsTracking = false }
        })
    }

    /// Installs the same tracking on AppKit gallery controls, replacing their delayed system tooltip.
    static func install(on view: NSView, text: String) {
        view.toolTip = nil
        view.setAccessibilityHelp(text)
        let tracker = HelpTrackingView(text: text)
        tracker.frame = view.bounds
        tracker.autoresizingMask = [.width, .height]
        view.addSubview(tracker)
    }

    /// Keeps a stable deadline for an unchanged owner and refreshes dynamic help in place when already visible.
    func enter(_ view: HelpTrackingView, text nextText: String) {
        guard !menuIsTracking, !nextText.isEmpty, view.window?.isVisible == true else { return }
        if owner === view {
            if text != nextText { text = nextText; if panel?.isVisible == true { show() } }
            return
        }
        dismiss()
        owner = view
        text = nextText
        let request = DispatchWorkItem { [weak self, weak view] in
            guard let self, let view, self.owner === view else { return }
            self.pending = nil
            self.show()
        }
        pending = request
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: request)
    }

    /// Leaves another control's current bubble untouched when an old tracking exit arrives late.
    func leave(_ view: HelpTrackingView) { if owner === view { dismiss() } }

    /// Cancels delayed work and clears transient UI without retaining the description or target.
    func dismiss() {
        pending?.cancel()
        pending = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        owner = nil
        text = ""
    }

    /// Places a wrapped, screen-bounded bubble beside the pointer after rechecking visibility and pointer ownership.
    private func show() {
        guard let owner, let window = owner.window, window.isVisible else { dismiss(); return }
        let mouse = NSEvent.mouseLocation
        let local = owner.convert(window.convertPoint(fromScreen: mouse), from: nil)
        guard owner.visibleRect.contains(local) else { dismiss(); return }
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .labelColor
        label.preferredMaxLayoutWidth = 320
        label.setAccessibilityIdentifier("control-help-bubble")
        let measured = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 320, height: 500)) ?? NSSize(width: 200, height: 32)
        let size = NSSize(width: min(320, max(40, measured.width)) + 16, height: measured.height + 16)
        label.frame = NSRect(x: 8, y: 8, width: size.width - 16, height: size.height - 16)
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 6
        background.layer?.masksToBounds = true
        background.addSubview(label)
        let bubble = panel ?? HelpPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        bubble.title = "Control help"
        bubble.isRestorable = false
        bubble.isReleasedWhenClosed = false
        bubble.hidesOnDeactivate = true
        bubble.ignoresMouseEvents = true
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.hasShadow = true
        bubble.level = .popUpMenu
        bubble.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        bubble.contentView = background
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let x = min(max(screen.minX + 4, mouse.x + 10), screen.maxX - size.width - 4)
        var y = mouse.y - size.height - 18
        if y < screen.minY + 4 { y = min(screen.maxY - size.height - 4, mouse.y + 18) }
        bubble.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        bubble.orderFrontRegardless()
        panel = bubble
    }
}
