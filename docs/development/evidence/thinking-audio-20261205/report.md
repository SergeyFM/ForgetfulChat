# Thinking configuration and audio identity — 2026-12-05 / 2026-12-06

User-authorized scope: Luna research/configuration for every local chat model,
production-app verification, explicit audio profile/model labels, empty menus and
model-specific voice selection/discovery. Checked on macOS26.7.1 (25G241), arm64.
The final user instruction prohibits further local-model use; final checks are
offline/UI only. Real settings, server configuration and weights were not changed.

## Result

Speech/Dictation menus show **profile — model**, including the resolved saved
default. Image choices also identify their model. Empty audio/voice/chat-model
menus explain missing configuration. Each audio profile represents one model;
several profiles can share one endpoint. The theme switch remains beside Settings.

Voice lists follow the selected speech profile. Session voice choices include
model/endpoint identity, preventing reuse after a profile edit even when two
models share a voice ID. Editing model/endpoint clears saved voice/list; discovery
remains explicit. `voicesIncludeModel` optionally adds the exact percent-encoded
model to voice discovery, allowing oMLX's model-specific API; legacy false is
query-free. Native thinking `none` is preserved before legacy Off aliasing.

## Luna and candidate verification

[Research/configuration review](research-and-luna.md) distinguishes Luna's local
template observations, publisher corroboration and remaining uncertainty.
Luna produced six complete thinking declarations, two TTS profiles with separate
model-scoped voice metadata and Whisper STT. Root repeated CLI validation and
isolated import/export: exits0/0/0, canonical identity, export0600
([record](candidate-validation.json)). No real user configuration was imported.

The actual production request builder verified all28 configured thinking choices,
including exact native effort strings and template switch booleans. Focused18/3
passed with the independent candidate enabled, zero provider calls
([log](candidate-offline.log)). Full offline537/77 passed; release compilation
passed. Additional final voice regression checks verify different model lists,
provider switching/default fallback and same-ID model/endpoint edits.

Luna hit its usage limit before delivering completed live-probe evidence. No
live result is claimed for this candidate. Root sent no live inference requests
in this task, and no further provider calls were made after the December6 user
restriction. Historical December5 live tests used an older configuration.

## Native UI

Manual CUA check of freshly extracted scratch build0.2.7-uat.20261205.4 using an
isolated0600 home: New Chat; provider/model labels and resolved defaults visible;
Speech menu contains both exact Qwen3-TTS0.6B/1.7B models; select1.7B; Voice menu
shows all nine saved voices; select aiden; chat shows aiden. Inkling menu shows
none/minimal/low/medium/high/xhigh/max with high default. Switch chat to Qwen;
menu shows off/low/medium/xhigh with xhigh default. No Send, microphone, speech or
discovery action. Theme remains next to Settings. Normal Quit. The manual GUI process was bound by its absolute bundle path; its PID was not
retained. Attempted-driver PIDs are present in the process traces. Candidate settings remain unchanged.

Earlier bounded Accessibility-driver attempts failed on transient popup state
and text matching. They are harness failures, not passes. That experimental
script was removed; sanitized attempt logs and process traces are retained.
Manual CUA replaces only the menu checks described above. Empty-state and distinct
voice-list behavior are covered by source/component checks, not a claimed native
empty-state screenshot. Process traces are scoped attempted-run evidence, not
new full privacy acceptance or OS/provider erasure proof.

## Documentation and release

The configuration skill now provides complete minimal overrides including required
extraJSON, preserves existing fields, explains exact-template research when a
renamed model cannot be found online, distinguishes native none from Off, and
requires per-model source/default/probe records. It explains model-scoped voice
GETs and separate profiles for multiple audio models. Skill validation and docs
consistency pass. README HTML, guide and sanitized generic example remain required
release payloads. The local Luna candidate stays in development evidence, not the
release example. Final package integrity is recorded in package-validation.json.

Limitations: live effort effects, inference with this new candidate, physical
microphone, real TTS/STT, subjective audio quality, minimum OS/Intel, quarantine,
notarization and broad privacy acceptance are not newly claimed.

Final delivery: local **0.2.7-uat.20261206.3**. The production executable and
configuration guide are identical to the manually checked scratch bundle; only
the final build label/signature and updated release documentation differ.
The intermediate December6 .1/.2 packages are superseded documentation snapshots.
Final voice-focused3/2 passes (the opt-in candidate test returns without its env;
the separate18/3 run above exercises all28 choices). No model calls.
