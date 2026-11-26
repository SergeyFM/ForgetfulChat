# Input, viewer and provider controls — 2026-11-17

Build: 0.1.0-uat.20261117.6; macOS 26.7.1 (25G241), arm64.
Cases: UI-06/UI-08, IMG-01, CFG-02, STATE-02; existing requirements R-07/R-10/R-13.

Implemented composer Up/Down recall from this chat's user turns, empty input after
Down past the latest, native marked-text protection and per-chat editor identity.
The gallery Save Image context action uses the existing SaveCoordinator with the
currently selected ImagePart. Settings has visible Add LLM Provider/Add Image
Provider buttons, standard image fields including headers and deadlines, and
provider context menus for deletion and numbered copies with fresh identities.
Unsupported SD model/response controls remain visible but disabled. Deleting a
default clears its reference. The Reset Settings UI, confirmation, store action
and stale recovery guidance were removed; external repair is required in recovery.
The repository's low-level defaults replacement contract remains for compatibility
and its independent repository tests.

Release build exit 0. Final serial core: 409 tests/56 suites, exit 0;
separate native gallery: 5/1, exit 0. New checks exercise actual native recall
keys, context Save dispatch without dismissal, copy name collision and default
image deletion validation. Earlier focused checks: 17/4, exit 0. The final
runtime source was built before packaging; later changes were tests/docs only.
No live provider requests, real clipboard changes or host settings writes were
needed. Manual packaged GUI interaction, save-panel output and full privacy
trace were not performed; native tests do not close those acceptance gates.

Package command: python3 scripts/package_release.py --version 0.1.0-uat.20261117.6 --skip-build.
ZIP CRC and 10 payload hashes pass; fresh-extract strict signature passes.
SHA-256: `56cafe336a0caf14ab01a713458fc4bdd9840712ea64f9b82271ab8151e9d9ba`. Package is ad-hoc signed UAT; prior macOS 14/Intel,
quarantine/notarization/privacy gates remain open. Existing SDK/linker/closure
warnings remain. Source logs are sanitized in this folder.
