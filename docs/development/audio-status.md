# Audio release checkpoint — 2026-11-21

User authorization: selectable TTS/STT types, per-output-block speech, Dictate,
Voice Mode, local WebUI settings, tests and a new local release. SPEC §12 audit
and the 18 canonical requirement definitions/weights remain intact.

Branch: `codex/audio-support`. Product source is frozen and implemented. All
three native workers stopped at an actual usage limit; ownership is released
and root is continuing sequentially under the documented outage procedure.
Hermes project/ledger tools were unavailable; no ledger events/hashes are invented.

Verified on macOS 26.7.1 (25G241), arm64, Swift 6.4:

- Provider/settings/runtime focused suites: 10 + 2 + 11 passing checks.
- Full `sh scripts/test-core.sh`: exit 0, 463 tests in 68 isolated runs.
- `sh scripts/build.sh -c release`: exit 0.
- Actual AudioProviderClient direct synthetic TTS → WAV → STT: expected phrase
  matched; no physical microphone used. Private synthetic audio was removed.
- Candidate 0.2.0-uat.20261121.1: package exit 0; CRC, 10 payload hashes,
  mode 0755, original/fresh-extract strict signatures and executable equality.
- Extracted candidate GUI + fs_usage: exit 0, 3,487 rows, PID 13923, 19.28 s
  liveness, normal Quit; three block icons, exact block TTS, playback Stop,
  delayed-response Stop/no late audio, provider controls and Add/Copy/Cancel.
  One unchanged 0600 fixture file, zero new files/canary hits, no staged audio.
- Two live-verified profiles imported through FileConfigRepository into actual
  private settings; other decoded settings preserved; mode 0600. No app ran
  during the explicit settings transaction.

Evidence: [audio validation report](evidence/audio-20261121/report.md).
Helper failures/repairs are retained, including a conclusive PID-vs-Workspace
observer diagnostic. The app binary did not change during GUI helper repairs.

Final **0.2.0** is packaged under `release/0.2.0/`. All archive/fresh-extract
checks pass, and its exact signed executable received a separate successful
GUI/trace run: PID14537,19.25s,normal Quit,3479 rows, no test-home delta/canaries.
Archive SHA256:
`316e1047cb06c6f24c3882101a8ba7523efc95412ab5f54b924de6e1ca2fb896`.
Final executable SHA256:
`c51f3045b1ec6a7c0e46b6806f8de305e4476746093f0dbbb1ae78227962c525`.
Final documentation/diff checks pass. Owned private profile/probe scratch and
extracted test bundles are removed; saved real audio settings remain private.
The local release work is complete; use the operator checklist before any
public-distribution readiness claim.
No product changes followed the full core suite. No worker remains active.

Remaining operator gates: actual microphone capture and real Voice Mode with a
controlled utterance, full PRIV-01..06/UI/IME, minimum macOS, Intel if claimed,
quarantined-download first launch and Developer ID/notarization. These are not
established by synthetic component/output checks. Only current-macOS arm64 is
claimed checked. Prior untracked historical evidence is outside this change.
