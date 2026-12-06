# Theme and curated provider settings — 2026-12-04

Scope: R-10, R-11, R-15, R-16 and R-18; CFG-02, API-03/UI-06,
UI-07, REL-02 and DOC-02/DOC-04. macOS 26.7.1 (25G241), arm64,
Swift 6.4; local ad-hoc UAT only. No publication or notarization.

Implemented immediate upper-right light/dark saves, curated model rows with
gear/remove icons, searchable Fetch catalog with explicit membership controls,
advanced provider sections and retained settings. Fetch refreshes reported
metadata for selected IDs without selecting new IDs or dropping missing IDs.
Model edits remain draft-only until Save. Theme saves preserve unrelated invalid
drafts and fail without replacing committed state.

The settings example was explicitly exported from saved settings into a private
temporary directory, sanitized using public defaults, validated, imported into
an isolated repository and re-exported by the production CLI. Only numeric and
boolean tuning preferences were copied from private content; profile/model IDs,
endpoints, authentication, headers, prompts, extra JSON and other free text use
public defaults or synthetic placeholders. The private export and isolated
repository were removed. The real settings were not changed. No private values
are retained in shared evidence or release artifacts.

README.html embeds all images and directly linked reference documents. Packaging
requires the three new documents, validates the example, rejects stale embedded
inputs using SHA-256, preserves the existing release allowlist and hashes every
payload. Rendering uses authoring-only Markdown 3.7 installed in temporary storage;
there is no app runtime dependency or release network request.

## Checks already completed

- Focused SettingsStore: 9 tests pass, including immediate persistence across
  reload, invalid unrelated draft/Cancel isolation, write failure and retry.
- Focused shell/store/discovery/provider tests: 60 tests / 4 suites pass.
- First full offline wrapper: 525 tests / 76 isolated runs, exit 0.
- Release build and initial package 0.2.7-uat.20261204.2: exit 0.
- Initial ZIP: CRC, 13 payload SHA-256 hashes, 0755 app executable and exact
  required documentation bytes pass. Bundled CLI configuration smoke exits 0.
- Exact fresh-extracted .2 native UI, active console account, temporary synthetic
  home: light → dark header action, visible header in Settings, catalog selected
  versus available, add/remove/re-add, model gear/temperature, row removal,
  Cancel and normal menu Quit observed. Disk contains dark theme, original
  curated model, and mode 0600. No inference, clipboard mutation or microphone.
- This visual check found a clipped Settings heading from the initial safe-area
  header layout. Final source uses an explicit header stack; catalog buttons
  receive borderless styling for independent accessible actions. Final checks
  are recorded below after the final candidate is exercised.

## Preserved failures and limits

Initial compilation failed due to a misplaced brace in an edit; corrected before
focused tests. Two initial native fixture attempts entered recovery because the
synthetic model omitted required vision/imageGeneration fields. The fixture was
corrected and validated with the bundled CLI before continuing; recovery was
expected protection, not product failure. The first docs check reported this
report's then-missing link; subsequent checks must include this file.

The browser tool refused local-file README preview under its URL policy. No
alternate browser or local serving workaround was used. Source checks verify
embedded images and absence of scripts; browser visual layout is not claimed.
Full historical privacy/IME/physical-microphone/minimum-OS/Intel/quarantine and
notarization acceptance remains open. This task performs no model inference:
only synthetic fixture discovery is used; user-authorized real discovery was
not needed. Other projects' inference servers and models remain untouched.

## Final candidate validation

Final source full core wrapper: **525 tests / 76 isolated runs**, exit 0.
`sh scripts/build.sh -c release` and package command for
**0.2.7-uat.20261204.3** exit 0. `python3 scripts/check_docs.py` exits 0:
18 IDs, weight69, 87 cases and four complete diagram pairs. Python compilation
and `git diff --check` pass. The final package passes CRC, 13 payload/fresh-extract
hashes, strict signature, both 0755 executables, required-doc byte equality,
credential-free placeholder scan and production CLI example validation. Removing
any one of the three required documents from a disposable extracted stage is
rejected. See [package validation](package-validation.json).

Final native automation reached every UI action on .3 successfully, then its raw
fixture comparison failed because the production encoder correctly adds current
optional defaults. The harness now exports a canonical baseline before launch
and compares the complete saved configuration with only the theme changed.
This was a fixture assertion correction; no production settings behavior changed.
The corrected native rerun exits **0** on the exact fresh-extracted .3 bundle,
PID87812. [Native UI evidence](native-ui.json) records one GET `/v1/models`,
no POST/inference, catalog add/remove/re-add, gear/temperature access, row removal,
Cancel, complete canonical settings equality except dark appearance, 0600 config,
normal Quit and no home files besides the settings exception.

A final native visual pass confirms the Settings heading is fully visible after
the header-stack correction, the dark choice survives restart, and the theme
control remains visible in Welcome, Settings and a new unsent chat. Search
filters to the requested model. Explicit Add plus model temperature0.4 and Save
persist the two-model curated list and override. The only test-home file is the
0600 config; no chat, clipboard, microphone or inference action is used.
[Manual UI record](manual-ui.json).

The original owned process-name-filtered fs_usage capture continued across the
synthetic .2/.3 checks. The attempt to start a second capture returned
`ktrace_start: Resource busy`; its actual failure is preserved in
[second-trace-unavailable.txt](second-trace-unavailable.txt). The original capture
was recovered and stopped after verifying its stdout descriptor pointed to this
task's raw trace. The sanitized [trace](fs_usage.txt) retains19033 attributed
rows, including205 final-bundle references. This is continuous scoped evidence,
not a separate complete PRIV-01..06 result or proof about OS retention.

All owned app, mock-server and trace processes are stopped. The synthetic home,
private settings export and temporary extraction were removed. Existing earlier
releases, other projects and prior uncommitted changes are preserved. No remote
publication took place. Final archive SHA-256:
`5d72bab62226b6040e2e202af4f635a2bae785189f3fe07cfbba177d9108dfc4`.
