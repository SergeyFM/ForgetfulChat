# Candidate repair report — 2026-11-08

**Assignment:** `candidate-repair2-20261108`\
**Candidate:** `0.1.0-dev.20261108`\
**Outcome:** The normal packager rebuilt the candidate and the strict final verifier exited 0. This report covers file/package checks only; it does not record operator acceptance or release readiness.

## Scope and inputs

Checked revision: `b3026b809fcacf5af441bae997b1977b452f9809` (worktree was already dirty). Host: macOS 26.7.1 (25G241), arm64; Apple Swift 6.4; Python 3.9.6. Followed the approved SPEC §11 package contract, the integrated [provider transport handoff](../../handoffs/provider-transport-real-send.json), the [packager contract handoff](../../handoffs/packager-contract-fix.json), and the strict verifier `verify_candidate.py`. No provider request, app launch, GUI, quarantine, or operator acceptance was run.

Root `RELEASE_NOTES.md` now begins exactly `# ForgetfulChat 0.1.0-dev.20261108`. Its snapshot describes the integrated real-transport result and limitations, adversarial socket coverage, and SPEC §11 packager correction. It retains the author/license, ad-hoc signing/no notarization or publication, RAM-only session, explicit-save and OS/provider privacy-boundary notes; it makes no acceptance or release-readiness claim.

## Commands and results

| Command/action | Exit | Evidence |
| --- | ---: | --- |
| `python3 -c '…guarded removal of release/0.1.0-dev.20261108/ after exact-contents assertion…'` | 0 | `docs/development/checks/20261108-153934-python3-fd5237f8.json` |
| `python3 scripts/package_release.py --version 0.1.0-dev.20261108` (normal build; no `--skip-build`) | 0 | `docs/development/checks/20261108-153941-python3-d56b1d8f.json` |
| `python3 docs/development/evidence/staging/verify_candidate.py` | 0 | `docs/development/checks/20261108-153951-python3-9cb7a26c.json` |
| `codesign --verify --deep --strict release/0.1.0-dev.20261108/ForgetfulChat.app` | 0 | `docs/development/checks/20261108-154118-codesign-793f7ee3.json` |
| `python3 -c '…ZIP, sidecar, SHA256SUMS, CONTENT_SHA256SUMS, metadata, mode and member-list recomputation…'` | 0 | `docs/development/checks/20261108-154144-python3-36122d06.json` |
| Final `python3 scripts/check_docs.py` after this report and the RESUME staging entry are written | 0 | Builder check record under `docs/development/checks/` |

The first auxiliary checksum script exited 1 (`20261108-154118-python3-8604278b`) because it incorrectly assumed a single separator in checksum lines; the packager correctly emitted the standard two-space format. No candidate data was changed. The corrected parser recomputed the archive and manifest digests and passed (`20261108-154144-python3-36122d06`). The strict verifier independently checked both checksum records and every manifest row.

## Candidate identity and integrity

- ZIP: `release/0.1.0-dev.20261108/ForgetfulChat-0.1.0-dev.20261108-arm64.zip`.
- ZIP SHA-256: `46442f53e393ccb2ddd408adaa83b39744a16087dccade1f04e52dceed1fac3f`. Recomputed from ZIP bytes; the external `.sha256` file and `SHA256SUMS` both matched.
- `CONTENT_SHA256SUMS`: 9 payload rows recomputed from exact archived bytes; all matched, with the manifest excluded from its own rows.
- Bundle metadata: `CFBundleExecutable=ForgetfulChatApp`; `CFBundleShortVersionString=0.1.0`; `CFBundleVersion=0.1.0`; `LSMinimumSystemVersion=14.0`.
- Packaged executable mode: `0755`. Packaged `codesign --verify --deep --strict`: exit 0.
- The strict verifier ran `ditto -x -k <candidate ZIP> <external scratch>/extract`: exit 0. Extracted bundle metadata matched; extracted executable mode was `0755`; the writable probe was written, read and removed. It then ran `codesign --verify --deep --strict <external scratch>/extract/ForgetfulChat.app`: exit 0; scratch cleanup completed.
- The verifier's privacy scan passed over 18 payload entries. This is package-content evidence only.

Exact ZIP member list:

```text
ForgetfulChat.app/
ForgetfulChat.app/Contents/
ForgetfulChat.app/Contents/Info.plist
ForgetfulChat.app/Contents/MacOS/
ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp
ForgetfulChat.app/Contents/_CodeSignature/
ForgetfulChat.app/Contents/_CodeSignature/CodeResources
LICENSE
README.md
RELEASE_NOTES.md
THIRD_PARTY_NOTICES.md
docs/
docs/usage/
docs/usage/usage.csv
docs/usage/usage.xlsx
CONTENT_SHA256SUMS
```

The strict verifier's recorded subprocess results were `codesign_packaged_exit=0`, `ditto_extract_exit=0`, `codesign_extracted_exit=0`, `fresh_extract_cleanup=deleted`, and `launch_test=not_run_by_scope`. Its output also confirmed both usage exports matched their source files. The prior staging report records the 267-test/26-suite pass; this repair reran the normal release build through the packager but did not rerun the core suite. Other release-version directories were left untouched.
