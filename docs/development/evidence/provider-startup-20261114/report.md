# Provider startup correction — 2026-11-14

User reported only Mock appearing after startup, no identifiable Stable Diffusion,
and New Chat offering only Mock even after draft preset addition. Requested one
general Add Provider button.

Root cause: distribution defaults applied only to absent settings. Existing saved
Mock-only settings took precedence; the old Add Local Providers control added
only to the isolated editor draft, which New Chat correctly did not use.

The production shell now opts into read-only startup supplementation for absent
or valid loaded settings. Missing Local Qwen and a missing global Stable Diffusion
profile are added to committed memory, preserving existing profiles, credentials,
customized local endpoints and an existing image provider. Recovery stays blocked.
New Chat can select Qwen immediately. Draft additions/edits still require Save.
One Add Provider menu offers Local Qwen, Stable Diffusion, custom chat and image
providers. Existing image profiles are preserved; SD has a recognizable subtitle
even when an older saved display name remains.

Checked candidate: **0.1.0-uat.20261114.3**, bundle fm.sergey.ForgetfulChat,
macOS 26.7.1 (25G241), arm64. Earlier candidates preserved. App and ZIP:
release/0.1.0-uat.20261114.3/. Exact hashes and GUI receipt: validation.json.

## Actual checks

- `sh scripts/test-core.sh --filter 'UATDefaultsTests|ProviderSettingsUATTests|ProviderStartupIntegrationTests'`:
  exit 1, 11 tests, three assertions from a fixture attempting a draft edit before
  beginDraft. Corrected fixture setup; focused-initial.log retains the result.
- First `sh scripts/test-core.sh`: exit 1, 291 tests, three assertions from
  testCoordinatorCompletesOnDoneBeforeKeepAliveClose; tests-initial.log. No transport
  code changed. This case passed on focused rerun and full rerun.
- `sh scripts/test-core.sh --filter 'AdversarialTransportSocketTests|UATDefaultsTests|ProviderSettingsUATTests|ProviderStartupIntegrationTests'`:
  exit 0, 15 tests / four suites; focused.log.
- Final `sh scripts/test-core.sh`: exit 0, 291 tests / 31 suites; tests.log.
- `sh scripts/build.sh -c release`: exit 0; build.log.
- `python3 scripts/package_release.py --version 0.1.0-uat.20261114.3 --skip-build`:
  exit 0; package.log. ZIP CRC and original/fresh-extract strict signatures passed.
- `python3 scripts/check_docs.py`: exit 0; documentation consistency only.

## GUI actions and privacy boundary

Active account matched the console owner. Existing CUA accessibility, keyboard
and click permissions worked; no permissions were changed. Fresh ZIP extraction
launched through LaunchServices with a temporary HOME/CFFIXED_USER_HOME holding
only a synthetic Mock provider and no image provider. Bundle path matched, PID
53244. The 120-second launcher observer exited 2 while CUA app binding was slow;
this is recorded as an observation timeout, not a clean launcher exit.

CUA then opened Settings using the visible sidebar control after AX row clicks
had no effect. Observed Mock, Local Qwen, Stable Diffusion and the SD subtitle.
Opened Add Provider and observed all four choices; image additions were disabled
because the single global image profile already existed. Escape, Cancel, New Chat,
Provider menu, Local Qwen: selected provider Local Qwen and model Qwen 3.8 27B
appeared without a settings Save. Native Quit and confirmation were exercised;
the original PID was separately verified gone. A remaining welcome window was
also quit; CUA reported App quit. Temporary extraction/home were removed.

Synthetic config stayed byte-identical with mode 0600; personal settings hash
unchanged. No clipboard writes, provider calls, secrets or live prompts were used.
No continuous filesystem trace was run. This is named settings/selection/package
component evidence for R-03/R-07/R-10/R-15, not full production acceptance.
Minimum macOS 14/Intel and real quarantine acceptance remain open. Hermes ledger
tools were unavailable; its approval audit was not edited.
