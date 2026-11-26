# Save workflow repair — 2026-11-12

The fixture allowed loopback HTTP without remote HTTP permission, as the provider
contract specifies. File-card UI and save admission still required the remote
permission. They now share the transport URL policy. HTTPS downgrade remains
blocked. The regression covers loopback IPv4, localhost, IPv6 and downgrade.

The driver now targets the native GoToWindow/PathTextField and
saveAsNameTextField identifiers, restores focus before confirming navigation,
and verifies the chosen directory. Its bounded breadth-first search avoids
exhausting the search budget in Finder column contents. The image-generation
smoke reveals the latest transcript before observing the image.

## Verified evidence

- [269 core tests](20261112-core-tests.log) passed.
- [12 application maintenance tests](20261112-asset-policy-tests.log) passed.
- 100 QwenBuilder helper tests passed with the installed 1.8.2 source.
- [Packaged image-file save](../save-smoke/20261112-150456-177480/evidence.json)
  passed. Exact mock bytes, unique destination basename and mode 0600 verified.
- [Packaged text-file save](../save-smoke/20261112-150322-795526/evidence.json)
  passed with the same checks. Each run sent one mock chat POST, with no image
  generation prelude, and stopped its owned processes. Main settings and the
  clipboard were preserved.
- [Current-build chat and image-generation smoke](../gui-smoke/20261112-150616-313427/evidence.json)
  passed. Its executable input is recorded in that result.
- Candidate 0.1.0-dev.20261112 ZIP integrity, metadata exclusion and strict bundle
  signature checks passed. The packaging script built and validated its payload.

Candidate executable SHA-256 `7ca2c510db5986f2950d81fc60f24584fec52359f1f04d582ea4152b0a6924df`.
ZIP SHA-256 `d4614f46ee58646733d4195216eaa742f7ed57c074f115a432de137f97372e78`.

These results establish the named component and GUI scenarios. Full privacy
trace coverage, all overwrite/cancel/failure variants, remaining UI cases and
final operator checks still require their own evidence.

## Agent repair

QwenBuilder 1.8.2 is installed and its profile-scoped plugin reload is confirmed.
The coordinator checks scenario feasibility and announces testable candidates.
Recent partial handoffs are surfaced before another retry. Recurring GUI work
uses scripts and fresh fixtures, with measured evidence and bounded cleanup.
