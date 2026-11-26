// SelectedTextActionTests.swift — regressions for explicit substring actions and persisted thought visibility.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies text handoffs preserve selection boundaries and offer only the requested actions.
@MainActor
struct SelectedTextActionTests {
    /// AppKit may not append Services or Writing Tools to the deliberately restricted menu.
    @Test func nativeMenuDisablesSystemInsertions() throws {
        let view = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        view.string = "Synthetic selected text"
        view.isEditable = false
        view.setSelectedRange(NSRange(location: 0, length: 9))
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let menu = try #require(view.menu(for: event))
        #expect(!menu.allowsContextMenuPlugIns)
        if #available(macOS 15.2, *) { #expect(!menu.automaticallyInsertsWritingToolsItems) }
        #expect(menu.items.map(\.title) == ["Copy", "Share", "Save as Text File", "Generate Image", "Search with Google"])
    }

    /// Transcript and composer menus have exactly the requested actions in a stable order.
    @Test func selectionMenusAreRestricted() {
        #expect(SelectedTextAction.available(editable: false).map(\.title) ==
                ["Copy", "Share", "Save as Text File", "Generate Image", "Search with Google"])
        #expect(SelectedTextAction.available(editable: true).map(\.title) ==
                ["Copy", "Cut", "Paste", "Share", "Save as Text File", "Generate Image", "Search with Google"])
        #expect(SelectedTextAction.available(editable: false, allowsDelete: true, allowsSpeak: true).map(\.title) ==
                ["Copy", "Delete", "Speak", "Share", "Save as Text File", "Generate Image", "Search with Google"])
    }

    /// UTF-16 native selections copy exact Unicode substrings and reject invalid or empty ranges.
    @Test func unicodeSelectionUsesNativeRanges() {
        let text = "Before 🦋 café after"
        let range = (text as NSString).range(of: "🦋 café")
        #expect(selectedText(in: text, range: range) == "🦋 café")
        #expect(selectedText(in: text, range: NSRange(location: 0, length: 0)) == nil)
        #expect(selectedText(in: text, range: NSRange(location: 999, length: 10)) == nil)
        #expect(selectedText(in: text, range: NSRange(location: 7, length: 1)) == nil)
        #expect(selectedText(in: text, range: NSRange(location: 8, length: 1)) == nil)
        #expect(selectedText(in: text, range: NSRange(location: NSNotFound, length: 1)) == nil)
        let decomposed = "cafe\u{301}"
        #expect(selectedText(in: decomposed, range: NSRange(location: 3, length: 1)) == nil)
        #expect(selectedText(in: decomposed, range: NSRange(location: 3, length: 2)) == "e\u{301}")
    }

    /// Google handoff treats query delimiters and Unicode as text rather than URL components.
    @Test func searchEncodesOnlySelectedText() throws {
        let selection = "butterfly & tree? café #1"
        let url = try #require(selectedTextSearchURL(selection))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "www.google.com")
        #expect(components.path == "/search")
        #expect(components.fragment == nil)
        #expect(components.queryItems == [URLQueryItem(name: "q", value: selection)])
        #expect(selectedTextSearchURL("") == nil)
    }

    /// Rendered Markdown remains literal selectable text without active links or fetched resources.
    @Test func markdownSelectionDoesNotActivateRemoteLinks() {
        let result = selectedMarkdownText("A **bold** [link](https://example.invalid) and `code`",
                                          font: .systemFont(ofSize: 14))
        #expect(result.string == "A bold link and code")
        var hasLink = false
        result.enumerateAttribute(.link, in: NSRange(location: 0, length: result.length)) { value, _, _ in
            hasLink = hasLink || value != nil
        }
        #expect(!hasLink)
    }

    /// Terminal thoughts remain visible by default, while the hiding preference and manual override are honored.
    @Test func thoughtsStayVisibleUnlessConfiguredOtherwise() {
        #expect(thoughtDisclosureShouldInitiallyExpand(state: .completed, hasThought: true))
        #expect(!thoughtDisclosureShouldInitiallyExpand(state: .completed, hasThought: true, hideByDefault: true))
        #expect(!thoughtDisclosureShouldAutoCollapse(state: .completed, hasManualOverride: false))
        #expect(thoughtDisclosureShouldAutoCollapse(state: .completed, hasManualOverride: false, hideByDefault: true))
    }
}
