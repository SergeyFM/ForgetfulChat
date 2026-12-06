# Stable divider and image controls — 2026-12-06

Scope: user-requested divider jitter repair, explicit image provider/model labels,
conditional Guidance/Steps in chat and Settings, and a setup-skill update without
rehearsing the skill. No local-model or provider calls are made in this cycle.

The native divider now captures and compares window-space mouse coordinates;
its moving frame cannot feed back into pointer delta. The regression simulates
layout movement under a stationary pointer, continued/reversed drags and one
final persisted height. Image support is explicit per profile/model/API, with
legacy native SD/explicit raw-parameter compatibility. Values stay in existing
extraJSON; no duplicate precedence source. Return saves chat defaults atomically,
Settings remains draft-backed, and request snapshots remain captured. Model,
endpoint or API edits clear prior support and controlled values. Unknown controls
are hidden. Native SD guidance7/steps25 remain defaults; generic APIs do not gain
guessed support. Guidance0–30; steps1–100 native SD or1–1000 generic extensions.
Exact provider limits can be stricter. Image/audio saved choices have no Default
prefix; image choices identify provider and model (or honestly loaded checkpoint).

Focused24/3 and release build exit0 on macOS26.7.1(25G241), arm64. These are
component/compile results; native/full/package checks are recorded below when
complete. Skill content updated only, no agent rehearsal or skill test performed.

Native scratch .4 CUA run (active console, synthetic0600 home): image menu shows
Synthetic Image Service — synthetic-image-model without Default prefix. Guidance
3.5→4.5 and steps9→12 save on Return and appear in Settings raw JSON. Switching
to No Controls Service hides both fields. Changing the model in the Settings
draft hides support and clears controlled raw values; Cancel preserves saved
model/4.5/12. Divider94→222→158 exactly matches up128/down64-pixel drags. No
Send/discovery/speech/microphone/clipboard actions. Normal Quit. Saved file equals
the initial fixture with only composerHeight158 and raw4.5/12 changed. Process
trace:2837 app-attributed rows, tracer stopped; no extra home files. These are
scoped checks, not OS/provider erasure or full platform/privacy acceptance.

Final serialization explicitly emits effective displayed native defaults too;
final wire-focused18/3 and release build pass after that adjustment. No generic
capabilities are inferred. Initial compile caught JSONValue's internal non-Codable
representation; code now uses the existing bounded JSON helpers. No new dependency.

Final full regression543/78 and delivery-focused35/5 pass (actual exits0); final
release compilation exit0. Last compatibility review preserves undeclared generic
raw extensions outside the control bounds instead of rejecting old settings; the
focused run checks raw guidance40 and steps auto remain untouched with fields
hidden. Explicit declarations still enforce numeric bounds. No local models,
provider requests or skill tests/rehearsals. Native SD display defaults are app
defaults serialized explicitly; they do not depend on mutable server defaults.

Local delivery is **0.2.7-uat.20261206.4**. Final archive and exact delivered-bundle
restart checks are recorded in package-validation.json and native-delivery.json.
The HTML README, configuration skill and sanitized settings example are included.
Normal0.2.6 and all prior release directories remain untouched. MinimumOS/Intel,
quarantine/notarization and broad privacy gates are not newly claimed.
