# Transcript and selection follow-up handoff

Date: 2026-11-22. Host: macOS 26.7.1, arm64. The focused SwiftPM build
selected MacOSX26.5.sdk and targets macOS 14.0.

## Implemented

- `TranscriptViews.swift` now has one bottom-row whole-answer speaker per
  assistant message (`audio-speak-answer-<UUID>`) and a Delete action for every
  assistant and user message. Queued user messages retain their queue Delete
  callback. Answer Delete remains visible for empty and thought-only turns.
- `TranscriptMarkdownPresentation` in `TranscriptRenderModel.swift` parses only
  newly completed safe blocks, keeps one plain live tail, preserves completed
  block positions, and emits a per-message layout revision. Display trimming
  removes answer-edge newlines and trailing whitespace without changing the
  message text used for saves or context.
- `SelectedTextView.swift` routes no-selection context actions through the full
  owning answer, routes explicit selections through the exact selected text,
  and separates exact selected speech from whole-answer context speech. A local
  non-consuming event monitor clears stale output selection on clicks outside
  the selected glyphs; editable composer text bypasses that behavior.
- Attributed text updates preserve unchanged prefixes and restore/clamp native
  selections. `sizeThatFits` sizes the NSTextView frame at the proposed width
  and lets its text container track that width, avoiding a separate measurement
  width that disagrees with native wrapping.
- `TranscriptScrollModel.swift` was extracted and handed to the ChatDetail owner;
  that agent owns follow-up edits to it.

## Verification

- `swiftc -frontend -parse` over the modified app and test files: exit 0.
- `git diff --check` for the tracked modified transcript/selection files: exit 0.
- `sh scripts/test-core.sh --filter 'TranscriptStreamingTests|MessageBlockActionTests|SelectedTextActionTests|transcriptAutoFollowDecisionMatrix'`: exit 0; 18 tests in 4 suites passed. Full sanitized output and actual exit are in
  [focused-tests-final-rerun.log](focused-tests-final-rerun.log).
- After that focused run, selection clamping and the initial/zero-width proposal
  fallbacks were tightened in `SelectedTextView.swift`; `swiftc -frontend -parse` and
  `git diff --check` both exit 0 on that final source snapshot. A fresh
  SwiftPM compile remains gated until the runtime owner completes its work.
- Earlier failed compile checkpoints remain in this directory; the final
  successful run includes the app, test target, runtime bridge, and ChatDetail
  integration sources.

## Remaining validation

- Native packaged-GUI verification is still pending. Exercise a streaming
  paragraph followed by heading, table, and fenced code while checking stable
  wrapping, row height, answer-level speaker count, and Delete for thought-only
  output.
- Verify output selection clears when clicking a toolbar/button and another
  text block, while drag selection, right-click on selected text, and active
  composer IME composition remain native. Unit coverage checks exact action
  ownership, selection substring routing, the output-click clearing guard, and
  that editable text bypasses the clearing guard; it does not replace GUI/IME
  verification.
- The AppKit width and attributed-prefix fixes compiled on the current host but
  still need visual validation at narrow and resized transcript widths.
