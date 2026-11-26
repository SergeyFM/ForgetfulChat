# 99-image batches and concurrent audio/image memory — 2026-11-24

Candidate **0.2.2-uat.20261124.2**, macOS 26.7.1 (25G241), arm64,
Swift 6.4 / wrapper-selected SDK26.5. Earlier candidates and pre-existing changes
are preserved. Implementation/checks were performed directly in Codex, as the
user authorized. No personal settings or private provider data were inspected.

## Findings and implementation

The previous image fix reserved almost all remaining session capacity for a
possible image, leaving very little for speech. Separately, AudioController held
96 MiB for potential playback while AudioProviderClient held about48.8 MiB of
network scratch. This explains both admission-error paths reported by the user
without requiring large returned images. The actual original provider incidents
were not traced; the shared-budget failures are demonstrated by controlled tests.

Image admission now reserves the existing bounded byte-buffer peak (122 MiB),
then reads uncached source metadata and reserves exactly the actual returned pixel
count times4 before ImageIO materialization. The pixel lease is released when
pixel scratch leaves decode. Provider dimensions may exceed requested dimensions;
global pixel and byte caps remain. A pending image does not claim all free pixels.

Audio holds a16 MiB encoded-transfer lease during synthesis, plus the client's
network scratch lease. After the client releases network scratch, the controller
atomically grows its existing lease to the96 MiB playback ceiling. Failed growth
preserves its old token for cleanup. Category/global limits and stale-token
protection remain. At default256 MiB with10 MiB retained, image+audio synthesis
use about196.8 MiB; image decode during playback with a1024px source uses about232
MiB. These are declared reservation totals, not process-RSS measurements.

A broader run exposed an intermittent failed-Voice-Mode test timeout. The isolated
case passed. Code audit found capture admission could cross its budget actor hop
and call record after Stop/failure had canceled the previous recorder. Added
cancellation/generation checks before installing capture. This is a real cleanup
hole consistent with the observed timeout, without claiming the old timeout's
exact schedule was captured.

Image count maximum is99 across native schema, structured/repeat validation,
legacy parser, repair instructions and default prompt policy. Counts0/100+ are
rejected. Full99-image serial store regression checks fresh seeds and terminal
cleanup. Only the exact previous built-in16-image instructions upgrade on decode;
custom instructions remain untouched. No startup write, default memory increase,
automatic request replay, content eviction or disk staging was added. The count
maximum remains subject to configured memory and per-asset limits.

CLI/documentation location was answered directly, without adding a new setup
workflow: `ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig --help` and
`ForgetfulChat.app/Contents/Resources/configuration.md`; source guide remains
`docs/configuration.md`.

## Checks and actual outcomes

- Initial release build: exit0 (`initial-release-build.log`). Final packaging
  rebuilt the release sources, signed the app/CLI and validated ZIP: exit0
  (`package.log`). Command: `python3 scripts/package_release.py --version
  0.2.2-uat.20261124.2`.
- First focused run:70 tests/10 suites pass. After default-policy migration coverage
  and capture-admission guard:71 tests/10 suites pass (`focused-71.log`).
- First full core: exit1 at `testFailedAssistantTurnDoesNotStartSpeech` with a
  timedOut error (`core-initial-failure.log`). One isolated diagnostic: exit0,
  1test/1suite (`voice-isolated-diagnostic.log`). No assertion was weakened.
- Final `sh scripts/test-core.sh`: exit0, **485 tests/71 isolated runs**
  (`core-485.log`). Includes production AudioProviderClient/RequestCoordinator/
  AudioController overlap in both orders at256 MiB with10 MiB retained, a512px
  request returning1024px during held playback, parallel cancellation cleanup,
  atomic failed audio growth, stale-token rejection and lowered-limit shrink.
  Playback is a held test seam in these component cases; no microphone is used.
- A final fixture-only cleanup explicitly zeros the synthetic image bitmap before
  encoding; focused AudioImageMemoryTests rerun: exit0,3tests/1suite
  (`final-fixture-3.log`). No product code changed after the full-core pass.
- `python3 scripts/audio-image-smoke.py --validate-harness`: exit0; extended native
  driver compiles and existing synthetic mock routes pass (`harness-check.log`).
- Fresh `ditto` extraction: strict/deep signature, executable modes0755, extracted
  CLI help, ZIP CRC and all12 manifest hashes pass (`package.json`). Archive
  SHA256: d06f1f5615dd1405e441c58e5eaaac7f8124cb57d8f0855f51ad65fa4673d9ae.

## Native GUI evidence

Exact packaged native run and trace passed, exit0:
`python3 scripts/audio-image-smoke.py --trace --bundle <absolute packaged app>`.
Artifacts: `gui/run-20261124T092128Z-47264/run.json` and
`privacy/run-20261124T092052Z-47253-01/run.json`.

The active-console account matched the process user; Accessibility/event posting
were allowed. PID47313 launched the exact bundle through LaunchServices (hash
248657a7509415309484053f77cdd9a8f4f46160904ec03c582d2a9f465f8f9b).
Native speech entered Speaking, then an explicit /imagine request returned a
1024×1024 synthetic PNG for a512×512 request. The displayed image button was
observed while Speaking remained active. The two synthetic image turns were
removed; audio Stop, held late-response rejection, whole/selected menus, outside
click deselection and Settings add/copy/Cancel remained functional. Native Quit
was observed, with no forced termination in the passing run.

The server recorded1chat,2TTS,1image and0STT requests. Physical microphone capture
was never started; existing microphone authorization was only read. Clipboard
was untouched, so no clipboard sentinel was needed. The temporary home kept its
one original0600 settings file, unchanged, with zero new files/bytes and zero
content-canary hits. No audio file was staged. Home removed and mock port closed.
The process-filtered trace started before launch and retained3861 app-attributed
rows; tracer stopped. This is scoped evidence, not a full privacy/OS-erasure claim.

Earlier bounded harness failures are preserved:

- `091447Z`: chat-mock-timeout before any request, caused by fixture using the wire
  enum spelling b64_json where saved settings require b64json. Corrected the fixture
  and added CLI validation before launch. Its invalid-config app PID46922 remained
  after the old helper exited; after verifying the exact owned executable, TERM
  did not exit within3seconds, so that synthetic PID alone was force-cleaned.
- `091655Z`: existing-app-process preflight refusal; no second app was launched.
- `091830Z`: driver-play-parallel-image-composer; the new driver assumed a Send
  identifier absent from the app. Reused the original driver's title fallback.
- `091953Z`: driver-play-image-completed-during-speech; the image POST had succeeded,
  but the driver searched for the hidden Save context-menu command. Corrected it
  to observe the displayed Generated image button. Product code remained unchanged.

Test cleanup now always checks its captured owned app PID independently of the
LaunchServices helper's state, with bounded termination fallback on failure.
No owned app remains. No personal app session or settings were terminated/modified.

## Scope and remaining limits

Primary changed modules: Core/ImageActionPlan, ConversationalImageIntent,
ImageDecoding, Models/ConfigModels, State/ChatsStore, MemoryBudget,
RequestCoordinator, Net/AudioProviderClient and App/AudioController. Focused tests
cover shared-budget lifecycle and count/default-policy boundaries; existing
image/audio tests were updated to the authorized99-image contract. New native
harness: scripts/audio-image-smoke.py; audio-trace.py's evidence root is now an
explicit configurable constant, preserving the historical default while safely
allowing the new scoped child record.

This is a local ad-hoc-signed candidate, not a notarized/public distribution.
Genuine exhaustion still returns an actionable error;99 high-resolution images
are not promised to fit a256 MiB session. Existing full privacy/UI/IME, physical
microphone/Voice Mode, macOS14/Intel and quarantine/notarization gates remain open.
OS/provider behavior and allocator/process overhead are separate from the app's
payload accounting. No personal settings were changed.

Final documentation and diff checks are recorded in checks.json.
