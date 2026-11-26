// TranscriptScrollModel.swift — committed-layout measurements and explicit transcript scroll intent.
import SwiftUI

/// Supplies the scroll viewport with the latest sentinel's bottom coordinate.
struct ChatScrollBottomPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude

    /// Keeps the sole latest-turn sentinel's current scroll-coordinate value.
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Reports committed row heights so asynchronous Markdown layout changes can follow the latest turn.
struct ChatScrollRowHeightPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGFloat] = [:]

    /// Merges independently measured transcript rows by their stable message identity.
    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newest in newest })
    }
}

/// Reports the scroll content's natural height, excluding its viewport proposal.
struct ChatScrollContentHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    /// Keeps the complete transcript stack's current measured height.
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Identifies the stable target used by Jump to Latest and automatic following.
enum ChatScrollAnchor {
    static let latest = "chat-latest"
    /// The transcript's existing top/bottom row padding, applied before the separate latest sentinel.
    static let verticalInset: CGFloat = 10
}

/// Describes one wheel-scroll phase without tying the state machine to AppKit event types.
enum TranscriptScrollPhase: Equatable {
    case direct
    case directEnded
    case momentum
    case momentumEnded
    case discrete
}

/// Describes the direction and phase of one user scroll event.
struct TranscriptScrollEvent: Equatable {
    enum Direction: Equatable {
        case up
        case down
        case none
    }

    let direction: Direction
    let phase: TranscriptScrollPhase
}

/// Stores the latest measured bottom position and rejects loose near-bottom estimates.
struct TranscriptScrollGeometry: Equatable {
    static let bottomTolerance: CGFloat = 1

    let bottomY: CGFloat
    let viewportHeight: CGFloat
    let contentHeight: CGFloat

    /// Treats non-scrollable content as already at its end and requires a tight edge match otherwise.
    var isAtBottom: Bool {
        guard viewportHeight.isFinite, contentHeight.isFinite, bottomY.isFinite else { return false }
        if contentHeight <= viewportHeight + Self.bottomTolerance { return true }
        return abs(bottomY - viewportHeight) <= Self.bottomTolerance
    }
}

/// Tracks explicit reader intent so streaming/layout changes cannot undo a manual pause.
struct TranscriptAutoFollowState: Equatable {
    private(set) var isFollowing = true
    private var seekingBottom = false
    private var awaitingScrollPositionUpdate = false
    private var awaitingUpScrollLayout = false

    /// Applies a user wheel event and returns whether its measured position permits following.
    mutating func observe(_ event: TranscriptScrollEvent, geometry: TranscriptScrollGeometry) -> Bool {
        switch event.phase {
        case .direct:
            switch event.direction {
            case .up:
                pause()
            case .down:
                seekingBottom = true
                if !awaitingUpScrollLayout, geometry.isAtBottom { resumeFollowing() }
            case .none:
                break
            }
        case .directEnded:
            if event.direction == .up { pause() }
            if event.direction == .down {
                seekingBottom = true
                if !awaitingUpScrollLayout, geometry.isAtBottom { resumeFollowing() }
                else { awaitingScrollPositionUpdate = true }
            }
        case .momentum:
            if event.direction == .up {
                pause()
            } else if seekingBottom, !awaitingUpScrollLayout, event.direction == .down, geometry.isAtBottom {
                resumeFollowing()
            }
        case .momentumEnded:
            if event.direction == .up {
                pause()
            } else if seekingBottom {
                if !awaitingUpScrollLayout, geometry.isAtBottom { resumeFollowing() }
                else { awaitingScrollPositionUpdate = true }
            }
        case .discrete:
            switch event.direction {
            case .up:
                pause()
            case .down:
                seekingBottom = true
                awaitingScrollPositionUpdate = true
                if !awaitingUpScrollLayout, geometry.isAtBottom { resumeFollowing() }
            case .none:
                break
            }
        }
        return isFollowing
    }

    /// Uses committed geometry only to finish a deliberate downward gesture or continue active following.
    mutating func observeGeometry(_ geometry: TranscriptScrollGeometry, isScrollPositionUpdate: Bool = false) -> Bool {
        guard isScrollPositionUpdate else { return isFollowing }
        awaitingUpScrollLayout = false
        if awaitingScrollPositionUpdate {
            awaitingScrollPositionUpdate = false
            if geometry.isAtBottom, seekingBottom { resumeFollowing() }
            else { seekingBottom = false }
            return isFollowing
        }
        guard geometry.isAtBottom else {
            return isFollowing
        }
        if isFollowing {
            return true
        }
        guard seekingBottom, isScrollPositionUpdate else { return false }
        resumeFollowing()
        return true
    }

    /// Resumes following after the user explicitly jumps to the latest turn.
    mutating func jumpToLatest() {
        resumeFollowing()
    }

    /// Suspends automatic scrolling and clears any in-progress attempt to return to the bottom.
    mutating func pause() {
        isFollowing = false
        seekingBottom = false
        awaitingScrollPositionUpdate = false
        awaitingUpScrollLayout = true
    }

    /// Resumes automatic following after an explicit intent reaches the latest content.
    private mutating func resumeFollowing() {
        isFollowing = true
        seekingBottom = false
        awaitingScrollPositionUpdate = false
        awaitingUpScrollLayout = false
    }
}
