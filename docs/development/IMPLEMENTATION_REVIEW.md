# Implementation review

Apply relevant checks before assignment and integration. These language-agnostic
lessons require focused evidence for changed behavior, not a new full test campaign.
Include applicable risks/checks in each goal and compact saved handoff; report
actual command/results, unresolved cases and next action. Verify reports against
current code, comments and cleanup. Unproven invariants remain open. Component
passes do not establish UI/privacy/release acceptance.

## Requests and effective settings

Define original-vs-current inputs. Retry/regeneration must not silently rebuild
against edited endpoints, auth, parameters or context. Detect invalid provenance
and require explicit current settings when specified. Give new attempts fresh
identity and ignore late callbacks. Check deletion/replacement cannot reroute
silently; retain a successful old result until replacement succeeds.

Resolve defaults, overrides, capabilities and omissions consistently in pickers,
validation, serialization and execution. Badges/selection gates must match actual
requests; test a nondefault override.

## Persistence and external input

Decoding is not semantic validation. Check ranges, duplicate IDs, references and
schema before adopting settings. Preserve invalid existing data for recovery;
never rewrite it destructively by default. Serialize commits; prevent load/reset/
edits racing saves and preserve committed data plus a useful draft after failure.

Check file kind and check/open races. Use nonblocking/descriptor-relative opens
where a FIFO/device or redirected path could block/redirect access; verify with
disposable fixtures. Numeric-looking user labels are not safe machine counters:
check conversion, increments and overflow before identity/name allocation.

## Streaming and lifecycle

Callback boundaries are arbitrary. Verify ordered headers, concatenated bytes
and exactly one terminal outcome; test split/coalesced input where relevant.
Closing an iterator does not emit a required EOF/message event: specify and test
the consumer-visible contract.

Cancellation may precede continuation/resource installation, occur during work or
race completion. Resume exactly once, ignore late callbacks and release all owned
tasks, sessions, timers and budget. Separate headers, first body byte, idle resets
and fixed total duration. Update the sleeping watchdog as well as its deadline
calculation at transitions. Use controlled clocks for policy and small real
interaction checks only for relevant scheduling/callback behavior.

Probe whether construction is eager or waits for iteration. Do not repeat
comments/toolchain-bug claims without evidence, or cast incompatible generic types
to evade an API constraint.

## Fixtures, results and resources

Fixtures obey production rules: test origin/redirect behavior with intercepted
synthetic HTTP(S) URLs; never weaken security for a fictional scheme. Exclude live
networking and credentials. Assertions follow the smallest applicable effective
limit: a 64 KiB global error cap does not override a smaller request cap.

Classify product, contract/toolchain, fixture, environment and result-reporting
failures before edits. Use documented wrappers and actual exits, not grep/final
echo status or assertion-issue counts mistaken for failed-test counts. Keep
assertions tied to behavior.

A configured maximum, metadata response or short success is not proof of long-
context stability. Distinguish measured memory/latency from configuration. After
repeated resource failures preserve work, inspect peaks and change approach;
merely retrying or relaxing protection is not a diagnosis.
