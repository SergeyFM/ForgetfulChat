# Audio filesystem trace wrapper preparation

Date: 2026-11-21

## Wrapper contract

`python3 scripts/audio-trace.py --bundle <absolute ForgetfulChat.app path>`
validates and hashes the exact app bundle, checks `sudo -n true` without
prompting, starts process-filtered `fs_usage` capture before invoking
`python3 scripts/audio-smoke.py --bundle <absolute path>`, and caps the child
run at 180 seconds. The existing audio smoke remains the GUI driver; its
nonzero exit status is propagated unchanged, and a wrapper-generated timeout
returns 124. A successful audio smoke with no
app-attributed trace rows, or without its normal GUI quit metadata, is reported
as unverified. GUI termination is validated from the smoke run record's
`app.normal_quit` field, which the existing driver sets only after observing
the LaunchServices termination event.

Raw trace output is kept in a mode-0700 OS temporary directory with mode 0600
files. The wrapper retains only process-name-matched, normalized trace rows,
operation counts, write-like path summaries, bundle and executable hashes, and
allowlisted smoke metadata. It deletes the raw temporary trace during cleanup.
The evidence describes only the observed process-attributed filesystem trace;
it does not establish forensic erasure, provider retention behavior or full
privacy-matrix acceptance.

## Preparation checks

- Python source compilation with `compile(...)` — exit 0 (`syntax=ok`).
- `python3 scripts/audio-trace.py --help` — exit 0; CLI exposes only the exact
  `--bundle` argument.
- No-GUI child metadata self-check — exit 0; `app.normal_quit: true` is
  accepted, while false, missing and absent run records are rejected.
- `git diff --check` — exit 0.
- `python3 scripts/check_docs.py` — exit 0; 18 requirements, weight 69, 85
  acceptance cases and four full-label diagram pairs.
- GUI execution, microphone interaction and `fs_usage` tracing — not run; root
  has not cleared the GUI run.

The wrapper stores future run records, sanitized trace rows and summaries under
this directory. No app bundle path, credentials, request content, transcript
or raw audio are stored here.
