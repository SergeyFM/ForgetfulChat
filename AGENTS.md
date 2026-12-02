# ForgetfulChat project instructions

Author: SergeyFM. License: MIT. Credit Codex and GPT-6.1 Sol for specification
preparation. Follow [CODING_STANDARDS.md](agents/CODING_STANDARDS.md).

## Agent applicability

When the user asks Codex to work on this project, Codex performs the authorized
work directly using its available tools. QwenBuilder/Hermes profiles, skills,
coordinator roles and directives do not apply to Codex. In particular, Codex is
not required to attach through `builder_project`, delegate to Luna, use Hermes
ledgers or wait for QwenBuilder tooling or approval to proceed. Do not load or
apply those agent-specific instructions unless the user explicitly requests a
QwenBuilder/Hermes workflow for the current task.

QwenBuilder/Hermes-specific instructions apply only when that agent or workflow
is explicitly in use. Historical references and evidence do not activate them.
All agents still follow the shared project requirements below: coding standards,
approved scope, privacy, verification, documentation, checkpoints and release
validation. Codex records actual results in project files and uses the existing
build, test, documentation and packaging scripts.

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
