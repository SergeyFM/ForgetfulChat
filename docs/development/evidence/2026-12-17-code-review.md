# Code review · 2026-12-17

Reviewed the working tree over 2f50788, including local 0.2.9-uat.20261216.5 changes on macOS 26.7.1 (25G241). Source paths below are relative to Sources. This report is the only project file added by the review. No production changes, live provider requests for the probes, or release acceptance claims.

## High · R-04, R-09, R-12 · Wrong input on regeneration

In ForgetfulChat/State/ChatsStore.swift lines 1190–1196, current-settings regeneration searches backward for any user turn without an image prompt and makes it eligible for context. Complete a photo recreation, send a plain question that fails, delete only that question (lines 167–190), switch chat providers and choose Use Current Settings on the failure. The search now selects the recreation source, clears its preparation flag on the request copy and includes its photo via Core/RequestBuilder.swift lines 85–92 and 421–426. This defeats the text-only history rule. Traced in source. Bind the response to its originating user ID and refuse to rebuild when missing. Test the outgoing body with two synthetic destinations.

## High · R-07, R-09 · Unrequested batches

An extracted Swift probe of ReferenceMatch.intent (ForgetfulChat/Core/ReferenceMatch.swift lines 29–53) returned run(40) for “Recreate this photo, do not run 40 turns”, run(5) for “Recreate this photo in 2–5 turns” and run(4) for “Recreate this photo 3 or 4 times”. With a photo and valid routes, ChatsStore.swift lines 608–611 dispatch the result. Require an affirmative, unambiguous count. Test that these cases cause zero provider calls before clarification.

## High · R-07, R-09 · Text and vector requests become raster jobs

The same probe returned run(1) for “Make a single sentence describing this photo” and “Draw this photo as an SVG once”. The latter also returned true from isVectorSourceRequest. ChatsStore.swift lines 585–615 apply the recreation decision before vector routing. Give vector requests precedence and require explicit recreation intent before interpreting single or once. Assert that neither request reaches the image provider.

## Medium · R-14 · Unusable recovery actions

A vision timeout produces a retryable notice on an assistant created without a snapshot (ChatsStore.swift lines 885–886). ForgetfulChatApp/TranscriptViews.swift lines 239–247 offer Retry and Use Current Settings. Both store methods reject missing snapshots (lines 1092–1094 and 1144–1148). Traced in source. Provide a bounded restart from the reference and candidate or hide unavailable actions and explain how to restart. Test timeouts at both analysis and comparison.

## Medium · R-07, R-09 · Memory reservation misses image preparation

State/MemoryBudget.swift lines 199–200 reserve 10 MiB. Core/RequestBuilder.swift lines 85–92, 113–134 and 421–426 materialize original base64 images before resizing, trimming and checking the wire limit. A supported 12 MiB generated candidate alone needs 16 MiB of base64 before resizing. This synchronous path runs through the main-actor store. Traced allocation order only, without measuring peak RSS or latency. Resize from bytes before encoding, reserve scratch space and test a large candidate with limited remaining budget.

## Verification · R-16

- sh scripts/test-core.sh exited 0 with 550 passing tests across 78 runs, including the Voice Mode layout test.
- sh scripts/build.sh -c release exited 0 with warnings using the script-selected macOS 26.5 SDK.
- Swift probes using the extracted classifiers exited 0 and printed the decisions recorded above.
- git diff --check and python3 scripts/check_docs.py exited 0.
- Next priority is reproducing the regeneration path with a recording fake transport and adding negative routing tests before release.
