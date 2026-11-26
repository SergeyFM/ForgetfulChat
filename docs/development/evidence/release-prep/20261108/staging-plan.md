# Bounded next-candidate staging plan — 2026-11-08

**Target:** `0.1.0-dev.20261108` (native-host architecture suffix), unless the packager’s validated version scheme or coordinator selects another tag. This is a future plan, not a staging result. **Hard dependency:** do not start staging or write under `release/**` until assignment `provider-transport-real-send` is integrated, its actual handoff/checks are reviewed, and the source tree is stable. No concurrent full-suite/build work while those source changes are moving.

## Stop gates before any release-directory write

1. **Integration gate.** Coordinator integrates `provider-transport-real-send`; preserve its handoff, changed-path review, commit/source hash and actual focused/full-suite outcomes. Review the changes to Sources, Tests, `scripts/local-compat.py` and its evidence before treating them as candidate inputs. A worker handoff alone is not proof of integration.
2. **Packaging-contract gate.** Resolve the current `scripts/package_release.py` mismatch with approved `docs/SPEC.md` §11, by an authorized packager correction or an authorized spec correction. Current script has no literal ZIP allowlist; omits RELEASE_NOTES and sanitized usage CSV/XLSX; has no app/docs content-hash manifest; writes only the external ZIP digest to SHA256SUMS (the SPEC release layout also names `<zip>.sha256`); and rejects symlinks instead of preserving them. This task does not modify source/spec. **If unresolved, run only source/docs checks; do not stage/tag a candidate or report REL-02 as closed.** The exact permitted in-ZIP paths, content manifest location and symlink policy must be resolved before the exact-member assertion is finalized.
3. **Destination gate.** Confirm `release/0.1.0-dev.20261108/` does not exist. The packager refuses an existing destination; do not delete/overwrite a release tree to make the command pass.

## Sequence after both gates pass

Run all shell commands from the repository root unless noted. Preserve real exits and outputs; do not substitute `scripts/launch-smoke.sh` for packaged LaunchServices evidence.

### 1. Refresh documentation inputs

- Coordinator reads the measured ledger (`builder_project(action="status")`) and exports it (`builder_project(action="export", destination="docs/usage/")`) after the provider milestone is integrated. Do not run local inference or fabricate/unreported usage. Expected outputs: current `docs/usage/usage.csv` and `.xlsx` with export timestamp and parseable actual rows.
- Reconcile both exports and the README measured-usage table to the same timestamped live snapshot; update required usage documentation only with measured values. `python3 scripts/check_docs.py` must agree afterward.
- Refresh root `RELEASE_NOTES.md` with only changes actually integrated and verified, known limits, and correct credits. The corrected packager must include this file and the sanitized usage exports if that remains the approved SPEC §11 decision.
- Package creation writes a candidate `VALIDATION.md` template. After evidence is collected, replace/complete that new candidate’s file with actual tag, source/app/ZIP hashes, host/OS/arch/SDK, command exits, fresh-extract/signature/launch evidence, archive checks, limitations, and remaining operator cases. Never copy old PASS results as new evidence.

### 2. Pre-package host checks

```sh
sh scripts/test-core.sh
sh scripts/build.sh -c release
python3 scripts/check_docs.py
```

Expected evidence: saved command/check IDs and actual exits; 100% observed suite/test counts; release build configuration/hash and toolchain/SDK; docs-check summary after the README/usage/release-note edits. Prior 262-test, 24-suite result is a comparison only. If any command fails, stop and resolve that failure before packaging; no release readiness inference from docs or CLI checks.

### 3. Build the candidate package

```sh
VERSION=0.1.0-dev.20261108
ARCH=$(uname -m)
test ! -e "release/$VERSION"
python3 scripts/package_release.py --version "$VERSION"
```

The package command performs a release build unless `--skip-build` is supplied; do not supply `--skip-build`. Expected: new `release/$VERSION/`, host-architecture bundle, ZIP named `ForgetfulChat-$VERSION-$ARCH.zip`, candidate validation template, required manifest(s), and evidence that all resolved SPEC §11 members—not just the old six generated files—are explicitly allowlisted. The previous package was host-arm64; this proposed suffix is dynamic for the next host. If the corrected package does not contain the exactly approved member set or required checksum artifacts, stop; do not continue to call it a conformant candidate.

### 4. Verify archive, metadata, version and digest

```sh
VERSION=0.1.0-dev.20261108
ARCH=$(uname -m)
CANDIDATE="release/$VERSION"
ZIP="$CANDIDATE/ForgetfulChat-$VERSION-$ARCH.zip"
python3 -m zipfile -t "$ZIP"
unzip -l "$ZIP"
unzip -Z -v "$ZIP"
(cd "$CANDIDATE" && shasum -a 256 -c SHA256SUMS)
```

Expected evidence:

- ZIP CRC test passes; record exact members and compare the set to the **resolved explicit SPEC §11 allowlist** (app bundle, README, LICENSE, THIRD_PARTY_NOTICES, release notes, sanitized usage CSV/XLSX, and the approved content-manifest file(s)); no extra member. The approved paths are intentionally not guessed here because the current packager/spec formats disagree.
- Archive permissions show the executable as mode 0755 and all other modes match the approved package policy; no symlinks are silently lost. If the app actually contains symlinks, assert each approved bundle symlink and target are preserved; otherwise record zero. Current packager aborts on symlinks, so a symlink discovery is a stop-and-review condition until resolved.
- No `.DS_Store`, AppleDouble/`._*`, `__MACOSX`, VCS, cache, `.env`, credentials, private fixtures, personal paths or known secret/token strings. Preserve scan result without printing any matched secret. Confirm bundle plist version is `0.1.0` for the prerelease tag and that the full dev tag/host architecture are correct in the package name, validation and applicable notes.
- Verify the content SHA-256 manifest against each approved app/doc payload and verify the external ZIP digest file(s). `SHA256SUMS` for the prior candidate only held the ZIP digest; do not treat that alone as the required app/docs manifest.
- Search the newly created candidate release tree for Finder metadata. `package_release.py` excludes `.DS_Store` from the ZIP but leaves it on disk; old `.DS_Store` files in `release/` and prior candidate trees are out of this task’s cleanup scope. If one appears in the **new** candidate tree, remove only that new-tree metadata and rerun archive listing/checksums before acceptance. This clean-up must not modify old release trees.

The repository currently has no reusable packager allowlist/private-scan CLI. Reuse/adapt the already-recorded 20261107 archive scanner only after the owner resolves its exact expected member set; do not claim a generic `unzip -l` is an allowlist or private-string assertion.

### 5. Fresh-extract strict signature and LaunchServices smoke

```sh
VERSION=0.1.0-dev.20261108
ARCH=$(uname -m)
ZIP="release/$VERSION/ForgetfulChat-$VERSION-$ARCH.zip"
test -n "${TMPDIR:-}"
EXTRACT_DIR=$(mktemp -d "$TMPDIR/ForgetfulChat-$VERSION.XXXXXX")
ditto -x -k "$ZIP" "$EXTRACT_DIR"
codesign --verify --deep --strict "$EXTRACT_DIR/ForgetfulChat.app"
open -n "$EXTRACT_DIR/ForgetfulChat.app"
sleep 5.2
```

After the hold, capture exact extracted executable path, app/PID/build hash and process liveness; request a normal LaunchServices application quit (not SIGTERM), e.g. `osascript -e 'tell application id "fm.sergey.ForgetfulChat" to quit'`, then verify the captured PID exits and no attributable crash occurred. Preserve OS/architecture, elapsed time, commands, exit codes and sanitized process evidence. Do not use `scripts/launch-smoke.sh` as this evidence: it launches the build executable directly and terminates it with SIGTERM. This only establishes the current staging host (currently macOS 26.7.1 arm64); it does not establish REL-03 on macOS 14 or Intel. The real-quarantine Open Anyway flow remains REL-04/operator-only; do not remove quarantine and infer success.

### 6. Finish documentation and candidate record

- Complete `release/0.1.0-dev.20261108/VALIDATION.md` only with evidence generated for this exact candidate. Include the next-candidate checksum(s), source/app hashes, host/OS/arch/SDK, actual tests/build/docs check, exact archive member/mode/scan result, `ditto` extraction, strict codesign and LaunchServices/quit evidence, and explicit unclosed UI/privacy/REL-03/REL-04/DOC-03 cases.
- Re-run `python3 scripts/check_docs.py` after RELEASE_NOTES/README/usage changes and capture real exit. Check the new candidate validation against its evidence manually because the docs checker excludes `release/**` from its Markdown checks.
- Keep operator acceptance list from `report.md` attached to the final release handoff. `release_ready` remains false until all applicable acceptance evidence is actual and reconciled; a staged ZIP is not a release approval.

## New-candidate evidence checklist

1. Provider milestone integration/handoff, changed-path review, source revision/hash, actual focused/full suite outcomes.
2. Release test/build/docs command outputs and toolchain/SDK/OS/architecture.
3. Refreshed RELEASE_NOTES and measured `docs/usage/usage.csv` + `.xlsx` (and README parity); export timestamp and parsed reconciliation.
4. Candidate `VALIDATION.md`; exact allowlist decision; ZIP listing/CRC; file modes/symlinks; metadata/private-string scan; content-manifest and external ZIP checksums; source/app/ZIP hashes.
5. `ditto` fresh extraction; `codesign --verify --deep --strict`; LaunchServices launch >=5 s; normal quit, process exit and no attributable crash.
6. New-tree `.DS_Store` check/cleanup if applicable; `python3 scripts/check_docs.py` final actual exit.
7. Separate operator evidence for UI-01…09 as reconciled, PRIV-01…06, REL-03 minimum OS/Intel, REL-04 actual trusted Open Anyway, and coordinator DOC-03 measured-usage refresh. These do not become passed just because staging prepared their build/artifact.
