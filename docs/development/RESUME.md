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

# 2026-11-28 — Codex instruction applicability clarified

User explicitly authorized Codex to ignore QwenBuilder directives and requested
this clarification before implementation. AGENTS.md now scopes QwenBuilder and
Hermes procedures to their explicitly selected workflow; Codex works directly
with available tools while retaining all shared project standards and release
checks. Historical approval and evidence remain unchanged.

Next: implement the requested speech Pause/Stop, Voice Mode mute and longer
listening settings, default-1 temperature, unified supported thinking levels with
a saved chat dropdown, icon help audit, and a new UAT with an additional guide
screenshot. Preserve existing guide screenshots.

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

# Current restart note — 2026-11-24: image and TTS controls

All four follow-up requests are implemented in **0.2.3-uat.20261124.1**, under
`release/0.2.3-uat.20261124.1/`. A saved1–99/default99 image limit supplies the
actual model instruction/schema/captured parser, overriding stale count claims.
Distinct prompt batches explicitly retain original elapsed time; tone rewinds
before each play. TTS grouping1–8/default2 reduces request boundaries while Voice
Mode keeps an early first sentence. Explicit bounded voice-list GET and selection
preserve current/manual voice; new fields obey Save/Cancel.

Core491/72, focused58/6, release build/package, fresh-extract signatures/modes/CLI
help/12 hashes/ZIP CRC pass. Exact native GUI edits99→20, observes grouping and
lists [M1,F1] while retaining F1. Cancel preserves settings; normal Quit and4297
trace rows pass; temp home has zero new files/canary hits. All owned apps/relays/
temporary homes are cleaned; no workers or implementation tasks remain.
[Actual evidence](evidence/controls-20261124/report.md).
ZIP SHA256: `e37f4f7a72296a03f360d526b342b603fb6d303e284278d966b03e6b30e15590`.

No real private settings were read or changed. Real-provider voice-list support,
subjective pause/beep listening and historical full privacy/UI/IME/physical-mic/
minimum-OS/Intel/quarantine/notarization gates remain open. Local ad-hoc candidate.

---

# Current restart note — 2026-11-24: image/audio memory correction

Candidate **0.2.2-uat.20261124.2** is packaged under
`release/0.2.2-uat.20261124.2/`. Maximum image count is99 in schema, validation,
repeats and built-in policy. Exact old built-in instructions upgrade on decode;
custom text stays. Image pixel memory is admitted from actual metadata just
before decode. Audio stages encoded-transfer and playback leases, avoiding
96 MiB playback plus network scratch overlap. Capture admission checks Stop/
generation before recording. Default256 MiB and all safety caps remain unchanged.

Full core485/71, focused71/10 and final overlap3/1; release build/package and
fresh-extract signatures/modes/CLI help/12 hashes/ZIP CRC pass. Exact packaged
native GUI completed a1024px image for a512px request during speech playback;
Stop/late response/normal Quit and3861 trace rows pass. Temp home unchanged,
zero new files/canary hits, no physical capture or clipboard mutation. Earlier
voice timeout and GUI fixture/selector/cleanup failures are preserved in the
[report](evidence/audio-image-memory-20261124/report.md). All owned apps, relays
and temporary homes are cleaned; no workers or implementation tasks remain.

ZIP SHA256:
`d06f1f5615dd1405e441c58e5eaaac7f8124cb57d8f0855f51ad65fa4673d9ae`.
CLI and agent guide locations were answered directly; no new setup workflow was
added. Historical full privacy/UI/IME, physical microphone/Voice Mode, macOS14/
Intel, quarantined launch and notarization gates remain open. This is a local
ad-hoc candidate, not a public release. Real high-resolution99-image batches may
still reach the configured memory allowance; no unlimited-memory promise is made.

---

# Current restart note — 2026-11-24

All seven user-requested settings/speech/image follow-ups are implemented directly
in Codex, as explicitly authorized. Candidate **0.2.2-uat.20261124.1** is packaged
in `release/0.2.2-uat.20261124.1/`. Full core481/70 and focused21/5, release
build/package, shipped CLI13 checks, synthetic native Settings/audio flow and
fresh-extract signatures/modes/12 hashes/ZIP CRC pass. Same-binary trace has4025
rows and normal Quit; historical trace-wrapper root mismatch is preserved and
reconciled without rerun. No workers or owned app processes remain. Existing
changes and previous releases were preserved; personal settings were untouched.

Read the [report](evidence/settings-followup-20261124/report.md) and
[agent configuration guide](../configuration.md). The archive SHA256 is
`5240690a0f06c7ba967187d2f0eb93b7cb31d445b2f43a8d7a1ae2cdc7b7d3fd`.
The original intermittent live-provider image error was not reproduced; the
requested-size decode-cap failure path has a passing regression. Subjective tone
audibility and full Open/Save-panel transfer were not separately operator-rated.
No implementation work is pending for this request. The next useful operator
check is to try the candidate against the affected image provider and listen to
the completion tone. Historical full privacy/UI/IME, physical microphone, minimum
OS/Intel, quarantine and notarization gates below remain open; this is a local
ad-hoc-signed candidate, not a public release.

---

# Current restart note — 2026-11-22

## Completed transcript/Voice Mode corrections

Local release **0.2.1** is ready under `release/0.2.1/`. Full core 474 / 69,
final audio 14 / 1 and selection 17 / 3, release build, packaged audio/selection trace
and final three-turn native scrolling GUI pass. The final app payload exactly
matches both passing GUI builds. Read the
[validation report](evidence/followup-20261122/report.md). All worker leases are
released; no unattended implementation work remains for this follow-up.
Archive SHA-256: `7aaee3c2bc45c83f16d005ecb54a7896621dfcfd741e4b2386729b6a850a4f66`.
Physical microphone conversation and historical privacy/UI/IME/minimum-OS/Intel,
quarantine/notarization gates remain open. For the physical check, open 0.2.1,
select the private STT/TTS profiles, say a synthetic phrase in Dictate and Voice
Mode, queue a second utterance during generation, and verify early/chunked speech
and Stop without recording files. Use controlled audio input/operator evidence;
never capture ambient personal speech as a fixture.

## Audio 0.2.0 status

Audio implementation is complete on `codex/audio-support`: 23 focused audio
checks and the full 463-test / 68-run core wrapper pass. Release build and direct
synthetic production-client TTS → STT pass. Candidate 0.2.0-uat.20261121.1 passes
fresh-extract signatures/modes/hashes and the packaged GUI/trace run, including
normal Quit (PID 13923; 3,487 trace rows). Two verified audio profiles were added
to the real private settings via FileConfigRepository; existing non-audio
settings were preserved. No credentials are distributed.

Final **0.2.0** is packaged and verified: full core 463/68, live audio and exact
fresh-extracted GUI/trace pass (PID 14537; 3,479 rows; normal Quit). Archive
SHA-256: `316e1047cb06c6f24c3882101a8ba7523efc95412ab5f54b924de6e1ca2fb896`.
App/ZIP are under `release/0.2.0/`. Read the
[audio checkpoint](audio-status.md) and [validation report](evidence/audio-20261121/report.md).
All worker ownership is released after a real usage limit; root continues
sequentially. Product source is frozen. Physical microphone/real Voice Mode,
full privacy/UI/IME, macOS 14, Intel, quarantine and notarization remain open.

## Prior 0.1.0 snapshot

Current versioned package: **0.1.0**, packaged on macOS 26.7.1 (25G241), arm64,
with Apple Swift 6.4. The app is ad-hoc signed and not notarized. Its version
and archive no longer carry the UAT suffix, but the package itself says it is
not a notarized public distribution. Nothing has been published. The behavior
contract is
[the specification](../SPEC.md); the approved-scope and authorization history
remains in SPEC §12 and its dated amendments.

The package command rebuilt release and created `release/0.1.0`; the preceding
full core run passed 440 tests in 65 isolated runs. Fresh `ditto` extraction
preserved mode 0755; strict signature verification passed; LaunchServices
opened the exact extracted 0.1.0 bundle for five seconds before SIGTERM exit.
The temporary home stayed empty. Archive SHA-256:
`28a97c004cb685ae56bdd7795f166f0efa0fe0837bd4e8db791a30cb3e24e147`.
See the [release validation report](evidence/release-validation-20261121/report.md).

The privacy harness and operator evidence were expanded for PRIV-02 through
PRIV-06 on exact UAT .20.5 with synthetic settings and content. Coverage now
includes app-facing 401/500 and echo errors, two oversized download forms,
explicit saves, normal quit confirmation, force quit during streaming,
clipboard ownership and explicit browser handoff. These cases remain partial;
attachment submission, tagged thoughts, successful asset Save, failed Save
targets, force quit during decode/settings write, credential forwarding and
the full UI/IME matrix are still open. The 0.1.0 package has a newly built
Mach-O hash and did not get an exact-binary privacy rerun. See [privacy
follow-ups](../testing/privacy.md) and the [release report](evidence/release-validation-20261121/report.md).

The .20.3 follow-up removes the New Chat startup focus effect, aligns the
composer separator's appearance and resize cursor with native split dividers,
and explains that completed tok/s averages this response. Focused composer and
status tests pass, and the synthetic loopback GUI confirms the divider drag and
the exact response-specific status help. Release package, ZIP CRC, payload hashes
and original/fresh-extract signatures pass; archive SHA-256 is
`64de2dd3f7a211719f4727b31c2f448aeb55fb359adbe3af83ebee578b953a67`. The full
core command exited 0 without a final run summary, so it is not counted as a full
suite pass. See [the UI follow-up report](evidence/interface-followup-20261120/report.md).

Recent scoped evidence for .20.2:

- Focused resolution/action checks passed 42 tests / 3 suites. The final unfiltered core run returned exit 0 but ended without a final run summary (421 completed tests, 56 suites passed, four tests still marked started); it is not counted as a full-suite pass.
- The final packaged GUI showed Provider default for blank and zero input and no Available image resolutions field. Real chat generation through both local image models returned default 512×512 and explicit 1024×512 images. A Stable Diffusion 25-step custom-size attempt reached the 120-second first-byte deadline; the synthetic-profile 8-step retry passed.
- Release build/package, ZIP CRC, 10 payload hashes and packaged signature passed. The app was ad-hoc signed and is not notarized.
- Details and remaining gates: [the .20.2 report](evidence/image-resolution-20261120/report.md).

The current app model, workflows, settings, persistence boundary and build
commands are described in [SPEC §§1–11](../SPEC.md), with wire-level behavior in
[provider-api.md](../provider-api.md). Historical changes and evidence are kept
in [PROGRESS.md](PROGRESS.md), the earlier [development log](../../DEVLOG.md),
the dated reports, and the [requirements register](../requirements-and-tests.md).

## Remaining release gates

- Obtain a Developer ID Application signing identity and notarization setup;
  only the self-signed `SecretChat Development` identity is available here.
- Complete the privacy matrix on the 0.2.0 binary before any public
  release; R-12 remains in progress.
- Complete the applicable acceptance/UI matrix with per-case evidence.
- Run the privacy protocol on the actual app, including force quit and explicit
  save/cancel scenarios; report OS-visible limits separately from app-controlled
  traces.
- Verify IME behavior in the actual GUI.
- Verify macOS 14 runtime behavior. Validate Intel separately before making an
  Intel/universal support claim.
- Test the actual quarantined download and first launch on supported macOS.
- Update existing requirement IDs with the dated build/OS, actual outcome and
  evidence artifact. Do not mark a requirement verified from component tests
  alone.

Privacy procedures and prerequisites are in [privacy.md](../testing/privacy.md);
case expectations are in [acceptance.md](../testing/acceptance.md). The current
protocol is a plan, not proof that these gates passed.

## Repository commands

```sh
sh scripts/build.sh
sh scripts/build.sh -c release
sh scripts/test-core.sh
python3 scripts/check_docs.py
python3 scripts/package_release.py --version <new-version>
```

Use a new package version; the packager preserves existing version directories.
A docs-check pass checks documentation consistency only. Follow
[CODING_STANDARDS.md](../../agents/CODING_STANDARDS.md) before code changes. Do not
publish the current UAT candidate as a final release until the open gates above
are completed and recorded.
