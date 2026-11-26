# R-12 privacy verification harness

`scripts/privacy-check.sh` provides a loopback-only, deterministic privacy test harness for macOS. It is an operator-assisted harness, not a substitute for inspecting the application's behavior. Scenarios other than `--selftest` launch the application bundle and may change process or pasteboard state; review the prompts and use only synthetic fixture values.

## Prerequisites

- macOS, Python 3, Swift tools, `codesign`, `open`, `pgrep`, and `pkill`.
- A release executable at `.build/release/ForgetfulChatApp`; omit `--no-build` to build it with `scripts/build.sh -c release`.
- The harness binds its mock HTTP server to `127.0.0.1:8899`, falling back through ports `8898` to `8891` when needed. It never contacts a provider. Do not enter real credentials or personal endpoints.
- If `sudo -n true` is unavailable, the run is recorded as `incomplete`; the harness does not claim a privacy pass without its file-activity trace.

## Commands

```sh
sh scripts/privacy-check.sh --scenario priv01 --driver none --operator-timeout 900
sh scripts/privacy-check.sh --scenario priv01 --driver none --selftest --no-build
```

`--scenario` accepts `priv01` through `priv06`. `--driver none` is the only implemented driver; `manual` and `scripted` fail with usage/infrastructure status rather than pretending to automate the UI. `--no-build` reuses the release executable but still creates and signs a fresh temporary app bundle. `--selftest` exercises mock fixtures and process/cleanup plumbing using a dummy process; it never starts the real app and its result is not an R-12 product pass. Selftest uses synthetic settings and clipboard input and does not require a release executable. `--operator-timeout` is a shared monotonic budget for the GUI run and reopen, 900 seconds by default. On expiry the harness records the phase, cleans up and exits 124. Set a shorter decision point for a stalled send so useful diagnostics are captured while the app is alive.

## Scenarios

- `priv01`: two separate synthetic chats, native and tagged thoughts, fenced code, file card, generated image, pending draft, normal quit and empty-session reopen.
- `priv02`: discovery and asset checks, canceled settings save, error responses and chunked/slow streams.
- `priv03`: explicit-save exception. The operator must use only approved synthetic settings and output targets; this is the only scenario where support-directory changes are not automatically treated as a failure.
- `priv04`: graceful close, concurrent streams, canceled quit and confirmed quit.
- `priv05`: force quit during streaming/decoding/settings-temp activity followed by recovery review.
- `priv06`: copy, external clipboard replacement and browser handoff. Clipboard changes require operator review; the harness does not equate a changed digest with correct ownership behavior.

The mock supports body selectors `PRIVSCN-429`, `PRIVSCN-CHUNKED`, `PRIVSCN-SLOW`, `PRIVSCN-ERR`, and `PRIVSCN-IMG`; `X-Privacy-Scenario` overrides body selection. `scripts/privacy-canaries.txt` is the authoritative fixture inventory. Keep the synthetic values intact when running the manual cases.

## Isolation, evidence and exit status

Run release privacy acceptance in an isolated macOS account or VM as specified
by the [privacy protocol](../../../testing/privacy.md). The GUI harness uses the
current account's Application Support location. Quit other app instances before
launch. A per-account lock prevents overlapping harness runs. The harness backs
up settings before isolation and atomically restores them after the owned app
exits. If restoration fails it retains the verified private backup and lock for
recovery. The final support snapshot follows restoration.

Each run creates `docs/development/evidence/privacy/<UTC-run>-<scenario>/` containing:

- `manifest-before.txt`, `manifest-after.txt`, `support-diff.txt`, and `scratch-diff.txt` — tokenized support and scratch listings; harness-owned log files are excluded only from the app-controlled scratch diff.
- `fs_usage.txt`, captured for launched app PIDs and filtered by their process name and sanitized to `TESTHOME`, `SCRATCH`, `BUNDLE`, and `PROJECT`; or `trace-unavailable.txt`.
- `pasteboard-before.txt` and `pasteboard-after.txt` — byte counts and SHA-256 digests only, never clipboard contents.
- `canary-results.tsv`, `run.log`, `mock.log`, and `evidence.json` — fixture scan results, sanitized operational status, and machine-readable run metadata. `mock.log`
  distinguishes headers/status from completed SSE payload writes using a digest,
  byte count and Unix timestamp. Evidence includes the signed executable digest.

The fixture scanner examines support, scratch and the sanitized trace for UTF-8, UTF-16LE/BE, and base64 forms. Only the designated synthetic attachment name/content are allowlisted; unexpected hits or scan errors fail. Raw trace, app output, clipboard bytes, and transient config backups are kept only in the private temporary directory and removed after evidence is written, except for a private recovery copy if config restoration fails. Review the tokenized manifests and process trace together; these checks do not prove forensic erasure, cover every OS persistence location, or establish remote-provider deletion.

Exit 0 covers the implemented harness assertions. Exit 1 identifies an assertion
failure. Exit 2 identifies incomplete infrastructure, including unavailable or
unattributed real-app trace. Exit 124 identifies an operator timeout. The harness
starts tracing after resolving the launched PID. Record the operator outcomes and
verify the full trace coverage specified by the privacy protocol before marking
R-12 verified.

## GUI smoke before full privacy acceptance

In a dedicated macOS login or disposable VM, build the release and use:

```sh
sh scripts/build.sh -c release
python3 scripts/gui-smoke.py --isolated-account "$(id -un)"
```

The command requires the active console account, an empty ForgetfulChat support
location, and Accessibility/keyboard input access. It prepares a synthetic
provider before launch, checks one visible chat reply and generated image, and
verifies the mock journal and pasteboard change count. It records attempts and
results under `docs/development/evidence/gui-smoke/`. A replay of the same build
and fixture requires `--retry-change` with the actual changed condition; the
runner admits at most two attempts for that build and fixture.

A smoke result covers this launch, UI and transport path. Follow the full privacy
protocol for trace coverage, normal quit/reopen and the remaining cases.
