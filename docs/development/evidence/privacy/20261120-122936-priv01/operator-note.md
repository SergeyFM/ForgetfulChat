# Operator note for incomplete PRIV-01 run

This attempt did not exercise the privacy scenario. The harness launched its
temporary bundle as PID 58499, but the desktop app selection by display name
attached to a different registered ForgetfulChat build (0.1.0-uat.20261118.7,
PID 58555). No prompt, image, save, or clipboard action was performed in either
app. Both processes were closed; the harness captured zero app-attributed trace
lines and recorded no filesystem delta.

The harness was deliberately stopped with its SIGUSR1 timeout handler during
setup while investigating the mismatched app selection. The `TIMEOUT` line and
`operator.timed_out=true` field reflect that handler, not a naturally expired
900-second operator period. This run is incomplete and is not R-12 evidence.
The follow-up uses the exact registered bundle identifier and pre-seeds only
the synthetic loopback provider fixture in the temporary home.
