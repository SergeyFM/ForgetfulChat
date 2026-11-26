// TranscriptScrollObserver.swift — observes transcript-scoped wheel intent without intercepting native scrolling.
import AppKit
import SwiftUI

/// Small revision keys avoid copying long thought/answer strings into SwiftUI change tracking.
struct TranscriptRevision: Equatable {
    let id: UUID
    let terminal: Bool
    let thoughtBytes: Int
    let answerBytes: Int
    let parts: Int
}

/// Distinguishes reader scrolling from geometry changes caused by appended streaming output.
struct TranscriptScrollObserver: NSViewRepresentable {
    let onScroll: (TranscriptScrollEvent) -> Void

    /// Installs a passive monitor whose events must land inside the resolved transcript viewport.
    func makeNSView(context: Context) -> ScrollProbe {
        let view = ScrollProbe()
        view.onScroll = onScroll
        view.resolveTranscriptScrollView()
        view.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak view] event in
            if let view, view.window === event.window,
               view.receivesScrollEvent(event) {
                if let scroll = transcriptScrollEvent(event) { view.onScroll?(scroll) }
            }
            return event
        }
        return view
    }

    /// Keeps the monitor closure bound to the current view state without reinstalling it per token.
    func updateNSView(_ view: ScrollProbe, context: Context) {
        view.onScroll = onScroll
        view.resolveTranscriptScrollView()
    }

    /// Releases the local event monitor when this transcript leaves the visible hierarchy.
    static func dismantleNSView(_ view: ScrollProbe, coordinator: ()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
        view.monitor = nil
    }
}

/// An invisible, noninteractive coordinate probe behind the transcript.
final class ScrollProbe: NSView {
    var monitor: Any?
    var onScroll: ((TranscriptScrollEvent) -> Void)?
    private weak var transcriptScrollView: NSScrollView?
    private var didReportMissingScrollView = false

    /// Resolves this probe only to a native scroll viewport with the same window-space frame.
    func resolveTranscriptScrollView() {
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        let probeFrame = convert(bounds, to: nil)
        if let current = transcriptScrollView, current.window === window {
            current.verticalScrollElasticity = .none
            return
        }
        let candidates = descendantScrollViews(in: window.contentView)
        let matchedScroll = candidates.first { scroll in
            let viewport = scroll.contentView.convert(scroll.contentView.bounds, to: nil)
            return transcriptFramesMatch(probeFrame, viewport)
        } ?? candidates.first { scroll in
            transcriptFramesMatch(probeFrame, scroll.convert(scroll.bounds, to: nil))
        }
        transcriptScrollView = matchedScroll
        if let transcriptScrollView {
            transcriptScrollView.verticalScrollElasticity = .none
            didReportMissingScrollView = false
        }
        if transcriptScrollView == nil, !didReportMissingScrollView {
            didReportMissingScrollView = true
            assertionFailure("Transcript scroll observer could not resolve its hosted scroll view.")
            NSLog("ForgetfulChat: transcript scroll observer could not resolve its hosted scroll view")
        }
    }

    /// Accepts only wheel events whose window point is inside the resolved transcript viewport.
    func receivesScrollEvent(_ event: NSEvent) -> Bool {
        if transcriptScrollView?.window !== window { resolveTranscriptScrollView() }
        guard let scroll = transcriptScrollView,
              scroll.window === event.window else { return false }
        let viewport = scroll.contentView.convert(scroll.contentView.bounds, to: nil)
        return viewport.contains(event.locationInWindow)
    }

    /// Re-resolves the host when SwiftUI moves this probe between window hierarchies.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.resolveTranscriptScrollView() }
    }

    /// Lets all mouse targeting pass through to the native scroll view.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Converts AppKit wheel phases into the pure transcript-follow event contract.
private func transcriptScrollEvent(_ event: NSEvent) -> TranscriptScrollEvent? {
    let direction: TranscriptScrollEvent.Direction
    if event.scrollingDeltaY > 0 { direction = .up }
    else if event.scrollingDeltaY < 0 { direction = .down }
    else { direction = .none }

    if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
        return TranscriptScrollEvent(direction: direction, phase: .momentumEnded)
    }
    if !event.momentumPhase.isEmpty {
        return TranscriptScrollEvent(direction: direction, phase: .momentum)
    }
    if event.phase.contains(.began) || event.phase.contains(.changed) || event.phase.contains(.mayBegin) {
        return TranscriptScrollEvent(direction: direction, phase: .direct)
    }
    if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
        return TranscriptScrollEvent(direction: direction, phase: .directEnded)
    }
    return TranscriptScrollEvent(direction: direction, phase: .discrete)
}

/// Finds native scroll views so a missing observer attachment is a diagnosed failure, not a silent no-op.
private func descendantScrollViews(in root: NSView?) -> [NSScrollView] {
    guard let root else { return [] }
    var result: [NSScrollView] = []
    if let scroll = root as? NSScrollView { result.append(scroll) }
    for child in root.subviews { result.append(contentsOf: descendantScrollViews(in: child)) }
    return result
}

/// Matches window-space frames with a small allowance for AppKit point rounding.
private func transcriptFramesMatch(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
    let tolerance: CGFloat = 2
    return abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance &&
        abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
}
