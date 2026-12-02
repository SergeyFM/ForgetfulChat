# Speech and thinking controls — 2026-11-28

Direct Codex implementation authorized by the user after the AGENTS.md applicability
clarification. Candidate **0.2.5-uat.20261128.1**, macOS **26.7.1 (25G241)** arm64,
Swift 6.4 with the project-selected macOS 26.5 SDK. Earlier accepted 0.2.4 and
its approval audit remain intact. No private settings were read or changed.

## Implemented behavior

- Reading and Voice Mode expose chat Pause/Resume/Stop; Voice Mode's current
  reply also receives the existing message-local controls. Settings keeps controls
  available without retargeting active audio. Pause preserves decoder position,
  gates future playback and retains the existing paused-watchdog policy.
- Voice Mode microphone Mute cancels/discards active capture or pending STT and
  prevents further capture until Unmute. It leaves admitted chat turns and speaker
  output alone. Pause and mute are independent; Stop resets both and releases
  budgets. Mute is not persisted.
- STT `voiceSilenceSeconds` is validated 0.5–10, default 2 seconds including legacy
  profiles, replacing 0.9 seconds. Native capture copies the selected delay into
  its sample buffer. Fresh speech resets silence; Finish and the hard 120-second
  cap retain precedence. Sample-based tests cover 2 and 4 seconds; the existing
  0.9-second boundary test now explicitly selects that nondefault delay.
- Temperature defaults to 1, including blank/legacy provider values; model fields
  inherit or override it. Existing extra JSON precedence and explicit omission
  remain available for incompatible providers.
- One thinking declaration supplies supported levels and a default. Conservative
  automatic family recognition can be overridden per provider/model. Effort
  writes `reasoning_effort` (Off -> `none`); binary formats write an
  `enable_thinking` boolean inside template kwargs or at top level. Unsupported
  Off is absent. Selected values override conflicting supported raw keys, while
  unrelated template fields survive. Default leaves raw provider behavior alone.
- The bottom-right Thinking picker saves a provider/model default immediately.
  Active/queued request inputs remain captured. Saves validate/serialize with other
  writes, reject an open Settings draft, preserve concurrent unrelated draft edits
  if Settings opens during the write, and retain the prior default on failure.
- Icon-help source review covered sidebar/chat actions, transcript/queued/message/
  code/image actions, audio controls, provider/model/header editors and native
  gallery controls. Missing remove-model/header, thought disclosure and image
  preview help was added. New audio controls have dynamic accessible names/help.
- SPEC, provider/configuration docs, acceptance follow-up, all four diagram pairs,
  approval archive and the user guide describe these changes. Two new synthetic
  screenshots were added; every pre-existing PNG matches its prior hash.

Automatic recognition is compatibility metadata, not a live server capability
probe. Unknown models require explicit format/levels; a server can reject or lock
parameters. Thought generation remains separate from thought display and voicing.

## Verification and package

[Actual command exits](checks.json) preserve failures as well as successful checks.
Final full wrapper: **507 tests / 74 isolated runs, exit 0**. Before the final
persistence extension, focused42/5 and full505/74 passed; the persistence/layout/
Settings follow-up passed19/3. Final full507 includes both new race/failure and
pending-transcription mute tests. Release builds and packaging exit0.

Tests cover exact wire values, provider/model precedence, unsupported levels,
invalid/duplicate declarations, default temperature and explicit omission,
settings migration, persisted picker reload, immutable prior bodies, failed saves,
opening Settings during a held save, immediate mute, muted pending transcription,
mute/unmute capture and independent voice pause/Stop cleanup.

[Fresh extraction validation](package.json): ZIP CRC, all **10**
payload hashes, strict/deep signatures, both executable modes0755, byte equality
with staged executables, CLI help and synthetic template/validate all passed.
The package contains only its approved allowlist; detailed private usage exports
and source screenshots are not bundled. No remote publication occurred.

ZIP SHA256: `fde0a449359ad2d0f5707ef31a3999adb5d07d60a7dbc128d650138d0eb43dee`.
App executable SHA256: `8cd0273a5df84feee5e9ec4e52a5e37885c0f069532d7e0d6ee0cb5281efae52`.
Bundle ID `fm.sergey.ForgetfulChat`, Info.plist build label `0.2.5-uat.20261128.1`.

## Exact packaged native run

[Native GUI result](gui/run-20261128T165736Z-112/run.json), PID **187**,
launched through LaunchServices from the exact staged bundle. Existing active
console account confirmed; Accessibility and keyboard posting available. The
preflight driver reports microphone authorization available, but no microphone
permission was requested and no physical recording was started. The test uses
loopback synthetic chat/TTS/STT profiles, an in-memory WAV and a temporary home.
Clipboard was not changed.

Native actions: New Chat/Send; inspect supported Thinking Default/Off/Low/Medium/
High menu without changing settings; observe actual `reasoning_effort:none` and
temperature1 at the mock; Speak; toolbar Pause for11.5 seconds (past the fixture's
original watchdog), Resume and Stop; stop held synthesis and release its late
response; inspect whole/selected menus and outside-click deselection; select STT
and inspect delay2.0; add/copy/cancel an audio draft; normal app-menu Quit. Screenshots
contain only the owned synthetic application window. Native picker persistence
and physical microphone buttons were not exercised; settings persistence and mute
are covered by production-controller/repository regressions.

[Process trace](privacy/run-20261128T165659Z-102-01/run.json) starts before launch,
attributes **4051** rows, and terminates normally.
[Trace summary](privacy/run-20261128T165659Z-102-01/trace-summary.json) and sanitized
[trace](privacy/run-20261128T165659Z-102-01/fs_usage.txt) retain the observations.
Temporary home: one preseeded config before/after, mode0600, unchanged bytes,
zero new files, zero canary hits, no staged audio. Normal Quit, closed mock port,
removed temporary home and stopped trace are confirmed. This is focused evidence,
not full R-12/PRIV acceptance or proof of OS/provider erasure.

## Preserved failures and corrections

The first focused run caught the old implicit 0.9-second endpoint assertion after
the default became2; it now explicitly selects0.9. Two test-build attempts exposed
missing Chat/ComposerState initializer fields and a private fixture repository;
these were fixture issues and are retained. The new mute regression then caught
Unmute advancing the discard revision and losing the first fresh utterance. Only
Mute now advances it; fresh captures after Unmute survive. Startup mute and
pending-transcription cancellation have dedicated passing regressions.

The first native run passed speech/menu work but failed a driver selector that
searched only inside the first accessibility node carrying the delay identifier.
The field and label can share that identifier. The corrected bounded selector
checks the declared field plus numeric text field in the whole app tree. No
product code/binary changed between native runs. Screenshot capture now waits for
menu-close animation and uses readable synthetic demonstration text. The second
run and its screenshot review passed; the first failure and4,634-row trace remain.

## Remaining operator and platform checks

- Physical microphone/real STT/TTS listening requires a controlled spoken fixture
  and an operator's audibility judgment. Select synthetic/private STT/TTS as
  appropriate, speak with a pause shorter than2 seconds, verify it remains one
  utterance; select4 seconds and repeat. During capture/transcription use Mute,
  confirm no muted input sends, Unmute and speak again. During spoken reply use
  Pause/Resume/Stop and confirm the microphone stays off while playback is paused.
  Retain sanitized request counts/timing and case-specific privacy traces.
- Real-provider reasoning compliance needs the configured server/model, supported
  levels and an explicit test request; automatic name recognition is not evidence.
- Historical complete privacy/UI/IME, macOS14, Intel, quarantine and notarization
  gates remain open. This is a local ad-hoc UAT, not a newly accepted public release.

No implementation task remains for this request. The candidate is ready for user
UAT within these recorded limits. Working-tree changes are uncommitted. The working publication audit exits0; all
reported pattern matches are unchanged from HEAD (synthetic fixtures/code and
existing sanitizer patterns), with no reported match in this new evidence packet.
See [audit review](public-audit-review.json) and [cleanup](cleanup.json).
