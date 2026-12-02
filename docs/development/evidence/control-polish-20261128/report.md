# Native controls polish — 2026-11-28

User-authorized direct Codex follow-up. Candidate **0.2.5-uat.20261128.2**, macOS26.7.1
(25G241), arm64, Swift6.4, project-selected macOS26.5 SDK. Earlier UAT1, its
approval audit, settings and all existing PNGs are preserved. No private settings
were read or changed; no remote publication occurred.

## Corrections

- Removed the visible Thinking label and generic Default menu entry. Accessibility
  retains a descriptive name. The control displays the concrete value sent in the
  next request, saved independently for each provider/model.
- Retained native spelling (`xhigh`, not Extra high). Qwen3.8 uses
  **off/low/medium/xhigh**, native default **xhigh**. A combined adapter sends the
  effort plus template enable=true, or template enable=false without an effort
  alias for off. Other models retain their own supported levels. Existing raw
  parameter choices resolve consistently into the displayed value; configured
  `defaultLevel` or the concrete supported fallback applies when no choice exists.
  Explicit omissions hide controls that would otherwise display an unsent value.
- The previous UAT's exact Qwen3.8 binary declaration preserves off; on resolves
  to xhigh. The same applies to an automatic saved on choice. Resolution does not
  rewrite settings at startup. Per-model overrides and captured requests remain
  independent. Official model-card/provider references are in provider-api.md.
- Replaced standard app-owned SwiftUI help with independent native tracking and a
  single RAM-only help panel. The350ms deadline survives unchanged view refreshes;
  disabled controls receive help too. Text wraps within the screen. Trackers pass
  input through, and the panel cannot become key/main or consume mouse events.
  Exit/detach/input/menu/deactivation dismiss it. Native gallery controls share
  the service. Existing status-indicator hover explanations remain separate.
- Voice Mode has one bottom-row stop (its own button); redundant Stop Audio is
  hidden while Voice Mode is active. Mute, Finish Utterance and Pause/Resume
  follow immediately, before the voice selector. Reply-local and generation
  controls retain their distinct original scopes.

Changes include the thinking model/editor, chat layout, shared ReliableHelp,
AppKit gallery help installation, existing SwiftUI help call sites, regression
and native drivers. SPEC/provider/configuration/acceptance, approval archive,
four diagram pairs and guide are updated. New illustrations are additive.

## Verification

[Actual command exits and failures](checks.json). Final full wrapper: **513 tests /
75 isolated runs, exit0**. Focused55/6 and the external-AX layout1/1 passed before
final regression. Both release builds and package exit0. Native level tests cover
concrete defaults/wire agreement, Off, raw/model precedence, old binary/automatic
On migration, native spelling and explicit omission. Existing audio/persistence/
snapshot checks remain in the passing full run.

[Rendered Voice Mode result](voice-layout-result.json) checks the production
ChatDetailView hosted with synthetic microphone/provider/playback services. A
real external Accessibility client validates the absence of the extra stop and
on-screen frame order/row alignment; its [screenshot](voice-mode-layout.png) was
visually inspected. This is a debug test-host UI check, not physical microphone
or packaged Voice Mode listening evidence. The test bounds its compiler/client,
runs the native event loop and cleans temporary helper/cache output.

[Exact packaged native run](gui/run-20261128T173945Z-2694/run.json): PID
**2715**, LaunchServices bundle-path and executable-hash match,
`fm.sergey.ForgetfulChat`, Info.plist label `0.2.5-uat.20261128.2`. Existing console account,
Accessibility and event posting confirmed. Preflight reports driver microphone
authorization available; no permission request, physical capture or clipboard
change occurred. Loopback synthetic chat/TTS/STT and temporary app home only.

Native actions: Send; concrete off/low/medium/high menu and absent Thinking label;
observe off->none and temperature1 wire fields; Speak/Pause; hover six times across
Clear Chat, disabled Dictate, Export, Dictate again, disabled Voice Mode and Clear
Chat again; require the actual visible `control-help-bubble` each time and unchanged
focused window. A [help-panel-only capture](help-bubble.png) was visually reviewed.
Resume/Stop after11.5s paused; stop held synthesis and reject its late response;
selection menus/outside-click; STT delay2.0 and Clear Settings hover; audio draft
add/copy/Cancel; reopen the existing chat and require three more visible bubbles;
normal app-menu Quit. This verifies rendered bubbles rather than AXHelp text alone.

[Trace](privacy/run-20261128T173908Z-2688-01/run.json) starts before launch and
attributes **4113** rows. Sanitized filesystem
trace and summary are adjacent. Synthetic0600 config bytes unchanged, zero new
home files/canary hits/staged audio, normal Quit, removed temporary home, closed
mock port and stopped tracer. This is focused evidence, not full R-12/PRIV
acceptance or proof of OS/provider erasure.

## Package and documentation

[Fresh archive validation](package.json): CRC, all10 payload hashes, strict/deep
signatures, executable modes0755, fresh/staged byte equality and bundled CLI
help/template/validate pass. Release payload is limited to the established
allowlist; no source screenshots, test caches, private settings or detailed usage
exports are packaged. Executable SHA256:
`a50fe447d43a08a3c25ff9e6464a00c69116e2acda98cf5fc5956f0f904f91b0`.
ZIP SHA256: `443759f69f4b2cf197a6b9f460eb5f9803d9921a9448953719c1a4ccfd8f471d`.

The guide adds the current label-free selector and synthetic Voice Mode group;
previous images retain identical hashes ([image validation](image-validation.json)).
No new accepted stable-release claim is made. Working changes remain uncommitted. Documentation checking and the working
publication pattern audit exit0; every reported pattern match is unchanged from
HEAD ([audit review](public-audit-review.json)). No live app process remains
([cleanup](cleanup.json)).

## Preserved test-driver failures

The first focused run retained the old Qwen3.8 off/on expectation; it now asserts
native off/low/medium/xhigh. Early hosted UI probes exposed that a command-line
Swift Testing process does not realize SwiftUI's external accessibility tree via
NSHostingView getters. A native loop was required; an async MainActor inspection
could not reenter its blocked job, and owned helper PID1729 was terminated. A
native timer exposed the same ignored-tree limitation. The final probe uses an
external AX client while the native loop runs, preserving the actual layout
assertions and using no production test endpoint. Small installed-SDK protocol
shape probes also established the Swift protocol name NSAccessibilityProtocol.

The first packaged run passed visible-hover/menu/speech checks but looked for
chat controls immediately after Cancel returned to Welcome. Reopening by the
child chat-open identifier remained unsuccessful even with a wait; the row has
its own enclosing SwiftUI identifier. The final driver selects the semantic
Open chat action by its accessible description and waits for chat controls.
Product code and exact bundle bytes did not change between these native runs.
All failed traces/results remain alongside the successful run.

## Remaining UAT scope

Physical microphone/real STT/TTS listening and real-provider enforcement of native
thinking levels remain operator checks. The source/fixture checks do not establish
server compliance, and providers may lock template options. Historical complete
privacy/UI/IME, macOS14/Intel, quarantine and notarization gates remain open.
Local ad-hoc UAT only. No implementation work remains for these requested changes.
