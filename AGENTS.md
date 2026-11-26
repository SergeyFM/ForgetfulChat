# ForgetfulChat project instructions

Author: SergeyFM. License: MIT. Credit Codex and GPT-6.1 Sol for specification
preparation. Follow [CODING_STANDARDS.md](agents/CODING_STANDARDS.md) and the QwenBuilder
profile/skill for delegation, tool use, checkpoints and release procedure.

- Attach the existing project and read [SPEC.md](docs/SPEC.md), [PROGRESS.md](docs/development/PROGRESS.md)
  and [RESUME.md](docs/development/RESUME.md). SPEC §12 summarizes the approved
  scope; [the approval archive](docs/development/SPEC_APPROVAL_ARCHIVE.md) preserves
  the baseline and dated authorized corrections. Preserve that approval audit.
- Use the relevant [provider contract](docs/provider-api.md),
  [acceptance matrix](docs/testing/acceptance.md), [privacy protocol](docs/testing/privacy.md)
  and [implementation review](docs/development/IMPLEMENTATION_REVIEW.md).
  The RAM-only contract permits explicit saves. Keep OS and provider limits clear.
- `docs/requirements.json` defines canonical requirements. Record evidence by
  existing ID with date, checked build/OS, actual outcome and artifact. Preserve
  approved definitions and the specification's requirements table. Run
  `python3 scripts/check_docs.py` after documentation changes.
- `Package.swift` defines valid source/test destinations. Use `sh scripts/test-core.sh`
  and `sh scripts/build.sh -c release` for this toolchain. Preserve their actual
  exits and keep focused checks tied to the changed contract.
- Run GUI checks from the existing active console account. Use a temporary app
  home and synthetic fixtures for settings and privacy checks. Record the actual
  bundle/PID/build, permissions, operator actions and required trace evidence.
  Use a synthetic clipboard sentinel for clipboard-changing cases. Defer only
  checks whose actual prerequisites are missing. Follow the privacy protocol.
- Maintain specs/diagrams as behavior changes. Keep personal paths, settings
  and secrets out of shared evidence. Package only the release allowlist.

## Coding standards

Load and follow [CODING_STANDARDS.md](agents/CODING_STANDARDS.md) before coding.
Workers receive the full project policy; coordinators can read it for review.
Describe original modules, types and each function/method per the standards.
Restore missing policy before code changes or delegation.
