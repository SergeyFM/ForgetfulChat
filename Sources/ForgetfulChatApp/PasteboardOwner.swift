// PasteboardOwner.swift — ownership-aware access to the system pasteboard.
import AppKit
import Foundation
import SwiftUI

/// Minimal pasteboard seam so ownership and external-change behavior can be tested without AppKit state.
protocol PasteboardAccess: AnyObject {
    /// The pasteboard generation that changes whenever another writer replaces its contents.
    var changeCount: Int { get }

    /// Removes all pasteboard items.
    func clearContents()

    /// Writes a string value and reports whether AppKit accepted it.
    @discardableResult
    func setString(_ string: String) -> Bool
}

/// Thin adapter over NSPasteboard used by the production owner.
private final class SystemPasteboardAccess: PasteboardAccess {
    private let pasteboard: NSPasteboard

    /// Binds the adapter to the system pasteboard.
    init(pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

    /// Returns AppKit's current pasteboard generation.
    var changeCount: Int { pasteboard.changeCount }

    /// Clears the pasteboard's current contents.
    func clearContents() { pasteboard.clearContents() }

    /// Stores a string as the pasteboard's plain-text representation.
    func setString(_ string: String) -> Bool { pasteboard.setString(string, forType: .string) }
}

/// Records the exact pasteboard generation written by Copy and clears only that still-owned generation.
final class PasteboardOwner: @unchecked Sendable {
    /// The production owner shared by the app shell and transcript environment.
    static let shared = PasteboardOwner(access: SystemPasteboardAccess(pasteboard: .general))

    private let access: any PasteboardAccess
    private let lock = NSLock()
    private var ownedChangeCount: Int?

    /// Creates an owner around a pasteboard adapter; the default app instance uses the system pasteboard.
    init(access: any PasteboardAccess) { self.access = access }

    /// Explicitly copies the supplied text and remembers only the generation produced by that write.
    func copy(string: String) {
        lock.lock()
        defer { lock.unlock() }
        access.clearContents()
        guard access.setString(string) else {
            ownedChangeCount = nil
            return
        }
        ownedChangeCount = access.changeCount
    }

    /// Clears the pasteboard only when its current generation is the one this owner most recently wrote.
    func clearOwnedIfUnchanged() {
        lock.lock()
        defer { lock.unlock() }
        guard let ownedChangeCount, access.changeCount == ownedChangeCount else {
            self.ownedChangeCount = nil
            return
        }
        access.clearContents()
        self.ownedChangeCount = nil
    }
}

/// Supplies the app shell's owner to transcript Copy controls without global mutable UI state.
private struct PasteboardOwnerEnvironmentKey: EnvironmentKey {
    static let defaultValue = PasteboardOwner.shared
}

/// Exposes pasteboard ownership through SwiftUI's ordinary environment propagation.
extension EnvironmentValues {
    /// The owner used by explicit-copy controls in this app window.
    var pasteboardOwner: PasteboardOwner {
        get { self[PasteboardOwnerEnvironmentKey.self] }
        set { self[PasteboardOwnerEnvironmentKey.self] = newValue }
    }
}
