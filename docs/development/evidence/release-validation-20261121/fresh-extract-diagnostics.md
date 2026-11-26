# Fresh-extract diagnostics — 2026-11-21

The first extraction attempt used Python `ZipFile.extractall` and also looked
for the app in a nonexistent nested directory; signature validation therefore
failed with “No such file or directory.” After correcting the expected archive
layout, the `NSWorkspace.openApplication` helper returned a launch failure. Its
diagnostic was improved in `scripts/smoke-bundle.swift` to retain the underlying
LaunchServices description.

A subsequent `open -n` attempt still failed with launchd spawn error 111 because
the Python extraction did not restore the archived executable bit. The final
check extracted with macOS `ditto -x -k`, verified mode 0755 and signature, then
opened the exact extracted bundle through LaunchServices. It stayed alive for
five seconds and exited on SIGTERM; the temporary home remained empty. The
successful command output is in `fresh-extract-launch.log`. These failures were
test-harness/extraction issues, not changes to app code.
