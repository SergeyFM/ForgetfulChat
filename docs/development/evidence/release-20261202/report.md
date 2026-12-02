# Release 0.2.6 — 2026-12-02

User-authorized normal release, following 0.2.6 UAT. Speak thoughts is now a global
saved Boolean, false for older files. Atomic saves precede application; failures
keep the old value, Settings drafts disable the checkbox, and saved/imported
changes synchronize into speech without persisting any conversation/audio.

Changed core: AppSettings Codable migration and SettingsStore atomic preference
write; app shell persistence/synchronization, controller global preference and
checkbox. Regression covers both states across new chats and repository reload,
plus missing-key migration. No QwenBuilder workflow used; no private settings read.

Full519 tests/75 isolated runs, release build, package and fresh-extract signature,
0755 modes, CLI template/validate,10 hashes and ZIP CRC pass (exit0). Initial
compile/build failures (exit1) from referencing a private saving flag are retained;
a read-only public saving-state accessor fixes the UI guard.

Native packaged GUI/trace passed (exit0): PID45030, bundle fm.sergey.ForgetfulChat,
version0.2.6, LaunchServices/executable hash match, active console account,
Accessibility/keyboard permissions available. Checkbox on/off round trip, Read
Replies, Pause/Resume/Stop, menus/hover, model-list edits, Cancel and normal Quit.
[GUI result](gui/run-20261202T061319Z-44995/run.json); [4162-row process trace](privacy/run-20261202T061242Z-44980-01/run.json).
One unchanged0600 settings file, zero new files/bytes/canary hits/staged audio;
no mic/clipboard use, one chat/two TTS requests, owned home/mock/tracer cleaned.

The first native run failed its byte-identity assertion because an older manually
constructed fixture acquired current default fields when the checkbox first saved.
The final harness canonicalizes that synthetic fixture with the bundled CLI before
launch; strict byte equality after the on/off round trip now passes. No comparison
was weakened. First artwork render failed actor isolation; the rendering entry
point now explicitly assumes the main actor. Failed logs remain preserved.

Current native chat/model captures refresh the guide's opening screenshots. README
uses an offline AppKit-rendered composition of the actual synthetic capture, with
arrows for speech, image generation and RAM-only chats, plus an explicit OS/provider
retention boundary. Artwork source is scripts/render-readme-feature.swift.
No generated UI or provider images are represented as actual app screenshots.
Unchanged STT selection remains outside this scoped native harness, as in the
prior follow-up. Physical mic/live-provider behavior, historical broad privacy,
UI/IME/minOS/Intel/quarantine and notarization gates are not newly claimed.
Normal versioned local release, ad-hoc signed; no remote publication.

Documentation consistency and whitespace checks pass; working-tree public audit
has no new findings. All17 review records match unchanged baseline synthetic
fixtures/sanitizer patterns (`audit-review.json`). Final exits: `checks.json`.
