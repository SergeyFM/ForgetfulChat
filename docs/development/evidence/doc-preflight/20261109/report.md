# Documentation preflight — ForgetfulChat 0.1.0-dev.20261108

**Assignment:** `operator-session-prep2-20261109`\
**Candidate ZIP:** `release/0.1.0-dev.20261108/ForgetfulChat-0.1.0-dev.20261108-arm64.zip`\
**Scope:** Read-only reconciliation and sanitized scan. No candidate files, public docs, usage exports, acceptance state, or release-readiness state were changed.

## DOC-02 — archived public documentation and usage exports

The ZIP member-list reconciliation check `20261109-112857-python3-b911aa72` exited 3 because three current repository artifacts differ byte-for-byte from their archived members. Its log confirms the ZIP has 16 members, the member list matches the staging report, all 9 payload digests match `CONTENT_SHA256SUMS`, and there are no manifest mismatch paths. The six requested artifacts are all present:

| Artifact | Member present | Current vs archived bytes | Archived SHA-256 / comparison |
| --- | --- | --- | --- |
| `README.md` | yes | different | archived `1bc6804dfe50d3bc4b5f9c67575b57423e9da39c1476db4883df6348204b8e98`; current `f306c6870943179778aac632ec4ce1a4e25751349c84cd3b5e4c21b4792a75d3` |
| `RELEASE_NOTES.md` | yes | equal | `998ad5b6937356b7a61644fa8ed4bc7256d39464563b5bab80fd3819d970808a` |
| `LICENSE` | yes | equal | `8c76bb80f1eda73b503e900f8611e5307849b6f54ca5d56f86d03f4544af1aff` |
| `THIRD_PARTY_NOTICES.md` | yes | equal | `fdba813228fa763ad0dc1d6c8378970cbe413a488432407fa8aa8695388e0804` |
| `docs/usage/usage.csv` | yes | different | archived `1bb569436286c1e1dee2c93aa2cbf46d549dadc10fc1ba2049dfee092acf2a67`; current `062a69a9cacbb4c2be84b00b722fb2e1a44b9c7ff4294280ce0d2dcb5e35f7e0` |
| `docs/usage/usage.xlsx` | yes | different | archived `f4a7760d3398918d31abda4a63286280a38e02edec0228b677bca03dfaaebc55`; current `2b6b5418278debc90e2075b8178567630038648af4dcbbab97cc8a7d0971e605` |

Detailed comparisons are in `20261109-112932-python3-c05da87d` (exit 0): README changed lines `1, 3–12, 14–115`; CSV changed lines `2, 5`; XLSX changed members `xl/worksheets/sheet1.xml` and `xl/worksheets/sheet2.xml`. The archive SHA values and byte comparisons are also recorded in `20261109-112857-python3-b911aa72.log`.

**DOC-02 status:** Coordinator review is recorded below. No discrepancy was repaired and the candidate ZIP was not changed or repackaged.

## DOC-02 coordinator decision

README grows from the archived 14-line stub to 115 lines, adding build/run, provider/privacy, packaging, project-evidence, credits and usage sections.
The CSV's Qwen custom and gpt-6-luna/openai-codex rows have updated counters; the XLSX export was refreshed with the corresponding model and summary views.
Coordinator decision 2026-11-09: intended post-staging documentation updates; retained for the next package. The candidate's public docs are the archived members (member list and payload digests match the staging report; check 20261109-112857-python3-b911aa72). No repackaging for this candidate.

## DOC-03 coordinator evidence

The workbook Models sheet matches the CSV exactly (6 rows including header; 3 non-zero numeric total values and 2 explicitly `incomplete`); no complete aggregate is claimed.
The Summary sheet records a cumulative snapshot at 2026-11-09 12:49:27+03:00, covering activity through 2026-11-08; the export has no daily date column.

## DOC-04 — sanitized public-artifact scan

Historical scan context: documentation check `20261109-104639-python3-626af4a4` flagged personal home paths in `docs/development/RESUME.md` and `docs/development/evidence/session-prep/20261109/report.md`; the in-scope removal passed `20261109-104845-python3-99f5fd17`. The current scan result below is separate and does not treat that prior repair as proof of present artifact cleanliness.

The final sanitized scan `20261109-113127-python3-28063680` exited 0. It scanned 10 non-directory ZIP members and 6 root public files; `finding_count=1`, with raw values omitted. The one reported class was `private_endpoint` in `ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp`. Source review of `Sources/ForgetfulChat/Models/ConfigModels.swift` lines 271–318 identifies the match as the generic built-in loopback default for local image-provider configuration. The finding is not printed verbatim here. No other match class was emitted by this scan.

**DOC-04 status:** The coordinator's decision is recorded in `RESUME.md`: the single source-identified finding is the generic loopback default for local image-provider mode and is intended/acceptable. Operator confirmation remains open at acceptance; this is not a clean/no-findings scan, and the case remains open.

## DOC-01–04 preflight disposition

| Row | Preflight disposition | Evidence or exact remaining confirmation |
| --- | --- | --- |
| DOC-01 | Final docs check passed (`20261109-125943-python3-5a43fde3`; exit 0) | `python3 scripts/check_docs.py` via builder check; see `checks/20261109-125943-python3-5a43fde3.log`. The earlier in-scope path-removal pass is `20261109-104845-python3-99f5fd17`; the earlier personal-home-path finding was `20261109-104639-python3-626af4a4`. |
| DOC-02 | Coordinator decision recorded; acceptance remains open | See the decision above. The archived candidate remains unchanged; operator notes the decision at acceptance. |
| DOC-03 | Coordinator consistency evidence recorded; acceptance review remains open | See the CSV/XLSX comparison above; coordinator closes at acceptance review. |
| DOC-04 | Coordinator decision recorded; operator confirmation remains open at acceptance | See `RESUME.md`; the sanitized scan still has one documented generic loopback finding, not a no-findings result. |

All acceptance rows remain open; release readiness remains open. This preflight does not authorize edits to the candidate ZIP or any public artifact.