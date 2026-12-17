// RequestedControlsTests.swift — synthetic checks for composer recall, gallery Save and provider copy names.
import AppKit
import Testing
@testable import ForgetfulChatApp
@testable import ForgetfulChat

/// Exercises native controls without networking, disk saves or clipboard changes.
@MainActor
struct RequestedControlsTests {
    /// Up recalls prompts in reverse order and Down past the latest clears the composer.
    @Test func promptRecallReturnsToEmpty() throws {
        let view = ActionTextView()
        view.isEditable = true
        view.promptHistory = ["First prompt", "Second prompt"]
        for (code, expected) in [(126, "Second prompt"), (126, "First prompt"), (125, "Second prompt"), (125, "")] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
            view.keyDown(with: event)
            #expect(view.string == expected)
        }
    }

    /// Native arrows preserve typed text. End stays on the current line, including UTF-16 and empty lines.
    @Test func arrowsPreserveDraftAndEndMovesWithinLine() throws {
        let view = ActionTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 150))
        view.isEditable = true
        view.promptHistory = ["Previous prompt"]
        view.string = "Unfinished 🦋 draft"
        for (code, expected) in [(126, "Unfinished 🦋 draft"), (125, "Unfinished 🦋 draft")] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
            view.keyDown(with: event)
            #expect(view.string == expected)
        }
        let first = "Unfinished 🦋 draft"
        view.string = first + "\n\nLast"
        let end = first.utf16.count
        for (code, start, location) in [(115, 3, 0), (119, 3, end), (119, end+1, end+1), (119, end+2, end+6)] {
            view.setSelectedRange(NSRange(location: start, length: 0))
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
            view.keyDown(with: event)
            #expect(view.selectedRange().location == location)
        }
        view.setSelectedRange(NSRange(location: 3, length: 0))
        let shiftEnd = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 119))
        view.keyDown(with: shiftEnd)
        #expect(view.selectedRange() == NSRange(location: 3, length: end-3))
    }

    /// Editing a recalled entry ends browsing even if the user later restores its previous characters.
    @Test func editingRecalledTextExitsHistory() throws {
        let view = ActionTextView()
        view.isEditable = true
        view.promptHistory = ["Older", "Latest"]
        let up = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 126))
        view.keyDown(with: up)
        #expect(view.string == "Latest")
        view.string = "Latest edit"
        view.didChangeText()
        view.keyDown(with: up)
        #expect(view.string == "Latest edit")
        view.string = "Latest"
        view.keyDown(with: up)
        #expect(view.string == "Latest")
    }

    /// Disabling history preserves the draft and the preference survives encoding and legacy loads.
    @Test func historyPreferenceDisablesRecallAndRoundTrips() throws {
        let view = ActionTextView()
        view.isEditable = true
        view.promptHistoryEnabled = false
        view.promptHistory = ["Previous prompt"]
        view.string = "Current draft"
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 126))
        view.keyDown(with: event)
        #expect(view.string == "Current draft")
        var settings = AppSettings.initial
        settings.promptHistoryEnabled = false
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).promptHistoryEnabled == false)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "promptHistoryEnabled")
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: legacy)).promptHistoryEnabled)
        let store = SettingsStore(repository: ControlsRepository(), initialSettings: .initial)
        store.beginDraft()
        store.updateDraft { $0.promptHistoryEnabled = false }
        #expect(store.current.promptHistoryEnabled)
        store.cancelDraft()
        #expect(store.draftSettings.promptHistoryEnabled)
    }

    /// Numbered names skip occupied suffixes while preserving the source name.
    @Test func copyNamesSkipExistingProfiles() {
        #expect(providerCopyName("Provider", existing: ["Provider", "Provider_copy1", "Provider_copy2"]) == "Provider_copy3")
    }

    /// Deleting the default image profile clears its reference so the remaining draft stays valid.
    @Test func deletingImageDefaultClearsReference() {
        let settings = LocalProviderPresets.settings
        let store = SettingsStore(repository: ControlsRepository(), initialSettings: settings)
        store.beginDraft()
        store.removeImageProvider(id: LocalProviderPresets.zImageID)
        #expect(store.draftSettings.defaultImageProviderID == nil)
        #expect(ConfigValidator.validateSettings(store.draftSettings).isEmpty)
    }

    /// The enlarged image's context Save dispatches the callback without dismissing the image.
    @Test func galleryContextSaveDispatches() throws {
        let view = DismissibleImagePreviewView()
        var saves = 0
        var dismissals = 0
        view.onSave = { saves += 1 }
        view.onDismiss = { dismissals += 1 }
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try #require(view.menu(for: event))
        let item = try #require(menu.items.first)
        #expect(item.title == "Save Image…")
        #expect(view.tryToPerform(try #require(item.action), with: item))
        #expect(saves == 1)
        #expect(dismissals == 0)
    }
}

/// Stateless repository for draft-only checks; never accesses host settings.
private struct ControlsRepository: ConfigRepository {
    /// Supplies an absent configuration without disk access.
    func load() -> ConfigLoadState { .absent }
    /// Accepts synthetic saves without persistence.
    func save(_ settings: AppSettings) async throws {}
    /// Provides the repository compatibility operation without persistence.
    func resetToDefaults() async throws {}
    /// Owns no temporary files.
    func cleanStaleTempFiles() {}
}
