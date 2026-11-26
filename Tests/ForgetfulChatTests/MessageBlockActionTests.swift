// MessageBlockActionTests.swift — native read-only block menu actions and exact in-chat gallery selection.
// These tests capture callbacks and never alter the real clipboard or contact providers.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Checks menu behavior independently of model output or the application's actual pasteboard owner.
@MainActor
struct MessageBlockActionTests {
    /// Without a selection, context actions target the full owning answer and Delete removes its owning turn.
    @Test func unselectedContextActionsUseOwningAnswer() throws {
        let view = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.isEditable = false
        view.string = "One rendered paragraph"
        let ownerText = "Full answer 🦋\n\nSecond paragraph"
        view.setSelectedRange(NSRange(location: 0, length: 0))
        var copies: [String] = []
        var saves: [String] = []
        var imagePrompts: [String] = []
        var spoken: [String] = []
        var deletions = 0
        view.textActions = SelectedTextActions(copy: { copies.append($0) }, save: { saves.append($0) },
            generateImage: { imagePrompts.append($0) }, onDelete: { deletions += 1 },
            speak: { spoken.append($0) }, speakContext: { spoken.append(ownerText) }, contextText: ownerText)
        var displayedMenu: NSMenu?
        view.contextMenuDisplay = { menu, _ in displayedMenu = menu }
        view.rightMouseDown(with: try contextClickEvent())
        let menu = try #require(displayedMenu)
        #expect(view.selectedRange().length == 0)
        #expect(menu.items.map(\.title) == ["Copy", "Delete", "Speak", "Share", "Save as Text File", "Generate Image", "Search with Google"])
        let copy = try #require(menu.items.first { $0.title == "Copy" })
        let delete = try #require(menu.items.first { $0.title == "Delete" })
        let allActionsEnabled = menu.items.map(\.isEnabled).allSatisfy { $0 }
        #expect(allActionsEnabled)
        invoke(copy)
        invoke(try #require(menu.items.first { $0.title == "Save as Text File" }))
        invoke(try #require(menu.items.first { $0.title == "Generate Image" }))
        invoke(try #require(menu.items.first { $0.title == "Speak" }))
        invoke(delete)
        #expect(copies == [ownerText])
        #expect(saves == [ownerText])
        #expect(imagePrompts == [ownerText])
        #expect(spoken == [ownerText])
        #expect(deletions == 1)
        #expect(view.selectedRange() == NSRange(location: 0, length: 0))
    }

    /// A new click outside a read-only output selection clears it while editable IME text keeps native selection state.
    @Test func outputSelectionClearsOutsideClickButComposerSelectionIsUntouched() {
        let output = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        output.isEditable = false
        output.string = "First selected line\nSecond line"
        output.setSelectedRange(NSRange(location: 0, length: 6))
        output.clearOutputSelectionIfClickIsOutside(at: NSPoint(x: 280, y: 80))
        #expect(output.selectedRange().length == 0)

        let composer = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        composer.isEditable = true
        composer.string = "First selected line"
        composer.setSelectedRange(NSRange(location: 0, length: 6))
        composer.clearOutputSelectionIfClickIsOutside(at: NSPoint(x: 280, y: 80))
        #expect(composer.selectedRange() == NSRange(location: 0, length: 6))
    }

    /// Selecting text in a paragraph keeps Speak and Save scoped to that exact Unicode substring.
    @Test func selectedContextActionsUseExactSelection() throws {
        let view = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.isEditable = false
        view.string = "Rendered paragraph 🦋 here"
        let ownerText = "Whole answer with another paragraph"
        let exactSelection = "🦋 here"
        var saves: [String] = []
        var spoken: [String] = []
        var wholeAnswerSpeechCount = 0
        view.textActions = SelectedTextActions(copy: { _ in }, save: { saves.append($0) },
            generateImage: { _ in }, speak: { spoken.append($0) },
            speakContext: { wholeAnswerSpeechCount += 1 }, contextText: ownerText)
        view.setSelectedRange((view.string as NSString).range(of: exactSelection))
        let menu = try contextMenu(for: view)
        invoke(try #require(menu.items.first { $0.title == "Save as Text File" }))
        invoke(try #require(menu.items.first { $0.title == "Speak" }))
        #expect(saves == [exactSelection])
        #expect(spoken == [exactSelection])
        #expect(wholeAnswerSpeechCount == 0)
    }

    /// An existing selection keeps substring Copy semantics; keyboard Copy does not silently copy an unselected block.
    @Test func selectedCopyAndKeyboardCopyKeepExactSelection() throws {
        let view = ActionTextView(frame: .zero)
        view.isEditable = false
        view.string = "Before 🦋 café after"
        var copies: [String] = []
        view.textActions = SelectedTextActions(copy: { copies.append($0) }, save: { _ in }, generateImage: { _ in })
        view.setSelectedRange((view.string as NSString).range(of: "🦋 café"))
        let menu = try contextMenu(for: view)
        invoke(try #require(menu.items.first { $0.title == "Copy" }))
        view.copy(nil)
        #expect(copies == ["🦋 café", "🦋 café"])
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.copy(nil)
        #expect(copies.count == 2)
    }

    /// Composer menus cannot expose Delete or unselected Copy even if a mistakenly shared action object contains a callback.
    @Test func editableMenusKeepComposerBoundaries() throws {
        let view = ActionTextView(frame: .zero)
        view.isEditable = true
        view.string = "Unselected composer text"
        var deletions = 0
        view.textActions = SelectedTextActions(copy: { _ in }, save: { _ in }, generateImage: { _ in }, onDelete: { deletions += 1 })
        view.setSelectedRange(NSRange(location: 0, length: 0))
        let menu = try contextMenu(for: view)
        #expect(!menu.items.contains { $0.title == "Delete" })
        #expect(menu.items.first { $0.title == "Copy" }?.isEnabled == false)
        #expect(deletions == 0)
        #expect(SelectedTextAction.available(editable: false, allowsDelete: false).contains(.delete) == false)
    }

    /// Gallery resolution follows message/part identity, including repeated equal image bytes, without decoding unrelated images.
    @Test func galleryUsesExactClickedMessageAndPartOrder() throws {
        let first = syntheticImage(1)
        let second = syntheticImage(2)
        let firstMessageID = UUID()
        let secondMessageID = UUID()
        let messages = [
            Message(id: firstMessageID, role: .assistant, parts: [.answer("Intro"), .image(first), .image(second)], state: .completed),
            Message(id: UUID(), role: .user, parts: [.answer("Another image")], state: .completed),
            Message(id: secondMessageID, role: .assistant, parts: [.image(first)], state: .completed)
        ]
        let gallery = try #require(chatImageGallery(messages, selectedMessageID: secondMessageID, selectedPartIndex: 0))
        #expect(gallery.images == [first, second, first])
        #expect(gallery.selectedIndex == 2)
        #expect(chatImageGallery(messages, selectedMessageID: firstMessageID, selectedPartIndex: 0) == nil)
        #expect(chatImageGallery(messages, selectedMessageID: UUID(), selectedPartIndex: 0) == nil)
        #expect(chatImageGallery([], selectedMessageID: firstMessageID, selectedPartIndex: 0) == nil)
    }

    /// Builds one synthetic native menu event without showing a context menu or touching the clipboard.
    private func contextMenu(for view: ActionTextView) throws -> NSMenu {
        try #require(view.menu(for: contextClickEvent()))
    }

    /// Creates a native right-click event for menu and no-selection routing tests.
    private func contextClickEvent() throws -> NSEvent {
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        return event
    }

    /// Delivers the menu's declared target/action directly so callback assertions need no application window.
    private func invoke(_ item: NSMenuItem) {
        guard let target = item.target as? NSObject, let action = item.action else { return }
        _ = target.perform(action, with: item)
    }

    /// Supplies distinct validated-part metadata without constructing decoded NSImages for the gallery-order test.
    private func syntheticImage(_ identifier: UInt8) -> ImagePart {
        ImagePart(data: Data([identifier]), mimeType: "image/png", fileExtension: "png", pixelWidth: 1, pixelHeight: 1)
    }
}
