# 2026-12-17 — ForgetfulChat 0.2.9

Review fixes, photo recreation, model controls and composer updates passed
553 tests across 78 runs and the release build on macOS 26.7.1 arm64.
The release delivers a single ZIP with five top-level entries. See the
[release record](evidence/release-20261217.md) for package validation,
publication state and remaining platform checks.

# 2026-12-16 — Local 0.2.9-uat.20261216.5

Empty-input recall, native line End and subdued prompts for ordinary images
and loop candidates. Release build, 24 focused tests and extracted native
keyboard/image checks pass. See [composer evidence](evidence/uat-20261216/composer.md).
Next is user UAT. Prior Voice Mode test completion issue remains open.

# 2026-12-16 — Local 0.2.9-uat.20261216.4

Candidate prompts now appear beneath the pictures and in explicit HTML
exports. Release build, 15 focused tests, fresh package and two-turn native
mock run pass. See [prompt evidence](evidence/uat-20261216/prompts.md).
Next is user UAT. Prior Voice Mode test completion issue remains open.

# 2026-12-16 — Local 0.2.9-uat.20261216.3

Sent photo thumbnails, caption dimensions, export and reusable similarity
scores are in the local package. Build, fresh package integrity, native
photo drag/Send/enlargement, live dog and scripted ranking passed. 548 of
549 test results confirmed across runs. Investigate missing Swift Testing
completion for Voice Mode layout despite a passing AX driver. See
[photo evidence](evidence/uat-20261216/photos.md).

# 2026-12-16 — Local 0.2.9-uat.20261216.2

ReferenceMatch and ChatsStore now alternate vision analysis and generation
through Send. Removed the button and RGB search. Updated tests and guides.
549/78 pass including a live synthetic dog test and scripted 50-turn run.
Release build, package integrity and native launch pass. Next is user UAT
with a real photo. See [vision evidence](evidence/uat-20261216/vision.md).

# 2026-12-16 — Local 0.2.9-uat.20261216.1

Model star, gear, wider picker and Clear retention in the app, VisionBudget
in RequestBuilder and statistics, ReferenceMatch in ChatsStore, tests and
guides updated. Full core including live Splash and Z-Image 547/78, release
build, local packaging, fresh integrity and native model controls passed.
Next is user UAT of the new controls and image quality. See the
[report](evidence/uat-20261216/report.md) for limitations and diagnostic runs.

# 2026-12-06 — Normal0.2.8 release and publication

Six real local chat models pass selected-default app-core turns; two Qwen TTS
models and Whisper pass a RAM-only synthetic speech roundtrip. Actual Inkling,
Z-Image Turbo and Stable Diffusion GUI results supply13 fresh screenshots.
Native mfluxible support fixes ignored OpenAI steps; Turbo correctly hides
guidance. Saved profiles remain unchanged, with explicit upgrade instructions.
Full545/78, native44/5, memory/routing30/4, final preset58/4 and release build
pass. Normal0.2.8 is the release artifact. Exact package/native checks and the
GitHub publication state are recorded in the [report](evidence/release-20261206/report.md)
and [publication receipt](evidence/release-20261206/publication.json). The existing
user app and settings are untouched. Full privacy/minimumOS/Intel/quarantine and
physical microphone gates remain separate; no new Luna rehearsal is claimed.

---

# 2026-12-06 — Stable divider and conditional image controls

Window-space resizing removes divider feedback; native94→222→158-point drags
match128/-64-pixel movement. Image menus show provider/model without Default.
Guidance/Steps appear only with configured support, share request JSON, save on
Return in chat and remain draft-backed in Settings. Invalid/model-changed fields
are handled explicitly. Full543/78, final focused35/5 and release build pass. Local
**0.2.7-uat.20261206.4** results and release validation are recorded in the
[report](evidence/image-divider-20261206/report.md). No local-provider calls; setup
skill updated without testing or an agent rehearsal, per user instruction.

---

# 2026-12-06 — Thinking candidate and audio identity complete

Luna prepared six researched thinking declarations plus both TTS models and STT.
Root verified isolated import/export and all28 thinking wire choices offline.
Audio menus show profile/model and resolved defaults; empty states are explicit,
voice overrides are model/endpoint scoped, and oMLX voice GETs can include model.
Full offline537/77, focused18/3 and release compilation pass; manual isolated CUA
checks confirm real audio/voice and Inkling/Qwen menus. No live result for this
new candidate: Luna hit its usage limit, then the user prohibited local-model use.
Final local package **0.2.7-uat.20261206.3** and precise limits: [report](evidence/thinking-audio-20261205/report.md).

---

# 2026-12-05 — Metadata and independent Luna setup validation complete

Local **0.2.7-uat.20261205.3** is packaged. The native switch stays beside Settings
on every route. Fetch/Add/Save/relaunch retains available API metadata without
overwriting manual choices. Offline532/77, focused66/4, release build and fresh
archive checks pass. Both Inkling variants and Qwen pass five production app-core
turns; the exact packaged GUI returns221,203 and Russian Луна with separate thoughts.
Luna independently configures a fresh isolated Mac setup and completes setup-ok
after its audio-schema and output-budget findings improve the shipped skill.
No guessed thinking levels, real-settings replacement, service edits or publication.
Owned app/mock/tracer/temp homes are cleaned. No implementation work remains.
[Final report and limitations](evidence/model-metadata-20261205/report.md).

---

# 2026-12-05 — Stable Settings switch, API metadata and Luna setup test

Theme switch stays beside Settings on every route. Fetch/Add imports validated
available context/output, thinking, capabilities, sampling defaults and advertised
parameter names; missing values stay unreported and manual overrides stay intact.
Focused66/4, full offline532/77 and release build pass. Five authorized local
production app-core turns pass on both Inkling variants and Qwen. The configuration
skill is being independently tested by Luna from an isolated fresh repository;
actual outcomes and guide corrections are in the
[report](evidence/model-metadata-20261205/report.md).
This user authorization supersedes prior no-inference instructions for this task.

---

# 2026-12-05 — Provider selection and user-language prompts

Reproduced the provider-list click defect on the previous UAT. Rows now use
explicit stable-identity buttons with independent rename/delete. All three
built-in image policies prefer user language with English fallback. Exact older
built-ins migrate on load; custom/empty instructions remain untouched. Focused35/4
pass; no model inference. Final evidence and package:
[correction report](evidence/provider-language-20261205/report.md).

---

# 2026-12-05 — Native switch without an extra row

Removed the extra theme header row. Standard native oval switch sits next to
Export Chat; Welcome/Settings reuse the existing sidebar footer. Immediate
persistence remains. Removed the LLM Connection Test section and its unused
view state/actions; discovery messages remain with models. Focused44/3 pass.
Final validation and package: [correction report](evidence/theme-correction-20261205/report.md).
No inference calls are authorized; only synthetic fixtures are used.

---

# 2026-12-04 — Theme, curated model settings and offline documentation

Implemented the authorized upper-right immediate theme save, compact curated
models with gear/remove, searchable explicit Fetch membership and advanced
provider disclosures. No local or remote model inference is permitted for this
follow-up; synthetic discovery only. Sanitized exported settings example,
offline HTML README and provider configuration guide are required release
payloads. Existing packages and prior uncommitted Inkling work are preserved.

Initial full core525/76, focused60/4, release build, package integrity and exact
fresh-extracted .2 native UI checks passed within their recorded scope. Visual
review prompted a header layout correction and independent catalog button
accessibility. Final candidate results, commands, actual outcomes and limitations
are maintained in [the follow-up report](evidence/settings-20261204/report.md).
No publication or full historical privacy/platform acceptance is implied.

---

# 2026-12-04 — Local Inkling UAT packaged with stub-only validation

User superseded the earlier no-release instruction with an explicit local UAT
request. Created **0.2.7-uat.20261204.1** under
`release/0.2.7-uat.20261204.1/`; normal0.2.6 remains unchanged. No runtime fix
was justified by native reproduction; this is a regression/documentation checkpoint.
Full offline522 tests/76 isolated runs, package build, fresh ZIP CRC/10 hashes/
strict signature/0755 executables/bundled CLI and exact fresh-extracted native
GUI pass. Stub-only two-turn chat confirms single221/203, separate thoughts,
no heartbeat text/history thought replay. PID80983 quits normally;3767-row trace,
unchanged0600 synthetic config, no extra home files/canary hits; owned resources
cleaned. No local inference request during UAT; leave the other project's Qwen
and server untouched. No publication/notarization or new full platform/privacy
acceptance. [Evidence](evidence/inkling-20261204/report.md).

---

# 2026-12-04 — Inkling 2 Mini investigation complete

Clean native Mini/MTP streams, retained high→Off/none→native0 app conversations
and normal0.2.6 packaged Off GUI show single correct answers with separate native
reasoning. Workaround-era duplication/analysis leakage not reproduced; no runtime
fix justified, no model/oMLX/user-settings change. Both production app long turns
finish in about173s despite60s idle, with no heartbeat text. Native empty-content
prefill frames arrive about every10s. Added offline streaming/history/heartbeat
regressions and dated provider documentation. Offline63/6 and release compilation pass; docs checker passes. No release requested; actual checks,
fixture/provider failures, binary/PIDs, scoped traces and limitations:
[evidence](evidence/inkling-20261204/report.md).

User subsequently reserved the local LLM for another project: all live probes had
already finished; temporary live driver removed from test target. Do not send
further local model requests without fresh authorization. No package/publication
or new full privacy/platform acceptance. Existing release remains unchanged.

---

# 2026-12-02 — GitHub release 0.2.6 published

User explicitly requested publication using the ready script. Ran
`git_upload/upload.command --dry-run` and the real upload (both exit0), publishing
a clean snapshot to main without exporting private original history or access
files. Published the normal GitHub release via the signed-in browser, with tag
0.2.6 at commit 08467e2430f6e28c0e468c994710d50dea9ccce2, release notes and the arm64 ZIP.
GitHub asset digest matches local SHA256; public README artwork matches local.
[Release](https://github.com/SergeyFM/ForgetfulChat/releases/tag/0.2.6).
Ad-hoc signing and prior validation limits remain as documented. Private uploader
credentials are unchanged and ignored; local receipt is in git_upload. Earlier
“no remote publication” entries below describe their historical checkpoints.

---

# 2026-12-02 — README soap-bubble artwork refreshed

Used the actual configured app/providers as explicitly requested: one-sentence
soap-bubble story, then two pictures. Verified both pictures; captured the chat
scrolled to the top with prompts/story/image beginning, plus a second-picture
inset. Rebuilt headings/arrows around actual captures and updated README wording.
No settings opened/edited, microphone/clipboard action, chat deletion or quit.
Chat remains open at top. Runtime/bundle metadata, hashes and scope:
[evidence](evidence/readme-bubble-20261202/report.md). Documentation-only change;
normal0.2.6 release app/ZIP unchanged.

---

# 2026-12-02 — Normal release 0.2.6 complete

Speak thoughts is globally saved across chats/launches (older files default off),
with atomic saves and failure rollback. Release `release/0.2.6/` contains the
normal app/ZIP/checksums. Full519/75, release build, fresh ZIP/signature/modes/CLI/
10 hashes and native GUI/4162-row trace pass. Native PID45030 quits normally;
checkbox round-trip leaves byte-identical0600 settings, no new files/canary hits/
staged audio, no mic/clipboard use, owned resources cleaned. Guide opening captures
and annotated marketing README refreshed; arrows highlight sound, pictures and
RAM-only chats with an OS/provider boundary. All diagnostic failures retained.
[Evidence](evidence/release-20261202/report.md).

No private settings touched, no remote publication/notarization. User authorized
normal release; historical broad privacy/UI/IME/physical mic/provider/minOS/Intel/
quarantine gates remain unclaimed. Changes remain uncommitted; earlier work intact.

---

# 2026-11-29 — Read Replies and model options UAT complete

Direct Codex follow-up in **0.2.6-uat.20261129.1**, under
`release/0.2.6-uat.20261129.1/`. Read Replies voices current/future LLM answers
without starting the microphone, honoring Speak thoughts and existing controls.
Every model exposes temperature (unconfigured default1); thinking uses explicit
API metadata or editable manual native-name lists, with no model-name catalogue.
Settings disclosure text/full rows expand. Two new guide screenshots; all9 earlier
PNGs unchanged.

Full518 tests/75 isolated runs, focused35/4, release build/package, fresh-extract
signature/modes/CLI/10 payload hashes/CRC pass (exit0). Exact packaged native
GUI/trace pass: PID15179, normal Quit, Read Replies/Pause/Stop/menu/hover/model
editing/Cancel,4182 attributed rows, unchanged0600 synthetic settings, zero new
files/canary hits/staged audio; owned home/mock/trace cleaned. Earlier harness
failures and final scope are documented in
[evidence](evidence/read-replies-20261129/report.md). No private settings touched.

No implementation tasks remain. Physical microphone/real-provider enforcement,
legacy native STT selection repeat and historical full privacy/UI/IME/macOS14/
Intel/quarantine/notarization gates are not newly claimed. Local ad-hoc UAT,
uncommitted changes, no remote publication; prior unrelated history-cleanup choice
remains pending.

---

# 2026-11-28 — Native levels and reliable hover UAT2 complete

Direct Codex follow-up in **0.2.5-uat.20261128.2**, under
`release/0.2.5-uat.20261128.2/`. Label-free concrete native levels (Qwen3.8
 off/low/medium/xhigh, defaultxhigh), legacy Off/On preservation, reliable
nonactivating hover tracking and a contiguous single-stop Voice Mode group are
implemented. Guide additions preserve every earlier PNG.

Final full513 tests/75 isolated runs, focused55/6, external-AX synthetic production
voice layout1/1, release builds/package and fresh CRC/10 hashes/signatures/modes/
CLI pass. Exact packaged native PID2715 verifies actual visible bubbles repeatedly,
on disabled controls and after Settings, unchanged focus, level menu, speech
Pause/Stop, late-response rejection and normal Quit.4113 attributed trace rows;
unchanged0600 synthetic config, zero new files/canary hits/staged audio; owned
home/mock/trace cleaned. [Evidence and failures](evidence/control-polish-20261128/report.md).

No private settings touched; no implementation tasks remain. Physical microphone/
real-provider compliance and historical full privacy/UI/IME/macOS14/Intel/
quarantine/notarization limits remain open. Local ad-hoc UAT, uncommitted changes,
no remote publication. Prior history-cleanup choice remains pending and unrelated.

---

# 2026-11-28 — Speech and thinking controls UAT complete

Direct Codex follow-up in **0.2.5-uat.20261128.1**, under
`release/0.2.5-uat.20261128.1/`. Reading/Voice Mode Pause/Resume/Stop, independent
microphone Mute, STT silence0.5–10/default2, temperature default1/model overrides,
unified configured thinking formats/levels and saved bottom-right defaults are
implemented. Icon help audited; two additive guide screenshots preserve old images.

Final full507 tests/74 isolated runs, persistence19/3, release build/package,
fresh-extract CRC/10 hashes/signatures/modes/CLI and exact native GUI/trace pass.
Native PID187,4051 attributed rows, normal Quit; unchanged synthetic0600 settings,
zero new files/canary hits/audio files; temporary home/mock/trace cleaned.
[Evidence and preserved failures](evidence/voice-thinking-20261128/report.md).
No private settings touched, no implementation tasks or owned processes remain.

User UAT remains: try physical microphone Mute/Unmute and silence delays, listen
to Pause/Resume, and verify real-provider thinking support. Exact steps and
historical full privacy/UI/IME/macOS14/Intel/quarantine/notarization limits are in
the report. No real-provider compliance or full privacy claim. Working changes
are uncommitted; no remote publication. Prior history-cleanup choice remains
pending and unrelated.

---

# 2026-11-26 — Consolidated specification and full user guide

Documentation follow-up for accepted local0.2.4 complete: README installation is
version-independent; SPEC is the standalone current contract with prior approvals
in SPEC_APPROVAL_ARCHIVE; guide covers controls, menus, queues, images and speech.
Thirteen detailed usage files are untracked/ignored locally; public README retains
the dated table. Future packages exclude those exports. Existing binaries/ZIP
unchanged. Docs checker, Python compilation, focused synthetic package allowlist
and working publication scan pass; clean-source results are recorded in
[evidence](evidence/docs-refresh-20261126/report.md). No runtime rerun.

Original-history cleanup choice remains pending from the earlier request. The
prepared sanitized preview predates this revision and must be refreshed before
application/publication. No history rewrite or remote upload in this follow-up.

---

# 2026-11-26 — Accepted 0.2.4 and GitHub preparation

User accepts prior UAT; local **0.2.4** is in `release/0.2.4/`. Unsigned app
payload matches accepted UAT. Build, focused12 tests/2 suites, fresh package
integrity and native synthetic chat/Settings/normal Quit pass. README, root
USER_GUIDE and three reviewed synthetic screenshots complete.
[Evidence](evidence/release-20261126/report.md).

Accounting recovers a partial observed1,758,328,454 tokens through09:08:31 Moscow,
26 November. Overlaps excluded, missing tails explicit. Current public files
pass pattern audit. Original history backed up privately outside repository;
history cleanup choice is pending user input. A separately prepared sanitized
history passes full working/history audit and docs check. Do not upload original history.
No remote publication. Historical full platform/privacy/microphone gates unclaimed.

---

# 2026-11-25 — Draft reset, reply Pause/Stop and TTS lookahead

Completed direct Codex follow-up in **0.2.4-uat.20261125.1** under
`release/0.2.4-uat.20261125.1/`. Clear Settings precedes Import/Export; Clear and
Import are draft-only until Save, Cancel restores committed config. Reply-local
Pause/Resume/Stop retain decoder position and pause the watchdog. Transcript Delete
uses trash icons; reply actions expose descriptive hover help.

Explicit static/selected/live-follow speech now synthesizes one bounded encoded
chunk during current playback, reducing provider request gaps. Admission handshake
and low-memory serial fallback preserve existing RAM caps and adaptive splitting.
Continuous Voice Mode's capture-safe supervisor is unchanged; provider-side silence
is not trimmed. No real-provider listening/latency claim.

Release build/package/fresh-extract signature/modes/CLI/12 hashes/CRC pass. Focused
36/5 and full498/73 pass. Native exact bundle pauses11.5s beyond original watchdog,
resumes/stops, checks help and Clear/Cancel restoration; normal Quit and3919-row
trace pass. Settings unchanged, zero new files/canary hits; owned app/helpers/temp
home/relay cleaned. Initial module-access build failure and two native fixture/
selector failures are preserved with corrections in the
[evidence](evidence/speech-actions-20261125/report.md). No private settings touched
or implementation tasks remain. Historical full privacy/platform/real-provider
release gates remain open. ZIP SHA256:
`d99b604134997615337612d4e3ebd10a1490a129e3f7e0deba0038d20d782590`.

---

# 2026-11-24 — Chat voice selection and button help

Completed direct Codex follow-up in **0.2.3-uat.20261124.3** under
`release/0.2.3-uat.20261124.3/`. Saved discovered voices appear beside Dictate/
Voice Mode. Default preserves the saved voice; selections are chat/provider-local
RAM overrides for future speech and preserve active snapshots/Settings. Short
speech button hover names and missing chat action help added.

Build, focused18/2, full495/73, package and fresh-extract signature/modes/CLI/
12 hashes/CRC pass. Exact packaged native GUI selects M1→F1, verifies F1 requests
and native help; Stop/late response/normal Quit and3938 trace rows pass. Synthetic
settings unchanged, zero new files/canary hits; owned processes/temp home/relay
cleaned. No private settings touched. No implementation task remains. Historical
full release/privacy/platform/real-provider gates remain open.
[Evidence](evidence/chat-voice-20261124/report.md).
ZIP SHA256: `d072920431d87700c2eba1a6011b4e18fffa532e616030b6400a67cbc015b8e3`.

---

# 2026-11-24 — Live Speak and Settings continuity

Implemented direct Codex follow-up in candidate **0.2.3-uat.20261124.2** under
`release/0.2.3-uat.20261124.2/`. Whole-reply Speak follows a sending message from
its beginning, waits when caught up and drains final text. Stop leaves generation
running. Settings preserves active audio and provides status/Stop Audio. Sentences
per request is a numeric field; speed is labelled and1.01 explained as1% faster.
Existing settings values are preserved.

Full494/73 and focused29/4 pass, release build/package and fresh-extracted
signatures/modes/CLI/12 hashes/CRC pass. Native context Speak during generation,
Settings continuity/Stop, numeric fields, normal Quit and4131-row trace pass.
Synthetic settings unchanged, zero new files/canary hits; owned app/relay/temp home
cleaned. Native checks and automation corrections are recorded in [evidence](evidence/live-speak-20261124/report.md). Initial SSE
fixture index omission was corrected; failed runs remain preserved. No real
private settings were read or changed. Prior historical release gates remain open.
ZIP SHA256: `5a5ab3337854d9cb920a709805086ac81555c575dcd61f76e0a0ddf25aaf15d8`.

---

# 2026-11-24 — Configurable image counts and TTS controls

Completed direct Codex follow-up: live configured image bound, explicit distinct-
batch timing/tone rewind, grouped speech and voice discovery retaining selection.
Candidate0.2.3-uat.20261124.1: core491/72, focused58/6, release build/package,
fresh-extract checks, native settings/voice GET and4297-row trace pass. Cancel
preserves synthetic settings; no private settings touched or owned processes left.
[Evidence](evidence/controls-20261124/report.md). Approved definitions and remaining
historical release gates are preserved; no implementation task remains.

---

# 2026-11-24 — 99-image batches and parallel audio/image memory

Completed user follow-up directly in Codex. Image count99; staged audio leases,
actual-source pixel admission and canceled-capture admission guard implemented.
Core485/71, focused71/10, final overlap3/1, release build/package and fresh-extract
checks pass. Native image completed during speech at256 MiB; normal Quit and3861
trace rows pass with no new temp-home files/canary hits. Earlier failures retained
and repaired; no personal settings changed or owned processes remain. Candidate:
0.2.2-uat.20261124.2. [Evidence](evidence/audio-image-memory-20261124/report.md).
Canonical existing IDs updated; approved definitions and historical gates retained.

---

# 2026-11-24 — Settings, speech and completion follow-up

Implemented all seven requests with direct Codex authorization. Candidate
0.2.2-uat.20261124.1 is packaged. Full core481/70, focused21/5, release
build/package, shipped CLI13 checks, native synthetic GUI, fresh-extract
signatures/modes/12 hashes/ZIP CRC pass. Trace4025 rows/normal Quit verified
via preserved child-record reconciliation after the old wrapper rejected the new
evidence root. Personal settings unchanged; no owned workers/apps remain.
[Actual evidence and limitations](evidence/settings-followup-20261124/report.md).
Canonical existing IDs updated; approved definitions and historical release gates
preserved. No implementation task remains for this request.

---

## 2026-11-22 — 0.2.1 released locally

Completed transcript, selection, scrolling and incremental queued Voice Mode
corrections. Full core 474 / 69; final audio 14 / 1 and selection 17 / 3; release build,
exact packaged audio GUI/privacy trace and native three-queued-turn scroll GUI
pass. Final archive/signatures/manifests verified; 0.2.0 preserved. Physical mic
and historical full privacy/platform/IME/notarization gates remain open.
[Evidence](evidence/followup-20261122/report.md).

# Transcript and Voice Mode corrections in progress — 2026-11-22

The user-authorized follow-up targets stable streaming/layout/scrolling,
one answer-level speaker, whole-answer menus, selected speech, outside-click
selection clearing, universal delete controls, compact audio buttons, thought
voicing, queued voice/typed input and early bounded speech chunks. Three workers
have disjoint active source scopes; see [the checkpoint](followup-20261122.md).
Documentation consistency and updated diagram render checks pass. Implementation
is not yet integration-tested and no0.2.1 package is claimed.

---

# Audio 0.2.0 package and validation — 2026-11-21

TTS/STT profiles/defaults, per-block speech, Dictate and Voice Mode are implemented
on `codex/audio-support`. Focused audio 23 checks and full core 463 tests in 68
isolated runs pass; release build and the direct live synthetic TTS/STT roundtrip
exit 0. Candidate 0.2.0-uat.20261121.1 passes archive/fresh-extract validation and
packaged GUI/trace checks (3,487 rows, normal Quit, no temporary-home delta).
Verified audio settings were saved privately without changing other settings.
Final 0.2.0 packaging and fresh-extracted GUI/trace also pass (PID14537,
3479 rows, normal Quit). Archive SHA256:
`316e1047cb06c6f24c3882101a8ba7523efc95412ab5f54b924de6e1ca2fb896`.
Full microphone/privacy/platform acceptance stays open. See the [report](evidence/audio-20261121/report.md) and
[checkpoint](audio-status.md). Worker usage limits required sequential root
continuation; no unfinished worker retains source ownership.

---

# First 0.1.0 package and release validation — 2026-11-21

At the author's request, the latest package was repackaged as **0.1.0** without
the UAT suffix. Bundle version and archive name now show 0.1.0; the packaged
README uses “Quick start.” The package remains ad-hoc signed, not notarized, and
explicitly says it is not a signed/notarized public distribution. Nothing was
published. `python3 scripts/package_release.py --version 0.1.0` (including its
release rebuild) exited 0. The preceding full core run passed 440 tests in 65
isolated runs. Fresh extraction with `ditto` preserved executable mode 0755 and
strict signature; LaunchServices opened the exact extracted bundle for five
seconds, then it exited after SIGTERM. Temporary home was empty. Archive
SHA-256: `28a97c004cb685ae56bdd7795f166f0efa0fe0837bd4e8db791a30cb3e24e147`.

Privacy harness fixes now accept the one expected settings-only change in
PRIV-04, relaunch after force quit in PRIV-05, and cover synthetic error echo,
oversized downloads, save/quit/clipboard paths across PRIV-02..06. All remain
partial and apply to UAT .20.5; the 0.1.0 binary has a different Mach-O hash
and did not receive exact-binary privacy coverage. R-12 remains
in_progress. Public release remains unavailable without Developer ID signing
and notarization; macOS 14, Intel, quarantined first launch, full privacy and
UI/IME checks remain open. Details: `docs/development/evidence/release-validation-20261121/`
and `docs/testing/privacy.md`.

---

# Gallery fallback and test-runner verification — 2026-11-20

UAT candidate **0.1.0-uat.20261120.5** fixes the image gallery's default-display
lookup so an absent active window or main screen cannot trigger an AppKit
force-unwrap crash. Removed the stale AppShell test that referenced the deleted
thought-collapse timer; kept the synthetic image fixture explicit in calibrated
RGB. The core wrapper now verifies each discovered count and requires Swift
Testing's final pass summary. Its default run isolates suites and each native
gallery case because the aggregate helper ended during gallery tests without a
completion summary.

`sh scripts/test-core.sh` passed all 440 discovered tests in 65 isolated runs;
every process reported the expected passing count. `sh scripts/build.sh -c release`
and `python3 scripts/package_release.py --version 0.1.0-uat.20261120.5` exited 0.
ZIP CRC, allowlist, ten payload hashes, external
checksums, original/fresh-extract signatures and extracted LaunchServices
five-second liveness/normal termination passed. Archive SHA-256 is
`c76e24407517c93dadce6f3e5003ca5093e7d3813bcf54d35c66d85db85553aa`.

This is still an ad-hoc-signed UAT package: only a self-signed development
identity is available. Notarization, full privacy/UI/IME, macOS 14, Intel and
quarantined first launch remain open. The .20.4 packaged GUI/privacy run is
historical; the .20.5 privacy rerun completed the harness but remains partial
because attachment submission and tagged-thought display were not confirmed.
R-12 stays in progress. Current evidence:
`docs/development/evidence/code-health-20261120/`.

---

# Code cleanup and release validation — 2026-11-20 (candidate .20.4)

UAT candidate **0.1.0-uat.20261120.4** contains no product behavior change
from .20.3. Removed the unused thought-collapse delay declaration and
unnecessary test setup; fixed two Swift closure warnings. Repaired the synthetic
GUI fixture and driver after current app defaults/accessibility changes caused
the old smoke to select local Qwen, miss the editable composer, and expect
retired image labels. The updated smoke passes one loopback chat request, one
image request and one image-asset fetch with unchanged clipboard in a temporary
home.

The release build and package/fresh-extract validation pass. All 441 registered
tests passed in complete suite-filter runs across 60 suite types. The unfiltered
wrapper still exits 0 without a final summary; it reported 421 tests / 56 suites
before four suites were left started, so it is not counted as a complete run.
The first privacy harness self-test passed dummy-app setup but observed zero
app-attributed filesystem events. After correcting its invalid fs_usage mode
and moving process-name-filtered tracing before launch, a packaged-app UI smoke
completed two chats, image generation, normal quit and empty reopen with 4,691
trace rows. A packaged privacy rerun on .20.5 completed two synthetic chats,
native-thought disclosures, code/file/image URL cards, selected-text image
generation, normal quit and empty reopen. The 3,982-row process trace showed
empty monitored app-home deltas, unchanged clipboard and a clean app-tree canary
scan. Attachment submission and tagged-thought display remain unverified, so
PRIV-01/R-12 remain open. Latest evidence:
`docs/development/evidence/privacy/20261120-143833-priv01/`.
The candidate is ad-hoc signed and remains UAT; full privacy, IME, macOS 14,
Intel, quarantine and final acceptance remain open. Evidence:
`docs/development/evidence/code-health-20261120/`.

---

# Chat interface focus, divider and status help — 2026-11-20

UAT candidate **0.1.0-uat.20261120.3** removes the New Chat startup focus
effect, uses a neutral native resize divider, and clarifies completed tok/s as
the average for the current response. Focused composer tests 6/1 and status
tests 7/1 pass. The full core command exited 0 but did not emit a final run
summary, so it is not counted as a full-suite pass. Synthetic GUI on macOS
26.7.1 (25G241) arm64 verified startup focus state, drag from 110 to 120 points,
and the completed-response tooltip through a loopback mock. Release build and
package validation pass; the candidate remains ad-hoc signed and is not a public
release. Full UI/privacy/platform acceptance remains open. Evidence:
`docs/development/evidence/interface-followup-20261120/`.

---

# Per-request image resolution — 2026-11-20

UAT candidate **0.1.0-uat.20261120.2** replaces the Available image resolutions
list with a provider default (`WIDTHxHEIGHT` or Provider default), a dimension
increment, and a maximum `WIDTHxHEIGHT`. Blank/zero defaults map to Provider
default. Chat image size overrides come only from one exact pair in the latest
user message; model-inferred dimensions and shape words use the configured
default.

Focused resolution/action tests passed 42 tests in 3 suites. The final unfiltered
suite returned exit 0 without a final summary (421 tests and 56 suites reported
passed, four tests remained started) and is not counted as a full pass.
Release build/package, documentation check, archive CRC, 10 payload hashes and
signature verification passed. The packaged GUI on macOS 26.7.1 (25G241) arm64 verified
blank/zero handling, the removed list, and live Z-Image/Stable Diffusion
generation at default 512×512 and explicit 1024×512. A Stable Diffusion
25-step custom-size attempt reached the 120-second first-byte deadline; an
8-step synthetic-profile retry completed. Full acceptance remains open.
Evidence: `docs/development/evidence/image-resolution-20261120/`.

---

# Chat interface layout — 2026-11-19

Delivery **0.1.0-uat.20261119.3** restores bottom anchoring for the composer, makes the transcript separator easier to drag, hides the empty transcript's scroll indicator and unused toolbar row, and changes Clear Chat/Export Chat to accessible icon buttons. The final release build and package validation passed. After the final empty-state fit adjustment, the focused composer settings suite passed 6 tests/1 suite; the socket suite passed 4 tests/1 suite. The latest unfiltered core run returned exit 0 but ended without its final summary after 368 passing test records and 42 completed suites, so it is not counted as a full-suite pass. Packaged GUI and archive evidence are recorded in `docs/development/evidence/chat-interface-20261119/`. Full UI/privacy/platform acceptance remains open.

---

# Compact empty chat and sidebar recovery — 2026-11-19

Delivery **0.1.0-uat.20261119.2** shows an 88-point start prompt before the first message, restores Open/Rename/Delete after a blank rename submission without changing the prior title, and aligns New Chat with chat row icons. Core 415/56, release build and documentation checks pass. The final packaged GUI confirmed blank-rename recovery; ZIP CRC, 10 payload hashes, external checksum, and packaged/fresh-extract signatures pass. Archive SHA-256: `08fee29943d155ee210dfb564446a501b7b72e9055a91d5df2054b3ebb9765f9`. Full UI/privacy/platform acceptance remains open. Evidence: `docs/development/evidence/compact-empty-20261119/`.

---

# Sidebar, status row and concise names — 2026-11-19

Delivery **0.1.0-uat.20261119.1** moves the app identity above the sidebar chat
list, removes the upper-right New Chat control, fixes sidebar row actions after
same-name and changed-name commits, makes generated titles concise, and places
status beside Send/Stop with a horizontally scrolling viewport. Core414/56 and
docs checks pass; the release build/package, ZIP CRC/10 payload hashes, external
checksum and original/fresh-extract signatures pass. Native synthetic GUI on
macOS 26.7.1 (25G241), arm64, verified title placement, selection/rename actions
and status/Send alignment at minimum width. Full UI/privacy/platform acceptance
remains open. Evidence: `docs/development/evidence/sidebar-status-20261119/`.

---

# Output controls and vector-source saves — 2026-11-18

Delivery **0.1.0-uat.20261118.8** adds saved calibrated token conversion, short
help, avg marker, compact viewport-aware tables, LLM-only SVG creation, source
block Save and Clear Chat. Core426/59, gallery6/1, focused5/1, build/package and
archive/signature checks pass. Native synthetic GUI validates full table data,
SVG exact-byte save, Python filename/Cancel and focused empty Chat2 replacement.
Evidence: `docs/development/evidence/output-controls-20261118/report.md`.
Prior full privacy/platform acceptance remains open.

---

# Status hover and estimated throughput — 2026-11-18

Delivery **0.1.0-uat.20261118.6** uses native indicator tracking for visible help
bubbles, shows explicitly approximate tok/s (4characters/token), and places
Output limit after Speed. Core421/58, gallery6/1, focused7/1, release build and
package pass. Native .6 GUI confirms bubbles during live updates and indicator
order; diagnostic .5 still failed hover and is not the delivery. Archive CRC,
10payload hashes and fresh-extract signature pass. Evidence:
`docs/development/evidence/status-hover-20261118/report.md`.
Prior full privacy/platform acceptance remains open.

---

# Row controls, session memory and status — 2026-11-18

Delivery **0.1.0-uat.20261118.4** adds list rename/delete icons, saved deletion
confirmation, configurable64–16384MiB session allowance and a single-line status
bar with actual app RAM. Core419/58 and gallery6/1 pass; release build/package,
ZIP CRC/10 hashes and fresh-extract signature pass. Native synthetic GUI checks
pass on .3 and final .4; personal settings/clipboard/permissions unchanged.
Evidence: `docs/development/evidence/status-memory-controls-20261118/report.md`.
Prior full privacy/platform acceptance remains open.

---

# Provider-decided capabilities — 2026-11-18

Delivery **0.1.0-uat.20261118.2** stops capability flags from blocking configured
models or image-bearing chat requests. Legacy settings work without reset.
Core414/57, gallery6/1, release build/package and archive/signature checks pass.
Live provider interpretation and manual GUI checks were not repeated. Evidence:
`docs/development/evidence/provider-capabilities-20261118/report.md`.

---

# Settings and attachments — 2026-11-18

Delivery **0.1.0-uat.20261118.1** disables unchanged Settings Save, removes the
chat capability UI/badge, routes native composer file drops into attachments,
and extracts PDF text locally. Focused27/3, core414/57, gallery6/1 and release
build pass. ZIP CRC/10 payload hashes and fresh-extract signature pass. Native
request/drop regressions pass; manual packaged GUI/provider interpretation and
full privacy/platform acceptance remain open. Evidence:
`docs/development/evidence/file-attachments-20261118/report.md`.

---

# New-chat focus and optional history — 2026-11-17

Delivery **0.1.0-uat.20261117.8** focuses new-chat input and adds the saved
Up/Down history preference under Appearance & Behavior. Core411/56 tests and
release build pass; ZIP CRC/10 hashes/fresh-extract signature pass. Manual GUI
focus verification remains open. Evidence: `docs/development/evidence/input-focus-20261117/report.md`.

---

# Input/fullscreen follow-up — 2026-11-17

Delivery **0.1.0-uat.20261117.7** fixes Home/End, restores the pre-recall draft,
removes Local Presets, attaches fullscreen Save to the viewer and updates the
open gallery when new images finish. Settings layout edits now wait for Save.
Evidence: `docs/development/evidence/input-fullscreen-20261117/report.md`.

---

# Input, viewer and provider controls — 2026-11-17

Delivery **0.1.0-uat.20261117.6** adds prompt recall/empty input, enlarged-image
Save, explicit provider creation buttons, standard image headers/deadlines,
provider delete/copy menus and removes Reset Settings. Release build passes;
409 core tests/56 suites plus 5 gallery tests pass. ZIP CRC, payload hashes and
fresh-extract signature pass. Native control regressions pass; manual packaged
GUI/privacy/save-panel acceptance remains open. Evidence:
`docs/development/evidence/input-provider-controls-20261117/report.md`.

---

# Z-Image Turbo provider added — 2026-11-17

Delivery **0.1.0-uat.20261117.5** is staged under `release/0.1.0-uat.20261117.5/`.
Added the Z-Image Turbo preset for `http://127.0.0.1:8420/v1`, model
`z-image-turbo`, 512×512, 9 steps, and made it the image-generation default.
The packaged app discovered the model, saved the default in the active account,
and its explicit provider test validated the returned image in memory. No image
file was saved.

Release build exit 0. Focused 72/13 and isolated core 405/55 tests passed; the
separate native gallery suite passed 5/1. The archive CRC, all 10 payload hashes,
packaged and fresh-extract signatures pass. ZIP SHA-256:
`7b80d73048c7d0334aeb28e7ff7df9907643d4e9e9e49cd408e86e876c207757`.
Evidence: `docs/development/evidence/z-image-turbo-20261117/`.

The initial broad test run exposed old test fixtures assuming Stable Diffusion
was the default; test fixtures now select SD explicitly where they check SD seed
behavior. This changed tests only. Existing app build warnings and open
production acceptance gates are recorded in the evidence report. The temporary
GUI run did not retain its PID, and the full macOS privacy trace, macOS 14,
Intel, quarantine and notarization checks remain unrun.

---

# Historical checkpoint — chat controls and long-story limits — 2026-11-17

Delivery **0.1.0-uat.20261117.4** is staged under release/0.1.0-uat.20261117.4/ (app, ZIP,
checksums). Transcript whole-block Copy/Delete, context/generation controls with
reported capacities, warning-only output-limit completion, current-chat image
arrows/buttons and exact repeat_previous image actions are implemented.

Complete regression coverage: 402 core tests/55 suites plus 5 isolated native
gallery tests/1 suite, both exit 0 with final summaries; focused 32/6 passes.
A monolithic attempt exited0 without completion and is not claimed as a pass;
AppKit lifecycle diagnostic and all actual logs are preserved. Release build/
package and CRC/10 payload hashes/original/fresh-extract signatures pass.

Native real Qwen/SD .4 checks pass: block Copy at zero selection and Delete,
low 256 generation warning with partial story, explicit discovery 131072 context,
saved 65536 context/16384 generation and normal 1059-word story, two identical
image prompt hashes with different seeds for queued “one more”, preserved draft,
gallery directions/end bounds/click/Escape. Existing saved limits stay unchanged;
new Qwen profiles default 16384. See docs/development/evidence/chat-controls-20261117/report.md.

Measured task + 3 worker counters: **35,522,321 total tokens**, cutoff
2026-11-17T07:36:17.399Z; later calls/final reply excluded. JSON/CSV and subset counts:
docs/usage/chat-controls-20261117.*. Owned app/relay/home cleaned; personal config
unchanged. Clipboard checks used only synthetic sentinel/data and preserved the
restored sentinel on Quit. Services left running, permissions unchanged.
Worker scopes released; Hermes ledger absent; approved baseline retained. Next:
user UAT of .4. Continuous privacy/minimum-OS/Intel/quarantine/IME gates remain open.

---

# Universal image tool calling completed — 2026-11-17

Delivery **0.1.0-uat.20261117.3** is staged under release/0.1.0-uat.20261117.3/
(app, ZIP, checksums). Native generate_images and selectable Structured JSON
fallback replace production phrase routing. Visible action instructions, required
shared/different scene mode, bounded validation/repair, captured provider replay
and queue/cancellation are implemented. Same-scene model variation found in .1
was corrected and real-model retested. Final .3 also corrects Settings guidance.

Final 382 tests / 52 suites and focused 56/11 pass; release build/package exit 0.
ZIP CRC/payload hashes and original/fresh-extract signatures pass. Real Qwen/SD:
seven-image core check passed exact singular, repeated story, different forest/
field and direct dog requests with unique seeds and preserved queued draft.
Final .3 native check passed exact story reference after an intervening text-only
prompt, and Structured JSON returned a story plus 2 different images without tools.
Settings protocol/policy visible. Evidence: docs/development/evidence/image-tools-20261115/report.md.

Measured task  + 3 worker counters: **19,152,862 tokens**, cutoff 2026-11-17T05:50:28.662Z;
later calls/final reply excluded. Subsets/actual counters: docs/usage/image-tools-20261117.json/CSV.
All owned apps/relay/homes cleaned; personal settings, clipboard and permissions
unchanged; real services left running. Worker scopes released; Hermes ledger
unavailable, prior approval audit preserved. Next: user UAT of .3. Production
privacy/minimum-OS/Intel/quarantine/IME acceptance gates remain open.

---

# Scene plans, queue and composer layout completed — 2026-11-15

Delivery **0.1.0-uat.20261115.8** is staged under
release/0.1.0-uat.20261115.8/ (app, ZIP, checksums).
All requested corrections are implemented: max16 images; direct subjects; story
context with separate scene prompts; visible deletable FIFO prompts while busy;
LLM provider labels; movable persisted composer divider. Different-scene system
instructions are visible in Settings. Queue content remains RAM-only.

Final serial **359 tests / 48 suites**, integration 70/5, focused 24/4 and release
build/package pass. ZIP CRC/payload hashes and original/fresh-extract signatures
pass. Delivery real Qwen/SD GUI completed dog images, queued butterfly story and
two different story scenes; four distinct seeds, deleted task never submitted,
newer draft retained. Native 80-point drag and 230-point restart restore pass.
Diagnostic .7 and actual failures/corrections are preserved in the report.

Evidence: docs/development/evidence/scene-queue-20261115/report.md and validation.json.
Measured GPT-6.1 Sol task +3 worker counters: **38,197,943 total tokens**
(37,996,928 cached input subset; 97,711 output), cutoff
2026-11-15T15:55:44.447Z; later coordinator work/final reply excluded. JSON/CSV:
docs/usage/scene-queue-20261115.*. Historical Hermes exports remain intact.

Owned apps/relay stopped, temporary home removed, personal settings unchanged;
real services left running. Worker scopes released; native Hermes ledger absent;
approval baseline preserved. Next: user UAT of .8. Prior production privacy,
minimum-OS/Intel, quarantine and real IME acceptance remain open.

---

# Short image follow-up fixed — 2026-11-15

Delivery **0.1.0-uat.20261115.6** is staged under
release/0.1.0-uat.20261115.6/ (app, ZIP, checksums).
The reported ant-story → “make 3 images” sequence is fixed. Bare explicit image
commands now use the latest completed answer and its original request; an
explicit “based on the story” suffix is unnecessary. Existing count/privacy/
cancellation boundaries are preserved.

Focused 17/4 and full serial 338/44 tests pass; release build/package, ZIP CRC/
payload hashes and original/fresh-extract signatures pass. Delivery native GUI
ran the exact two messages on real local Qwen/SD and retained three images with
one shared prompt hash and three distinct seeds. Evidence/checklist:
docs/development/evidence/implicit-image-20261115/report.md and validation.json.
Initial test macro compile issue and final passes retained honestly.

Owned app/relay stopped, temp home removed, personal settings unchanged, real
services left running. Worker scope released; Hermes ledger unavailable; approval
baseline preserved. Next: user UAT of this candidate. Prior production privacy/
minimum-OS/Intel/quarantine/IME acceptance gates remain open.

---

# Implicit image follow-up — in progress, 2026-11-15

User reports “write a story about an ant looking for home” then “make 3 images”
does not generate. Current parser requires explicit story/chat reference; short
counted command falls through to LLM text. implicit_image_followup worker owns
parser/regressions; coordinator owns docs, integration, real-local exact-sequence
check and packaged candidate. Existing approvals preserved; Hermes ledger absent.
Implementation not yet validated. Next: focused tests, real Qwen/SD GUI, release.

---

# Provider defaults and contextual images completed — 2026-11-15

Delivery **0.1.0-uat.20261115.5** is staged under
release/0.1.0-uat.20261115.5/ (app, ZIP, checksums).
User checklist/evidence: docs/development/evidence/contextual-batch-20261115/report.md
and validation.json. Exclusive per-type defaults, visible saved system prompts,
contextual prompt preparation and serial counted images are implemented.

Final 335 tests / 43 suites, focused memory/context 7/2, release build/package,
ZIP CRC/payload hashes and original/fresh-extract signatures pass. Native settings
checks cover selection exclusivity, Save/Cancel and restart. Delivery .5 real
Qwen/SD sequence produced 3 story + 1 chat + 2 chat images in one chat, using one
prompt per batch and six distinct seeds. Request hashes confirm visible saved
system instructions. The diagnostic retained-image reservation failure and lost
story-subject context were fixed and retested in delivery; report retains failures.

All owned apps/relay stopped; temporary home removed; personal settings unchanged;
real services left running. No workers active. Hermes ledger unavailable; approval
baseline and canonical definitions preserved. Next: user UAT of this candidate.
Production privacy trace, minimum macOS14/Intel, quarantine and IME gates stay open.

---

# Provider defaults and multiple contextual images — in progress, 2026-11-15

User authorizes exclusive chat/image default choices (Qwen/SD initially), visible
editable global/image-preparation system instructions, story/chat-to-image
preparation and counted image batches using one prompt and distinct seeds.
Core settings worker owns schema/defaults/selection/request global prompt;
settings UI worker owns controls; coordinator owns contextual routing, bounded
serial batches, validation, real-local-model checks and release documentation.
Hermes ledger unavailable; approval audit preserved. Implementation not yet tested.
Next: focused regressions, packaged real-local scenario checks, final candidate.

---

# Combined image requests and presentation completed — 2026-11-15

Delivery **0.1.0-uat.20261115.3** is staged under
release/0.1.0-uat.20261115.3/ (app, ZIP, checksums).
All four user requests are implemented and tested. Checklist/evidence:
docs/development/evidence/combined-image-20261115/report.md and validation.json.

Final full suite 323 tests / 40 suites passes; focused 9/3 and asset 12/1 pass.
Release build, packaging, ZIP CRC/payload hashes and original/fresh-extract
signatures pass. Actual local Qwen + Stable Diffusion generated the exact combined
ant-and-coffee request through the app. Real hi reproduction identified/fixed
leading answer newlines. Delivery native left-click open/close and Escape pass;
HTTP toggle absent from both editors. Earlier tap-gesture/helper issues and build
identities are retained honestly in the report.

All owned apps exited; personal settings unchanged; temporary home removed;
real services left running. No workers active. Hermes ledger unavailable; approval
baseline and requirement definitions preserved. Next: user UAT of this candidate.
Production privacy trace, minimum macOS14/Intel, quarantine and IME acceptance
remain open; this local UAT delivery does not close those gates.

---

# Combined image requests and presentation — in progress, 2026-11-15

User authorizes compact short replies, explicit prompt-then-image chaining,
RAM-only click-to-enlarge images and removal of the non-loopback HTTP option.
Real Qwen/SD loopback services are ready; actual Qwen hi reproduced two leading
answer newlines and the visible gap in candidate 0.1.0-uat.20261115.1.

Ownership: short_layout_image_viewer owns native text/transcript/image viewer;
http_option_removal owns URL/config/settings UI; coordinator owns chat-intent
orchestration, captured follow-up requests, real-model validation and docs/release.
Native Hermes tools unavailable; approval database remains intact. Current work
is not yet compiled or validated. Next: focused tests, actual app real-model flow,
release build/package checks, evidence and completion checkpoint.

---

# Provider controls and chat polish completed — 2026-11-15

Delivery **0.1.0-uat.20261115.1** is staged under
release/0.1.0-uat.20261115.1/ (app, ZIP, checksums).
All nine requested corrections/explanations are handled; checklist and evidence:
docs/development/evidence/polish-20261115/report.md and validation.json.

314 tests / 37 suites pass serially; final focused checks 5/2 pass. Release build,
packaging, original/fresh-extract signatures, ZIP CRC and payload hashes pass.
Packaged synthetic GUI verifies Qwen preview/test, additional Stable Diffusion
direct tests with distinct seeds, image-model prompt labels, chat selection,
300-line thoughts and white composer. Prior compile/assertion/timing failures
are retained in the evidence report, with actual corrections and final passes.

Personal settings and fixture unchanged; owned app/mock stopped and temporary
home removed. No workers remain active. Hermes ledger unavailable; approval
baseline preserved. Next: user UAT of this candidate. Production privacy tracing,
minimum macOS 14/Intel, quarantine and real-provider/IME acceptance remain open.

---

# Provider controls and chat polish — in progress, 2026-11-14

Latest UAT feedback authorizes tighter thought spacing, captured image-prompt
labels, fresh image seeds, working selected-provider previews/tests, a taller
system prompt, identical icon/name chat selection and a white composer. HTTP
opt-in behavior is unchanged; its meaning was explained to the user.

Ownership: image_seed owns request/image snapshot/seed changes;
provider_test_controls owns settings UI and synthetic test runner; coordinator
owns transcript/sidebar/composer integration, documentation and validation.
Implementation is in progress, not yet compiled or tested. Next: focused checks,
release build, isolated native GUI checks, then a new local candidate.
Hermes ledger unavailable; approval audit and historical evidence preserved.

---

# Chat usability revision completed — 2026-11-14

Delivery **0.1.0-uat.20261114.9** is staged under
release/0.1.0-uat.20261114.9/ (app, ZIP, checksums). All user-requested items are
implemented; the completed request checklist and actual checks are recorded in
docs/development/evidence/usability-20261114/report.md and validation.json.

309 tests / 35 suites passed; final Unicode export checks 3/1 passed. Release
build, ZIP CRC/payload hashes, original and fresh-extract signatures and docs
checks passed. Synthetic GUI checked visible grey 300-line thoughts, exact text
menus, prompt/reply image generation, HTML/text exports, preference Save, image
selection inheritance, labels and sidebar context actions. GUI found/fixed blank
lazy-layout and OS Services-menu issues before delivery. The report identifies
which candidate each GUI check used; delivery adds the tested filename byte bound.

Personal settings unchanged. Temporary home contained only explicitly saved
settings; all owned GUI processes/server exited, port closed, temp data removed.
No workers remain active. Native Hermes ledger unavailable; approval audit intact.
Next: user UAT of this app. Full production privacy trace, minimum macOS 14/Intel,
quarantine and real IME/operator acceptance remain open; not claimed complete.

---

# Chat usability revision — in progress, 2026-11-14

User authorized compact chat layout, visible grey thoughts with a hide preference,
smooth streaming, selected-text actions, reply image actions, provider inheritance
and per-chat image selection, labeled settings, and explicit offline HTML exports.
Scope amendment: docs/SPEC.md, final section. No automatic history is authorized.

Active ownership: uat_core owns core settings/chat/image behavior; uat_text owns
native selection/transcript; uat_settings owns settings UI. Coordinator owns chat
layout, export/save integration, docs, integration tests and packaged verification.
Native Hermes ledger tools unavailable; native Codex workers and these checkpoints
record work without modifying its approval database.

Current: worker changes integrated; 51 focused checks in six suites passed
(exit 0), including exact selected-text image prompts, historical regeneration,
provider inheritance, settings Save/Cancel and offline export safety. Earlier
compile/test corrections are retained in validation logs. Full regression is
running; next release build, synthetic GUI checks and a new local candidate. Production acceptance remains open for prior host/trace gaps.

---

# Provider startup fix — 2026-11-14

Candidate **0.1.0-uat.20261114.3** fixes legacy Mock-only startup: missing Local
Qwen and Stable Diffusion are available in memory immediately; saved settings
remain intact. One Add Provider menu replaces the local-only button.
Packaged GUI list/menu/New Chat Qwen selection and Cancel passed with a temporary
Mock-only fixture; fixture/personal config unchanged and original PID exited.
Full suite 291 tests/31 suites, focused 15/4, release build, signatures and docs
checks passed. Evidence: docs/development/evidence/provider-startup-20261114/report.md.
No workers remain. Next: user UAT on release/0.1.0-uat.20261114.3/ForgetfulChat.app.
Prior production acceptance gaps remain open; no full privacy trace was run.

---

# Icon checkpoint — 2026-11-14

Selected silver eraser icon added as transparent PNG in img and displayed in
README. Packager generates/embeds ICNS and CFBundleIconFile. New local candidate
0.1.0-uat.20261114.2 preserves the earlier UAT package. Release build, 285 tests
in 30 suites, alpha/ICNS/bundle/ZIP checks and fresh-extract signature passed.
Evidence: docs/development/evidence/icon-20261114/report.md.
GUI launch and full production acceptance were not rerun. No workers remain.
Next: user review of the selected icon in the new bundle.

# Current UAT checkpoint — 2026-11-14

The user-authorized UAT changes are complete. Candidate **0.1.0-uat.20261114.1**
is staged locally under release/0.1.0-uat.20261114.1/ (app, ZIP and SHA-256).
Provider list/detail, typed Add Provider, bundled local presets and native SD
adapter are implemented. Exact butterfly description → conversational image
flow passed live on the packaged executable. Full suite 285 tests / 30 suites,
release build, archive/signature checks, fresh-extract launch and named GUI
checks passed. Personal config unchanged; temporary settings saved mode 0600;
original GUI PID exited. Evidence: docs/development/evidence/uat-20261114/.

No workers remain active. Next: user UAT feedback. Full production acceptance,
continuous fs_usage trace, macOS 14/Intel and actual quarantine tests remain open.
Older inventory and recorded partials remain historical evidence for their old
candidate. Hermes native ledger tools are unavailable in Codex; no approval hash
or external ledger was edited. The following is the preserved earlier history.

---

# Current progress

<!-- qwenbuilder:progress:v2 -->

Last updated: **2026-11-14 03:59:45+03:00**

Timezone: Europe/Moscow. Dates include the UTC offset.

Specification: **Approved for implementation**.
Checkpoint freshness: **recorded; see its date below**.
Estimated completion: **36%** (weighted estimate).
Requirements: 18 total; 0 planned; 13 in progress; 4 implemented, awaiting verification; 1 verified.

## Latest recorded activity

2026-11-14 03:59:45+03:00 — turn end

Agent turn completed. Project readiness remains governed by the recorded requirements, checks, and release status.

## Recorded worker assignments

These are durable ownership/review states, not proof of a live process. Native worker status is authoritative after interruption.

- No pending recorded assignments.

## Last detailed checkpoint

Recorded: 2026-11-14 03:59:18+03:00

Reconciliation checkpoint for the pass-9 late completion notice. The report from deleg_22df87fe is fully consistent with the evidence already reviewed and integrated before the notice arrived (the ledger state was 'integrated' by the time this notice landed): PANEL_PRESS_OK title=Save, exit 0, attempt_count 1, 184.136 s single run under the 600-s timeout, fresh receipt and 402,840-byte dump, protected pass-4 receipt byte-identical, corrected validator clean, no rerun. With this notice, every delayed completion for the probe series (passes 4, 5, 6, 7, 8, 9) has been reconciled against the ledger and logged. Nothing to dispatch or correct: the 03:49:30 final checkpoint remains authoritative; the operator checklist is unchanged; release acceptance stays open.

## Completed work

- Reconciled the pass-9 late completion notice (deleg_22df87fe / t-save-panel-probe-20261114a): ledger state 'integrated', worker ended; the report matches the coordinator-verified evidence item for item (4/4 preflight pins, sole compile and sole run exit 0, 600-s timeout, 184.136 s run, one launch, eight driver steps, one press recorded verbatim as PANEL_PRESS_OK title=Save exit 0, fresh receipt and 402,840-byte dump, pass-4 receipt byte-identical, corrected post-run validator clean, no rerun or further edits). All six delayed completion notices (passes 4-9) are now reconciled; the ledger reports no pending durable worker assignments.

## Current work

- Unattended goal complete as of the 03:49:30 final checkpoint: no live worker, no runnable approved task, release acceptance open for the operator checklist.

## Checks and results

- builder_project wait_worker t-save-panel-probe-20261114a -> state 'integrated', worker_ended true, handoff docs/development/handoffs/t-save-panel-probe-20261114a.json.
- Report cross-checked against already-recorded verification (run check 20261114-030722 read directly; receipt fields read directly; probe-panel.py lines 24-28 read directly; preflight/validator check ids 20261114-030512 and 20261114-031604): zero discrepancies.
- Ledger notice: 'No pending durable worker assignments' - all six late notices (passes 4-9) reconciled.

## Blockers / user actions

- None reported in this checkpoint.

## Next steps

- Operator checklist unchanged (release acceptance stays open): bundle-ID decision; matrix expectation alignment (API-05 302, ERR-01 401, ERR-02 503, ERR-03 429); SAVE-D rerun decision; optional pass-9 receipt metadata cleanup; stale usage exports; macOS 14.0/Intel hosts; root fs_usage trace; UI-04/06/08, PRIV-06, REL-04.

## Recent recorded events

Latest 20 events, newest first. Each entry is complete; the root [development log](../../DEVLOG.md) retains earlier history.

### 2026-11-14 03:59:45+03:00 — turn end

Agent turn completed. Project readiness remains governed by the recorded requirements, checks, and release status.

### 2026-11-14 03:59:18+03:00 — checkpoint

Reconciliation checkpoint for the pass-9 late completion notice. The report from deleg_22df87fe is fully consistent with the evidence already reviewed and integrated before the notice arrived (the ledger state was 'integrated' by the time this notice landed): PANEL_PRESS_OK title=Save, exit 0, attempt_count 1, 184.136 s single run under the 600-s timeout, fresh receipt and 402,840-byte dump, protected pass-4 receipt byte-identical, corrected validator clean, no rerun. With this notice, every delayed completion for the probe series (passes 4, 5, 6, 7, 8, 9) has been reconciled against the ledger and logged. Nothing to dispatch or correct: the 03:49:30 final checkpoint remains authoritative; the operator checklist is unchanged; release acceptance stays open.

Completed:
- Reconciled the pass-9 late completion notice (deleg_22df87fe / t-save-panel-probe-20261114a): ledger state 'integrated', worker ended; the report matches the coordinator-verified evidence item for item (4/4 preflight pins, sole compile and sole run exit 0, 600-s timeout, 184.136 s run, one launch, eight driver steps, one press recorded verbatim as PANEL_PRESS_OK title=Save exit 0, fresh receipt and 402,840-byte dump, pass-4 receipt byte-identical, corrected post-run validator clean, no rerun or further edits). All six delayed completion notices (passes 4-9) are now reconciled; the ledger reports no pending durable worker assignments.

Current:
- Unattended goal complete as of the 03:49:30 final checkpoint: no live worker, no runnable approved task, release acceptance open for the operator checklist.

Verification:
- builder_project wait_worker t-save-panel-probe-20261114a -> state 'integrated', worker_ended true, handoff docs/development/handoffs/t-save-panel-probe-20261114a.json.
- Report cross-checked against already-recorded verification (run check 20261114-030722 read directly; receipt fields read directly; probe-panel.py lines 24-28 read directly; preflight/validator check ids 20261114-030512 and 20261114-031604): zero discrepancies.
- Ledger notice: 'No pending durable worker assignments' - all six late notices (passes 4-9) reconciled.

Blockers:
- None reported.

Next steps:
- Operator checklist unchanged (release acceptance stays open): bundle-ID decision; matrix expectation alignment (API-05 302, ERR-01 401, ERR-02 503, ERR-03 429); SAVE-D rerun decision; optional pass-9 receipt metadata cleanup; stale usage exports; macOS 14.0/Intel hosts; root fs_usage trace; UI-04/06/08, PRIV-06, REL-04.

### 2026-11-14 03:57:52+03:00 — turn start

Agent turn started; review the current checkpoint and record new decisions, work, results, and next actions before finishing.

### 2026-11-14 03:57:51+03:00 — turn end

Agent turn completed. Project readiness remains governed by the recorded requirements, checks, and release status.

### 2026-11-14 03:52:10+03:00 — checkpoint

Final reconciliation checkpoint. The pass-8 late completion notice (deleg_0d327c50) confirmed what the ledger already held: state 'integrated', worker ended, report consistent with the reviewed handoff and evidence. With this, every one of the five delayed completion notices (passes 4, 5, 6, 7, 8) has been reconciled against the ledger and logged; the ledger now shows no pending durable worker assignments. Nothing new to dispatch or correct: the 03:49:30 final checkpoint remains authoritative (pass 9 integrated with PANEL_PRESS_OK, SAVE diagnosis closed, RESUME.md operator checklist in place). No action needed from the user beyond the existing operator checklist; release acceptance stays open.

Completed:
- Reconciled the final late completion (pass 8, deleg_0d327c50 / t-save-panel-probe-20261113g): ledger state 'integrated', worker ended; report matches the previously reviewed evidence (4/4 preflight pins, three corrected blocks compiled, single 400-s run, Save-panel AX tree captured, FileExistsError at receipt creation, protected pass-4 receipt preserved, no rerun, no residual processes). All five late notices (passes 4-8) are now reconciled and the ledger reports no pending durable worker assignments.

Current:
- Unattended goal complete as of the 03:49:30 checkpoint: no live worker, no runnable approved task, release acceptance open for the operator checklist.

Verification:
- builder_project wait_worker t-save-panel-probe-20261113g -> state 'integrated', worker_ended true, handoff docs/development/handoffs/t-save-panel-probe-20261113g.json.
- Report cross-checked against recorded pass-8 evidence: preflight 4/4 pins matched, three blocks compiled, one run with AX tree capture, FileExistsError receipt collision, pass-4 receipt preserved, no rerun, clean process state - all consistent.
- Ledger notice: 'No pending durable worker assignments' - confirms zero active or pending workers.

Blockers:
- None reported.

Next steps:
- Operator checklist unchanged (release acceptance stays open): bundle-ID decision; matrix expectation alignment (API-05 302, ERR-01 401, ERR-02 503, ERR-03 429); SAVE-D rerun decision; optional pass-9 receipt metadata cleanup; stale usage exports; macOS 14.0/Intel hosts; root fs_usage trace; UI-04/06/08, PRIV-06, REL-04.

### 2026-11-14 03:50:44+03:00 — turn start

Agent turn started; review the current checkpoint and record new decisions, work, results, and next actions before finishing.

### 2026-11-14 03:50:42+03:00 — turn end

Agent turn completed. Project readiness remains governed by the recorded requirements, checks, and release status.

### 2026-11-14 03:49:30+03:00 — checkpoint

Unattended work is closed out. Final state: pass 9 of the single-launch save-panel probe is integrated and the series is complete — the probe ran once (184.136 s, exit 0) with fresh artifact paths and recorded the press that pass 8 lost: PANEL_PRESS_OK title=Save, exit 0, attempt_count 1. Preflight pins 4/4 matched before edits, only the three authorized one-line constants changed, the protected pass-4 receipt stayed byte-identical (9dd3b7d5...), and the corrected teardown/manifest validator (20261114-031604 exit 0) confirmed no processes, temp roots, crash reports or protected deltas; scope audit clear. This closes the SAVE panel diagnosis: the panel path works end-to-end on the pinned candidate, so the five partial SAVE-D panel scenarios were orchestration bugs (Send pressed before the assistant-canary wait), not product defects; their recorded statuses are preserved. All nine probe passes are now integrated (4-7 partial/stops, 8 partial with press result unavailable, 9 complete); no probe rerun is authorized or needed. Every remaining item is operator-only: bundle-ID decision, matrix expectation-alignment decision before any matrix rerun, SAVE-D scenario rerun decision, optional pass-9 receipt metadata cleanup, stale usage exports, macOS 14.0/Intel hosts, root-gated fs_usage trace, and UI-04/06/08, PRIV-06, REL-04 (Gatekeeper). Release acceptance remains open until the operator run.

Completed:
- Pass 9 (t-save-panel-probe-20261114a, deleg_22df87fe) reviewed and integrated: state 'integrated', scope audit clear. It ran the patched probe once with fresh artifact paths and recorded the missing press result: PANEL_PRESS_OK title=Save, exit_code 0, attempt_count 1, exactly_one_attempt true. Direct coordinator verification: run check 20261114-030722-python3-67180192.json read (exit_code 0, status passed, timed_out false, 184.136s, exact command); probe-panel.py lines 24/27/28 read (the three authorized constant replacements and nothing else reported changed); fresh receipt fields read (outcome completed, stop_reason null, candidate_match/final_match true, py_compile_exit_code 0).
- SAVE panel diagnosis closed: the panel path works end-to-end on the pinned candidate with fixed orchestration; the five partial SAVE-D panel scenarios are established as orchestration bugs, not product defects. Their ledger statuses are preserved as recorded (reruns after receipt append require new authorization).
- RESUME.md updated: stale 'one worker live' opening replaced with the final probe-series state; open-items section expanded into the operator checklist (bundle-ID, matrix expectation alignment, SAVE-D rerun decision, optional pass-9 receipt metadata cleanup, stale usage exports, macOS 14.0/Intel hosts, root fs_usage, UI-04/06/08, PRIV-06, REL-04).
- Worker reconciliation complete: pending handoff list held only pass 9 (now integrated); delayed late-completion notices for passes 4-7 were each checked against the ledger as state 'integrated', worker ended, and logged. NEXT_TASK.json holds only the completed inventory milestone. No runnable approved task remains.

Current:
- Unattended goal complete: no live worker, no runnable approved task. Candidate 0.1.0-dev.20261112 and its ZIP remain available for user testing; release acceptance stays open for the operator run.

Verification:
- builder_project wait_worker/integrate for t-save-panel-probe-20261114a -> state 'integrated', scope audit clear (0 unexpected paths).
- docs/development/checks/20261114-030722-python3-67180192.json read: exit_code 0, status passed, timed_out false, duration 184.136 s, exact command 'python3 docs/development/evidence/save-smoke/20261113b-panel-probe/probe-panel.py 0'.
- probe-panel-20261114a.json read: outcome 'completed', panel_press.attempt_count 1, record exit_code 0, exactly_one_attempt true, verbatim stdout ending 'PANEL_PRESS_OK title=Save', stop_reason null.
- probe-panel.py lines 24-28 read: ASSIGNMENT_ID t-save-panel-probe-20261114a, RECEIPT_PATH/AX_DUMP_PATH fresh names; other lines unchanged per handoff.
- Worker-recorded hashes (terminal/execute_code are Luna-owned in cloud mode): preflight check 20261114-030512 exit 0 (4/4 pins), post-edit script 518cad9c..., receipt 5bee04fe..., dump c08967b2..., pass-4 receipt unchanged at 9dd3b7d5... per corrected validator 20261114-031604 exit 0.
- Late completions for passes 4-7 each reconciled via wait_worker: state 'integrated', worker_ended true; NEXT_TASK.json read: only the completed inventory milestone.
- RESUME.md patched in two places (opening state, operator checklist) — both diffs verified applied.

Blockers:
- No unattended path remains: every remaining item is an operator-only decision or an explicitly deferred human check (release acceptance stays open).

Next steps:
- Operator checklist (release acceptance stays open): (1) decide SPEC §11 bundle identifier (T-BUNDLE-ID-DECISION); (2) decide matrix expectation alignment for API-05 302 / ERR-01 401 / ERR-02 503 / ERR-03 429 vs expected 200 before any authorized matrix rerun; (3) decide whether to rerun the five partial SAVE-D panel scenarios under a fresh temporary home with new receipts; (4) optionally authorize metadata-only cleanup of probe-panel-20261114a.json legacy command_shape label and temp flags; (5) refresh stale usage exports (custom, openai-codex) at next authorized rebuild; (6) arrange macOS 14.0/Intel hosts for REL-03; (7) arrange a root session for the continuous fs_usage trace (PRIV-03); (8) run operator-only UI-04/06/08, PRIV-06 and REL-04 (Gatekeeper).
- No further unattended dispatch is warranted: every approved task is integrated or blocked on one of the operator items above.

### 2026-11-14 03:47:00+03:00 — artifact change

Updated docs/development/RESUME.md; detailed checkpoint and relevant requirement status need reconciliation. File creation is not test evidence.

### 2026-11-14 03:47:00+03:00 — artifact change

Updated docs/development/RESUME.md; detailed checkpoint and relevant requirement status need reconciliation. File creation is not test evidence.

### 2026-11-14 03:44:53+03:00 — snapshot

Progress: 36% (estimate); verified 1/18 requirements; recorded input/output tokens: 825379518/21875279; model totals: Qwen3.8-27B-U-MLX-8bit:no-mtp: incomplete; gpt-6-luna: incomplete; gpt-6.1-sol: 44949783; active execution 836312s. Usage may exclude in-flight requests.

### 2026-11-14 03:37:08+03:00 — workflow

Task t-save-panel-probe-20261114a is integrated.

- Preflight check 20261114-030512-python3-57b6660f exit 0: all four pins matched before any edit (candidate 7ca2c510..., driver 765a0211..., pre-edit script ae57806d..., pass-4 receipt 9dd3b7d5...).
- Three one-line constant replacements verified on disk: probe-panel.py lines 24/27/28 read directly (ASSIGNMENT_ID, RECEIPT_PATH, AX_DUMP_PATH all updated); no other lines reported changed.
- Sole py_compile 20261114-030716-python3-de33edab exit 0 (handoff verification).
- Sole run check 20261114-030722-python3-67180192.json read directly: exit_code 0, status passed, timed_out false, duration 184.136s, exact command 'python3 docs/development/evidence/save-smoke/20261113b-panel-probe/probe-panel.py 0'.
- New receipt probe-panel-20261114a.json read directly: outcome completed, panel_press.attempt_count 1, record exit_code 0, exactly_one_attempt true, stdout verbatim 'WAIT save panel\nWAIT panel button Save\nPANEL_PRESS_OK title=Save\n', driver_steps step 8, read_only_checks candidate_match/final_match true, py_compile_exit_code 0, stop_reason null.
- Corrected teardown/manifest validator 20261114-031604-python3-98590037 exit 0: no owned processes, no temp roots, no crash reports, zero protected-manifest delta (pass-4 receipt byte-identical).
- Scope audit clear: 0 unexpected paths; only the three declared files plus the ledger handoff were written.
- Coordinator note: builder_project check/terminal/execute_code are Luna-owned in cloud mode, so hash values are the worker-recorded ones from its saved checks, cross-consistent within the evidence chain.

### 2026-11-14 03:37:08+03:00 — development

Worker task t-save-panel-probe-20261114a: integrated; durable handoff: docs/development/handoffs/t-save-panel-probe-20261114a.json.

### 2026-11-14 03:34:05+03:00 — tool failure

Tool builder_project failed (tool_error). Inspect the native result and recover without discarding work.

### 2026-11-14 03:30:22+03:00 — tool failure

Tool execute_code failed (blocked). Respect the restriction; inspect the result and use the supported recovery path.

### 2026-11-14 03:23:50+03:00 — turn start

Agent turn started; review the current checkpoint and record new decisions, work, results, and next actions before finishing.

### 2026-11-14 03:23:42+03:00 — turn end

Agent turn completed. Project readiness remains governed by the recorded requirements, checks, and release status.

### 2026-11-14 03:23:28+03:00 — checkpoint

Delayed native completion for pass 7 (deleg_c7518dbe) reconciled: task already 'integrated', worker ended, report consistent with the recorded partial handoff (preflight 4/4 pins matched, PATCH 1 old block not found, stop rule honored before any further patch/compile/launch/press, no evidence files modified). The structural diagnosis from its recorded lines 555-605 (dump step uses driver_steps step 7 with subprocess.run(timeout=20) and a for-else, not the flat block the issued patch targeted) is exactly what the pass-8 corrected replacements were written against, and pass 8 applied them successfully. Pass 9 (t-save-panel-probe-20261114a, deleg_22df87fe) remains the only active worker. Release acceptance stays open.

Completed:
- Reconciled the delayed native completion of pass 7 (deleg_c7518dbe / t-save-panel-probe-20261113f): ledger state 'integrated', worker ended; report matches the recorded handoff (all four corrected pins matched, PATCH 1 old block absent so the worker stopped before PATCH 2-4, compile, launch, and press; probe-panel.py, probe-panel.json, ax-dump-panel.txt unchanged; the file-mutation verifier failure is the blocked PATCH 1 itself). No action needed.

Current:
- Waiting on pass-9 probe worker deleg_22df87fe (t-save-panel-probe-20261114a): single run with fresh receipt path to record the panel-press outcome.

Verification:
- builder_project wait_worker t-save-panel-probe-20261113f -> state 'integrated', worker_ended true, handoff path confirmed.
- Report values cross-checked against recorded pass-7 evidence: 4/4 pins matched, PATCH 1 block absent, no edits or runtime actions, three evidence files unchanged - all consistent.

Blockers:
- Pass-9 worker running in background (deleg_22df87fe); its handoff must be reviewed and integrated before the final checkpoint.

Next steps:
- On pass-9 completion: read docs/development/handoffs/t-save-panel-probe-20261114a.json, verify the new receipt JSON (attempt_count 1, press record with exit_code and PANEL_PRESS_OK/FAIL verbatim), pass-4 receipt byte identity, teardown, and check exits; then integrate with scope_review if RESUME.md touched.
- Then save the final checkpoint: no runnable approved task, no active worker, and the operator-only handoff checklist (UI-04/06/08, PRIV-06, REL-04 Gatekeeper, root fs_usage trace for PRIV-03, bundle-ID decision, macOS 14.0/Intel hosts, stale usage exports) with prerequisites; keep release acceptance open.

### 2026-11-14 03:21:01+03:00 — workflow

Worker exit recorded; returned evidence awaits review.

### 2026-11-14 03:21:01+03:00 — worker stop

Worker finished with status completed; elapsed 988s. Parent must inspect changes and verification evidence.

[Specification](../SPEC.md) · [Requirements and verification](../requirements-and-tests.md)
