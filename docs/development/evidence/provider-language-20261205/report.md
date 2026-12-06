# Provider selection and prompt-language correction — 2026-12-05

Scope R-10/R-15/R-16/R-18; UI-06, CFG-01/API-04, IMG-01 and REL-02.
Reproduced on .20261205.1 with a temporary home and public synthetic settings:
clicking the second image profile leaves the first chat editor unchanged.
Rows now have explicit selection buttons; rename/delete are independent.

The three built-in image instruction texts follow user language/explicit requests,
with English only as fallback. Exact old built-ins upgrade on decode, including
16-image action policy. Custom and empty instructions remain untouched. Migration
is read-only; a later explicit save/export persists it. No language detection or
translation request is added. A frozen SHA-256 from the shipped old example
verifies the exact legacy policy rather than testing only a reconstructed string.

Focused checks35 tests/4 suites pass. A synthetic request regression verifies
user-language guidance is sent and a Russian image prompt passes through unchanged.
No model inference is performed. Final native/build/package results follow below.


## Final package and verification

Checked local **0.2.7-uat.20261205.2**, macOS26.7.1 (25G241), arm64,
Swift6.4. Focused35 tests/4 suites and full528 tests/76 isolated core runs pass,
exit0. Release build and package command exit0. Python compilation, diff whitespace
and documentation consistency checks pass; requirement IDs/weights are unchanged.

Fresh extraction passes CRC/13 payload SHA-256 hashes, strict signature, both0755
executables, required offline documents and bundled CLI example validation. The
public settings example was upgraded via isolated CLI import/export and checked
for user-language guidance in all three instruction fields. Offline README inputs
match the current source documents. [Package validation](package-validation.json).
Archive SHA-256:
`3ce64cb6df5b0920b66bd453e40c69014c2cc20aeaff9f575d6a07aa1997be52`.

Exact fresh-extracted native smoke exits0. Two chat, two image and TTS/STT provider
rows each open their matching endpoint editor. The first chat still supports
catalog add/remove, model settings and Cancel; native switch placement and
Connection Test removal remain intact. One synthetic GET `/v1/models`, no model
inference, canonical provider configuration unchanged after Cancel, mode0600,
one home file and normal Quit. The final traced rerun is recorded below.

A separate active-console mouse check reproduces the old defect and verifies the
new second-image and STT rows open their respective model/endpoint settings.
The selected row is highlighted. System Prompts visibly show migrated language
guidance in all three built-in image fields. The original settings file remains
byte-identical through opening, selection, prompt inspection and normal Quit:
loading/migration performs no write. No clipboard or microphone action is used.

An initial trace attempt returned `ktrace_start: Resource busy`: a previous
owned trace had survived its sudo monitor. It was identified by its stdout file
descriptor, stopped, and a fresh trace was started before repeating the same
exact-bundle native regression. The failed trace result is preserved separately;
no failed trace is counted as privacy evidence. Historical full PRIV-01..06,
IME, microphone, minimum-OS/Intel, quarantine and notarization gates stay open.
This is a local ad-hoc UAT, with no publication and no live inference/server edits.


Final verified trace startup remained alive before app launch; native
PID22399, exit0, all six provider selections and one GET pass.
The sanitized [trace](fs_usage.txt) contains3156 attributed app rows.
The second unverified attempt also encountered kernel trace teardown delay;
only this verified-start capture is counted.
[Native evidence](native-ui.json) and [manual record](manual-ui.json).
All owned app/mock/trace processes, synthetic homes and extractions are removed.
The settings file stayed byte-identical in the read-only migration inspection.
No private settings were changed; earlier releases and unrelated work remain.
