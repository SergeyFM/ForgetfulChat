// TranscriptStreamingTests.swift — streamed answer stability and display-only whitespace cleanup regressions.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies completed transcript blocks stay formatted while only the growing suffix remains temporary.
struct TranscriptStreamingTests {
    /// Message identity remains part of the accessible whole-answer speaker and Delete controls.
    @Test func answerActionsUseStableMessageIdentifiers() {
        let messageID = UUID()
        #expect(answerSpeakerAccessibilityIdentifier(messageID) == "audio-speak-answer-\(messageID.uuidString)")
        #expect(deleteMessageAccessibilityIdentifier(messageID) == "delete-message-\(messageID.uuidString)")
    }

    /// A completed heading keeps its Markdown block while a following paragraph grows in one live row.
    @Test func completedBlocksRemainStableAsTailGrows() {
        var presentation = TranscriptMarkdownPresentation(source: "# Summary\n\nanswer", isTerminal: false)
        #expect(presentation.stableBlocks == [.heading(level: 1, text: "Summary")])
        #expect(presentation.liveText == "answer")
        let initialRevision = presentation.layoutRevision

        let grewTail = presentation.update(source: "# Summary\n\nanswer with more words", isTerminal: false)
        #expect(grewTail)
        #expect(presentation.stableBlocks == [.heading(level: 1, text: "Summary")])
        #expect(presentation.displayBlocks == [
            .heading(level: 1, text: "Summary"), .plainText("answer with more words")
        ])
        #expect(presentation.layoutRevision > initialRevision)
    }

    /// Partial inline delimiters stay in one tail row and become formatted only after the block is complete.
    @Test func partialInlineMarkdownDoesNotAlternateBlockKinds() {
        var presentation = TranscriptMarkdownPresentation(source: "Text with **unfinished", isTerminal: false)
        #expect(presentation.displayBlocks == [.plainText("Text with **unfinished")])
        let completedInlinePair = presentation.update(source: "Text with **unfinished**", isTerminal: false)
        #expect(completedInlinePair)
        #expect(presentation.displayBlocks == [.plainText("Text with **unfinished**")])
        let completedParagraph = presentation.update(source: "Text with **unfinished**\n\nnext", isTerminal: false)
        #expect(completedParagraph)
        #expect(presentation.stableBlocks == [.paragraph(text: "Text with **unfinished**")])
        #expect(presentation.liveText == "next")
    }

    /// Blank lines inside an unfinished fence stay in the live block until the matching close arrives.
    @Test func fencedCodeCommitsAtItsMatchingClose() {
        var presentation = TranscriptMarkdownPresentation(
            source: "```swift\nlet x = 1\n\nmore code", isTerminal: false)
        #expect(presentation.stableBlocks.isEmpty)
        #expect(presentation.liveText == "```swift\nlet x = 1\n\nmore code")

        let completedFence = presentation.update(source: "```swift\nlet x = 1\n\nmore code\n```\nanswer", isTerminal: false)
        #expect(completedFence)
        #expect(presentation.stableBlocks == [.codeFence(language: "swift", text: "let x = 1\n\nmore code\n")])
        #expect(presentation.liveText == "answer")
    }

    /// Terminal completion parses the remaining tail, while the visible cleanup leaves retained text unchanged.
    @Test func terminalAnswerFlushesTailAndOnlyTrimsDisplayWhitespace() {
        var presentation = TranscriptMarkdownPresentation(source: "Final answer  ", isTerminal: false)
        #expect(presentation.liveText == "Final answer")
        let finished = presentation.update(source: "Final answer  ", isTerminal: true)
        #expect(finished)
        #expect(presentation.stableBlocks == [.plainText("Final answer")])
        #expect(presentation.liveText.isEmpty)
        #expect(transcriptAnswerForDisplay("  indented\nline  \n\t") == "  indented\nline")
    }
}
