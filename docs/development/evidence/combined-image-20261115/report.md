# Combined image requests and presentation — completed, 2026-11-15

Delivery: **0.1.0-uat.20261115.3**, macOS 26.7.1 (25G241), arm64.

## Request checklist

- [x] Short thought/answer gap repaired from a real Qwen “hi” reproduction: the extracted answer began with two newline characters. Display removes outer newlines; exact retained/exported text, indentation and reply actions stay intact.
- [x] “generate one prompt for an ant drinking caffe, generate image” creates one LLM prompt and automatically starts one image request. A short per-request system instruction requests one concise English prompt; provider settings are not rewritten.
- [x] Combined requests capture the image destination/auth/size/parameters at Send, share only the completed answer, use a fresh supported seed and preserve any newer draft. Stop, failure, truncation, deletion, end-session and stale callbacks cannot trigger the image step. Missing image settings fail locally before an LLM call.
- [x] Left-click opens a generated image in an app-owned window fitted to the screen. Another click or Escape closes it and releases retained viewer content. No external viewer or temporary image file is created. Context Save remains explicit.
- [x] Both Allow non-loopback HTTP controls and the application URL opt-in gate are removed. Legacy flags load as inert compatibility values and are omitted on future Save. The bundle permits configured HTTP APIs through ATS, while normal HTTPS certificate validation and asset downgrade/redirect protections remain.
- [x] Specifications, provider contract, README, diagrams, existing requirement evidence and completion files updated; approval baseline/definitions/weights preserved.

## Actual tests and packaging

Final `sh scripts/test-core.sh --no-parallel`: exit 0, **323 tests / 40 suites**.
Final focused combined/layout/HTTP tests: exit 0, 9 tests / 3 suites.
HTTP asset policy checks: exit 0, 12 tests / 1 suite. Initial focused check:
23 tests / 4 suites, exit 0. Final release build and packaging: exit 0.
Scoped diff whitespace and documentation consistency checks pass.

ZIP CRC, every CONTENT_SHA256SUMS payload hash, original and fresh-extract strict
signatures pass. Archive/binary hashes and bundle ATS check are recorded in
package-verification.json. The packaged README includes the new quick start.
No test assertion or deadline was weakened. Earlier .2 diagnostic candidate is
preserved; native clicks exposed its missed tap gesture and delivery .3 uses a
plain image button, verified with real pointer input.

## Real local model checks

Existing active console account and permissions; isolated temporary HOME and
CFFIXED_USER_HOME; no clipboard changes. No personal settings or credentials were
used. Loopback Qwen model **Qwen3.8-27B-U-MLX-8bit:no-mtp** and native Stable
Diffusion checkpoint **CyberRealistic_FINAL_FP16** were live, with no auth required.
SD requests used 512x512 and 12 steps; no service settings were modified.

Baseline .1 PID 64963 reproduced the real hi gap in hi-before.ax/png. Diagnostic
.2 PID 65715 returned another real hi reply with the gap removed (hi-after.ax/png).
The same display path is present in delivery .3. Native-hosted geometry regression
also checks a realistic two-leading-newline Qwen answer and unchanged raw text.

The exact ant-and-coffee command was sent in .2 and delivery .3 PID 66129. Both
produced a Qwen prompt followed by a generated SD image in the chat. During the
first run the real SD progress endpoint reported 5 sampling steps and progress
0.4166666567; compound-progress.ax already showed the completed prompt, image-model
attribution and active Stop button. Final delivery final-progress.ax and
final-chat.png show the completed image and the identical prompt in the image
turn. This verifies actual application orchestration, not separate direct POSTs
or a mock. Four real Qwen completions and two SD generations were made in total.
Image semantic quality depends on the selected model and is not an app guarantee.

Delivery .3 native left click on the image opened a 1845x1050-point fit-screen
window; final-enlarged.ax/png show its Close enlarged image control and preserved
aspect ratio. A native click on the large image closed it (final-closed.ax).
Native Escape also closed it (final-escape.ax). The initial helper reactivated
the app before direct-to-PID Escape and did not close the viewer; the corrected
check posted a normal keyboard event without changing window activation. Both
actual close actions passed. The original tap-gesture version missed native
pointer input; the delivered plain button passes the click check.

Both provider editors have no HTTP toggle (final-settings-qwen.ax and
final-settings-sd.ax). Request-builder tests cover configured remote HTTP without
an opt-in, legacy flag loading/new encoding and URL validation. Asset tests retain
HTTPS downgrade protection. No external HTTP host was contacted; bundle ATS
permission was verified in original and fresh-extracted Info.plist.

## Cleanup and limits

All three owned app PIDs exited after explicit Quit; LaunchServices reported exact
bundle-path matches and termination. Personal config hash was unchanged. The
temporary app home contained only the supplied config.json and was removed.
Real local model services were left running. This is a scoped snapshot check,
not continuous OS/filesystem privacy tracing. Minimum macOS 14/Intel, quarantine,
production privacy trace and real IME acceptance remain open.

Worker files/handoffs were reviewed after ownership release; coordinator integrated
chat orchestration, asset policy and the native-click correction. Native Hermes
project/ledger tools were unavailable, so approval database and usage totals were
not invented. Historical usage exports remain unchanged.
