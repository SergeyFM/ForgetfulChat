# Audio settings implementation handoff

Date: 2026-11-21

## Owned changes

- `docs/SPEC.md`, `docs/testing/acceptance.md`, `docs/testing/privacy.md`
- `Sources/ForgetfulChatApp/SettingsViews.swift`
- `Sources/ForgetfulChatApp/AudioSettingsView.swift`
- `Tests/ForgetfulChatTests/AudioSettingsTests.swift`
- `scripts/package_release.py`
- `docs/development/evidence/audio-20261121/settings/runtime-review.md`
- `docs/diagrams/architecture.diagram.json` and `architecture.svg`
- `docs/diagrams/data-model.diagram.json` and `data-model.svg`
- `docs/diagrams/main-window.diagram.json` and `main-window.svg`
- `docs/diagrams/settings-window.diagram.json` and `settings-window.svg`

The specification amendment preserves the §12 audit and canonical requirement
definitions. The diagram text reflects actual ownership: chat/image snapshots
remain separate from audio profile/text values; `AudioController` owns transient
audio and chat-keyed session selections; the shared memory budget accounts for
peaks. No engine support is inferred from another application's configuration.

## Checks actually run

- `git diff --check` — exit 0.
- `python3 scripts/check_docs.py` — exit 0. Reported 18 requirements, weight
  69, 85 acceptance cases, four full-label diagram pairs, local documentation
  links and measured usage views.
- Quick Look rendered `architecture.svg`, `data-model.svg`, `main-window.svg`
  and `settings-window.svg` to temporary previews; command exit 0. Visual
  review found labels contained within their cards and legible.

## Pending

- `AudioSettingsTests` and the focused core test wrapper — not run by this
  handoff; `/root/audio_core` owns the compiler/test slot.
- App build, release build, package inspection and runtime/UI checks — not run.
- Microphone permission, real-device behavior, no-audio-file observation and
  provider compatibility remain unverified acceptance work.

No credentials, user settings, audio, transcripts, or personal runtime paths
are included in this report.
