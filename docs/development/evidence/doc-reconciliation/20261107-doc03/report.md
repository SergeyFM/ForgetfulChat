# DOC-03/DOC-04 export reconciliation — 2026-11-07

**DOC-03 outcome: PARTIAL. DOC-04 ZIP scan: PASS.** This was read-only; `usage.csv`, `usage.xlsx`, `requirements.json`, `PROGRESS.md`, and the staged ZIP were not edited.

- Python CSV/XLSX parsing passed. The five parsed export rows agreed; totals and workbook summary matched the 18 unique requirement IDs and PROGRESS snapshot: 18 total, 3 implemented awaiting verification, 15 in progress, 0 planned, 0 verified. The workbook summary records 18 requirements and 0 verified.
- The exports contain only the actually recorded models: `Qwen3.8-27B-U-MLX-8bit:no-mtp`, `gpt-6-luna`, and `gpt-6.1-sol`. The CSV records 7,948 calls (3,571 / 4,160 / 217 by those models respectively). No unreported Codex usage was added or fabricated.
- The export is stale relative to the live status snapshot: 8,018 live calls versus 7,948 exported (70 missing calls), with the live-minus-export difference confined to `gpt-6-luna` (+3,312,607 input tokens; +108,071 output tokens). The export workbook was measured at 2026-11-07 16:19:51+03:00; the compared PROGRESS snapshot was updated 16:58:45+03:00. A coordinator-owned refresh is required; this check does not claim current totals are reconciled.
- DOC-04 is supported by existing ZIP scan evidence `docs/development/checks/20261107-152053-python3-8d1e900f.log`: exit 0, six-entry allowlist, checksum/version/mode checks, and private-string scans passed.

**Raw parser output:** `docs/development/checks/20261107-170334-python3-378be6d2.log` (including CSV/XLSX results, live-snapshot comparison, model names, ledger/progress counts, and existing ZIP-scan evidence reference).