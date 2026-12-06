# Native theme switch and provider editor correction — 2026-12-05

Scope R-10/R-11/R-15/R-16/R-18; UI-06/UI-07/CFG-02/REL-02/DOC-02.
The extra header row is removed. Native switch shares Export Chat's action row;
on non-chat routes it shares the existing Settings footer. Immediate saving is
unchanged. Removed LLM Connection Test, preview, confirmation, result handling
and unused view-owned test tasks. Discovery status/errors remain beside models.

Focused core checks: 44 tests / 3 suites, exit 0. Final checks are recorded below. No inference is
allowed or required. Previous work and packages are preserved.


## Final validation

Checked local **0.2.7-uat.20261205.1** on macOS26.7.1 (25G241), arm64,
Swift6.4. `sh scripts/test-core.sh` passes525 tests/76 isolated runs, exit0;
focused wrapper passes44/3, exit0. `sh scripts/build.sh -c release` and
`python3 scripts/package_release.py --version 0.2.7-uat.20261205.1 --skip-build`
exit0. Docs checker and diff whitespace check pass. No new runtime dependency.

Fresh extraction: CRC/13 payload SHA-256 hashes, strict signature, both0755
executables, required offline documents and bundled CLI example validation pass.
[Package validation](package-validation.json). Archive SHA-256:
`637ab0c65001ee0c0482d851b617c9487666d263057e4c13ac3f3e7f3dce49af`.

`python3 scripts/provider-settings-smoke.py --app-bundle <fresh-extracted-app>`
exits0, native PID18674. It confirms switch persistence, curated-model actions,
Connection Test/preview absence and the switch's actual position to the right of
Export Chat on the same row. The mock records exactly one GET `/v1/models` and
no generation request. Provider settings remain unchanged after Cancel; only dark
appearance persists, config0600, one home file and normal Quit.
[Native UI evidence](native-ui.json).

A separate active-console native visual check confirms the standard oval sliding
switch (off/light → on/dark → off/light), no extra header row, chat placement next
to Export and shared Settings footer on Welcome/Settings. The provider form has
no Connection Test section. The final light value is on disk; the remaining
settings equal the synthetic baseline. No prompts were sent, clipboard changed
or microphone activated. [Visual record](visual-ui.json).

The owned process-name-filtered filesystem trace began before app launch and
retains6734 sanitized attributed rows across both exact-bundle native checks.
[Trace](fs_usage.txt). Only config.json remains in the synthetic home. This is
scoped settings/UI evidence, not full PRIV-01..06 or an OS-retention guarantee.
All owned app/mock/trace processes and temporary homes/extraction were cleaned.
Private settings, other projects and earlier packages are unchanged. Historical
IME, physical microphone, minimum-OS/Intel, full privacy, quarantine and
notarization gates remain open. Local ad-hoc UAT; nothing published.
