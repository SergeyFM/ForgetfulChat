// CompactImagePresentationTests.swift — native short-reply layout and RAM-only image dismissal regressions.
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Checks real native text geometry and explicit enlarged-image input handling without provider traffic or saves.
@Suite(.serialized)
@MainActor
struct CompactImagePresentationTests {
    /// Thought-separated Qwen answers may begin with blank lines; these must not create empty display rows.
    @Test func shortReplyKeepsThoughtAndAnswerAdjacentWithoutChangingRetainedText() throws {
        let answer = "\n\nHey! How's it going?"
        let thought = "I should greet the user briefly."
        let message = Message(id: UUID(), role: .assistant,
            parts: [.thought(thought), .answer(answer)], state: .completed)
        let host = hostedMessage(message)
        host.layoutSubtreeIfNeeded()
        let textViews = nativeTextViews(in: host)
        let thoughtView = try #require(textViews.first { $0.string == thought })
        let answerView = try #require(textViews.first { $0.string == "Hey! How's it going?" })
        let thoughtRect = thoughtView.convert(thoughtView.bounds, to: host)
        let answerRect = answerView.convert(answerView.bounds, to: host)
        let gap = abs(thoughtRect.midY - answerRect.midY) - (thoughtRect.height + answerRect.height) / 2
        #expect(thoughtRect.height <= 24)
        #expect(answerRect.height <= 24)
        #expect(gap >= 0 && gap <= 8)
        #expect(message.answerText == answer)
        #expect(message.thoughtText == thought)
        #expect(transcriptAnswerForDisplay("\n    indented code\n\nnext paragraph\n") ==
                "    indented code\n\nnext paragraph")
    }

    /// Enlarged image views respond only to the explicit close interactions and do not use the clipboard.
    @Test func enlargedImageDismissesOnClickEscapeAndAccessibilityPress() throws {
        let view = DismissibleImagePreviewView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        var dismissals = 0
        view.onDismiss = { dismissals += 1 }
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 400, y: 300),
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        view.mouseDown(with: click)
        #expect(dismissals == 1)
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        view.keyDown(with: escape)
        #expect(dismissals == 2)
        #expect(view.accessibilityPerformPress())
        #expect(dismissals == 3)
    }

    /// Hosts the actual production message view at a stable chat width with synthetic callback seams.
    private func hostedMessage(_ message: Message) -> NSHostingView<AnyView> {
        let actions = SelectedTextActions(copy: { _ in }, save: { _ in }, generateImage: { _ in })
        let bubble = MessageBubble(message: message, providers: [], imageProviders: [],
            thoughtDisclosure: ThoughtDisclosureStore(),
            appearance: .init(colorScheme: "light", uiSize: 13, messageFont: "system", messageFontSize: 15,
                codeFont: "system monospaced", codeFontSize: 13),
            isLatestAssistant: true, isBusy: false, onRetry: {}, onRegenerate: {},
            onRegenerateWithCurrentSettings: {}, onReviewSettings: {}, onSaveImage: { _ in },
            onSaveFile: { _, _, _, _ in }, onOpenURL: { _ in }, textActions: actions,
            onGenerateImage: { _ in }, canGenerateImage: true, onSpeakBlock: { _ in })
        let host = NSHostingView(rootView: AnyView(bubble.frame(width: 600)))
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 240)
        return host
    }

    /// Finds hosted native transcript text views without depending on private SwiftUI wrapper names.
    private func nativeTextViews(in view: NSView) -> [NSTextView] {
        let own = (view as? NSTextView).map { [$0] } ?? []
        return own + view.subviews.flatMap { nativeTextViews(in: $0) }
    }
}
