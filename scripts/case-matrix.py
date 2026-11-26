#!/usr/bin/env python3
"""Run focused probes across the acceptance matrix with scripted loopback responses.

This module owns case definitions, a loopback-only mock endpoint, candidate-bound
lifecycle evidence, and append-only per-case receipts. The current GUI driver
exercises a bounded subset of each probe; a passed probe is not full scenario coverage.
"""
from __future__ import annotations

import argparse
import errno
import fcntl
import hashlib
import http.client
import http.server
import json
import os
import plistlib
import platform
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
DRIVER_SOURCE = ROOT / "scripts/privacy-driver.swift"
FIXTURE_SOURCE = ROOT / "scripts/fixtures/gui-smoke-settings.json"
RECEIPT = ROOT / "docs/development/evidence/final-gates-20261110/case-matrix-20261112/receipt.json"
EXPECTED_SHA256 = "7ca2c510db5986f2950d81fc60f24584fec52359f1f04d582ea4152b0a6924df"
EXPECTED_BUNDLE_ID = "com.sergeyfm.ForgetfulChat"

# Stimulus and expected text match the pilot rows in acceptance.md exactly.
# `probe` and `fixture` describe only what this partial runner actually exercises.
CASES: dict[str, dict[str, Any]] = {
    "STATE-01": {
        "stimulus": "Add two chats, edit independent drafts/chips, rename, switch, delete active/inactive/last",
        "expected": "IDs unique; drafts isolated; naming rules deterministic; correct survivor selected; last returns Welcome",
        "probe": None,
        "fixture": {"name": "no-provider-request", "response_shape": "No HTTP response; this state-only case must not need inference."},
    },
    "STATE-02": {
        "stimulus": "Change model/provider; remove referenced provider; edit defaults during a request",
        "expected": "Next new send uses new choice; captured request unchanged; disconnected chats disabled; no silent reroute",
        "probe": "Send one synthetic chat request; provider-settings mutation and in-flight request mutation are not automated.",
        "fixture": {"name": "state-settings-sse", "response_shape": "HTTP 200 text/event-stream; content delta, finish_reason stop, and [DONE]."},
    },
    "STATE-03": {
        "stimulus": "Empty/attachment-only send, repeated Enter during request, four busy chats then fifth; selected-chat Stop",
        "expected": "Empty blocked; attachment-only allowed; no duplicate sends; fifth retains draft; only selected operation canceled within 2 s",
        "probe": "Send one synthetic chat request; the immediate fixture does not hold a request open for busy/Stop inspection.",
        "fixture": {"name": "state-busy-single-shot", "response_shape": "HTTP 200 text/event-stream; immediate content delta, terminal stop, and [DONE]."},
    },
    "STATE-04": {
        "stimulus": "Switch/delete chat during stream, callbacks after cancellation, concurrent image/text in same chat",
        "expected": "Other chat runs independently; deleted chat is not recreated; stale chunks ignored; only one operation per chat",
        "probe": "Send one synthetic chat request; the immediate fixture does not exercise cancellation or late callbacks.",
        "fixture": {"name": "state-late-single-shot", "response_shape": "HTTP 200 text/event-stream; immediate content delta, terminal stop, and [DONE]."},
    },
    "STATE-05": {
        "stimulus": "Retry failed stream; Stop partial; regenerate success/failure/Stop; delete old provider",
        "expected": "Same user turn, snapshot reused; partial excluded from context; success replaces all old parts; failure keeps old result; missing provider needs explicit choice",
        "probe": "Send two synthetic chat turns to exercise the queued 503-then-200 fixture; this does not automate Retry or regeneration.",
        "fixture": {"name": "retry-regenerate-sequence", "response_shape": "First chat POST returns synthetic HTTP 503 JSON; subsequent chat POSTs return synthetic HTTP 200 SSE; no live provider retry."},
    },
    "STATE-06": {
        "stimulus": "Serialize multi-turn native/tag thoughts, errors, file cards, images and attachments; system override empty/set",
        "expected": "Only eligible chat turns, original answer once, attachments once; no thought/error/image-generation replay; one or zero system messages with correct precedence",
        "probe": "Send one synthetic chat request with a reasoning delta for request-context inspection.",
        "fixture": {"name": "context-serialization-sse", "response_shape": "HTTP 200 SSE with reasoning_content delta, content delta, finish_reason stop, and [DONE]."},
    },
    "API-01": {
        "stimulus": "Base `/v1/`, custom relative paths, duplicated suffix, userinfo/query/traversal, remote HTTP",
        "expected": "Correct URL joining; invalid values rejected; remote HTTP needs explicit opt-in; no TLS bypass",
        "probe": "Send one synthetic chat request to the loopback endpoint and record its observed path.",
        "fixture": {"name": "url-join-chat-sse", "response_shape": "HTTP 200 SSE; request path recorded without query/body."},
    },
    "API-02": {
        "stimulus": "none/bearer/header auth; custom Authorization casing; duplicate/CRLF/protected headers",
        "expected": "Exact merge policy; empty required secret invalid; no duplicate case-folded headers or header injection; protected transport fields blocked",
        "probe": "Send one synthetic chat request and record header names/presence only; never persist a secret value.",
        "fixture": {"name": "auth-header-chat-sse", "response_shape": "HTTP 200 SSE; mock observes authorization presence and header names only, never values."},
    },
    "API-03": {
        "stimulus": "Standard models envelope, bare-array opt-in, duplicates, malformed entries, TTS/ASR metadata, unknown capabilities",
        "expected": "Correct list path; manual list preserved; known non-chat not defaulted; unknown labeled; no billable probes; failed discovery preserves old list",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; provider model discovery and manual-list preservation are not automated.",
        "fixture": {"name": "models-list-and-chat-sse", "response_shape": "GET /v1/models returns a synthetic model-list JSON envelope if requested; chat POST returns HTTP 200 SSE."},
    },
    "API-04": {
        "stimulus": "Typed defaults/model overrides/extra JSON/omissions/UI values; reserved fields, depth/size overflow",
        "expected": "Documented precedence and omissions; reserved payload/credential injection rejected; unknown optional provider parameters preserved",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; settings-field edits, typed-value validation, and request-parameter precedence are not automated.",
        "fixture": {"name": "typed-defaults-chat-sse", "response_shape": "HTTP 200 SSE completion; no typed parameter override is submitted by this probe."},
    },
    "API-05": {
        "stimulus": "first-byte/idle/total deadlines; endless keepalive; operation POST redirect; external signed asset",
        "expected": "Correct independent deadlines; keepalive cannot defeat total limit; POST redirect rejected; asset request sends no provider headers/cookies/query in errors",
        "probe": "Send one synthetic chat request; the mock returns the scripted POST redirect and records any follow-up route; timeout, keepalive, and external-asset controls are not automated.",
        "fixture": {"name": "post-redirect-302", "response_shape": "Chat POST returns HTTP 302 with a loopback Location; GET /redirect-target returns HTTP 200 if requested."},
    },
    "API-06": {
        "stimulus": "Four parallel operations reaching RAM/request limits; cancellation/failure/success cleanup",
        "expected": "Shared budget reserved before decode/allocation; byte/request caps reject incrementally; all terminal paths release reservations",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; concurrency, bounded-buffer pressure, and cancellation cleanup are not automated.",
        "fixture": {"name": "bounded-operation-chat-sse", "response_shape": "HTTP 200 SSE completion with synthetic content, finish_reason stop, and [DONE]."},
    },
    "SSE-01": {
        "stimulus": "Valid events split at every UTF-8/JSON/CRLF boundary",
        "expected": "Same exact answer as unsplit source, no dropped bytes or replacement characters",
        "probe": "Send one synthetic chat request against the standard completion stream; arbitrary UTF-8, JSON, and CRLF chunk-boundary fragmentation is not scripted.",
        "fixture": {"name": "standard-sse-completion", "response_shape": "HTTP 200 SSE with content, finish_reason stop, and [DONE]."},
    },
    "SSE-02": {
        "stimulus": "Multiline data event, comments, role-only/keepalive, empty choices usage",
        "expected": "SSE event assembly correct; no blank assistant bubble; heartbeat resets idle only",
        "probe": "Send one synthetic chat request against a stream containing a comment, a multiline data event, a role-only delta, content, finish_reason, and [DONE]; heartbeat-timeout behavior is not automated.",
        "fixture": {"name": "multiline-comment-role-sse", "response_shape": "HTTP 200 SSE with comment, multiline JSON data, role-only and content deltas, finish_reason, and [DONE]."},
    },
    "SSE-03": {
        "stimulus": "Choice index 0/1, finish_reason sibling, stop/length/content_filter/tool_calls",
        "expected": "Only index 0 output; appropriate completion/truncation/filter/unsupported notices; no tool execution",
        "probe": "Send one synthetic chat request against a two-choice stream; only the resulting visible reply is waited for, not every index/finish-reason policy.",
        "fixture": {"name": "multi-choice-index-sse", "response_shape": "HTTP 200 SSE with index 0 and index 1 content choices, followed by index 0 stop and [DONE]."},
    },
    "SSE-04": {
        "stimulus": "EOF with finish_reason, EOF without terminal, DONE without finish_reason",
        "expected": "First/third complete; second interrupted failure retaining partial text",
        "probe": "Send one synthetic chat request against an SSE stream that ends after a stop finish_reason without [DONE]; the other documented EOF/terminal combinations are not automated.",
        "fixture": {"name": "finish-reason-eof-sse", "response_shape": "HTTP 200 SSE with a content delta and finish_reason stop, ending at EOF without [DONE]."},
    },
    "SSE-05": {
        "stimulus": "Invalid JSON/UTF-8, oversized event/answer, provider error midstream",
        "expected": "Bounded terminal error, no swallowed event or unlimited buffer; partial visible but excluded from future context",
        "probe": "Send one synthetic chat request against an HTTP 200 stream with malformed JSON data; the runner records fixture delivery but does not assert the app error presentation.",
        "fixture": {"name": "invalid-json-sse", "response_shape": "HTTP 200 text/event-stream containing malformed JSON data followed by [DONE]."},
    },
    "SSE-06": {
        "stimulus": "Cancel at headers/thought/answer/DONE races; late chunks",
        "expected": "Task token invalidated, local completion <=2 s; no failed notice for normal Stop, no subsequent mutation",
        "probe": "Send one synthetic chat request against the standard completion stream; user cancellation, late callbacks, and cleanup timing are not automated.",
        "fixture": {"name": "cancellation-completion-sse", "response_shape": "HTTP 200 SSE with content, finish_reason stop, and [DONE]; no deliberate cancellation is triggered."},
    },
    "THOUGHT-01": {
        "stimulus": "Each default native alias, two aliases in same delta, custom nested string path",
        "expected": "First matching field per delta only, complete streamed thought; invalid/nonstring fields safely ignored",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-02": {
        "stimulus": "Both default tag pairs, delimiters split at every character, repeated pairs",
        "expected": "Same exact separated thought/answer independent of chunk boundaries",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-03": {
        "stimulus": "Unclosed opener, orphan closer, incomplete opener prefix at end, nested opener",
        "expected": "Unclosed body stays thought; orphan closer/prefix literal answer; nested opener literal thought; no completion-time rerouting",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-04": {
        "stimulus": "Markers inside inline/fenced code with streaming fence splits",
        "expected": "Code content stays code/answer, never extracted as thoughts",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-05": {
        "stimulus": "auto native-first/marker-first, both, native, markers, off",
        "expected": "Exact source selection policy; auto strips duplicate marker channel when native wins; both may append duplicates by explicit choice",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-06": {
        "stimulus": "Per-model override vs provider profile; invalid/duplicate/oversized delimiters/paths",
        "expected": "Exact model match overrides; validation failure prevents Save; no regex/code evaluation",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "THOUGHT-07": {
        "stimulus": "Thought-only response, Stop/error during thought, regenerate failure/success",
        "expected": "Display retained; no empty assistant context; old thought survives failed candidate, replaced with answer on success",
        "probe": "Send one synthetic chat request with one synthetic reasoning_content delta and a visible content delta; native/tagged aliases, ordering variants, and persistence are not automated.",
        "fixture": {"name": "reasoning-content-sse", "response_shape": "HTTP 200 SSE with reasoning_content, content, finish_reason stop, and [DONE]."},
    },
    "MD-01": {
        "stimulus": "ATX 1–6, paragraphs, quotes, ordered/unordered nested lists, pipe tables/alignment",
        "expected": "Native block structure matches fixtures; lists capped at four levels; table cells/inline text exact",
        "probe": "Send one synthetic chat request whose response contains the scripted Markdown sample; rendered layout, copy behavior, and related UI controls are not asserted.",
        "fixture": {"name": "markdown-heading-list", "response_shape": "HTTP 200 SSE whose content delta contains the scripted Markdown sample and normal terminal frames."},
    },
    "MD-02": {
        "stimulus": "Backtick/tilde fences with language, long lines, literal tags, Copy",
        "expected": "Code preserved exactly, label correct, horizontal scroll; explicit Copy only",
        "probe": "Send one synthetic chat request whose response contains the scripted Markdown sample; rendered layout, copy behavior, and related UI controls are not asserted.",
        "fixture": {"name": "markdown-fenced-code", "response_shape": "HTTP 200 SSE whose content delta contains the scripted Markdown sample and normal terminal frames."},
    },
    "MD-03": {
        "stimulus": "Incomplete fences/tables/inline constructs during streaming",
        "expected": "Incomplete text stays readable literal; completed blocks reparse without duplicate content",
        "probe": "Send one synthetic chat request whose response contains the scripted Markdown sample; rendered layout, copy behavior, and related UI controls are not asserted.",
        "fixture": {"name": "markdown-table", "response_shape": "HTTP 200 SSE whose content delta contains the scripted Markdown sample and normal terminal frames."},
    },
    "MD-04": {
        "stimulus": "Raw HTML, scripts, markdown images, unsupported math, links",
        "expected": "Literal unsupported content; no script/remote image fetch; link opens only on click",
        "probe": "Send one synthetic chat request whose response contains the scripted Markdown sample; rendered layout, copy behavior, and related UI controls are not asserted.",
        "fixture": {"name": "markdown-literal-html-math", "response_shape": "HTTP 200 SSE whose content delta contains the scripted Markdown sample and normal terminal frames."},
    },
    "IMG-01": {
        "stimulus": "b64_json/url results, response_format omitted, custom auth/headers, omitted size",
        "expected": "Correct configured request; first image decoded in RAM; actual MIME/extension retained",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; no image-generation control is invoked, so the b64_json response route is exercised only by the unit fixture check.",
        "fixture": {"name": "image-b64-json", "response_shape": "POST /v1/images/generations returns HTTP 200 JSON with data[0].b64_json containing a synthetic PNG data string; IMG-02 uses malformed base64."},
    },
    "IMG-02": {
        "stimulus": "Malformed base64, wrong magic/MIME, excessive pixels/bytes, chunked URL",
        "expected": "Safe inline error with bounded reads/allocation; no temp file or oversized decode",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; no image-generation control is invoked, so the b64_json response route is exercised only by the unit fixture check.",
        "fixture": {"name": "image-b64-json-invalid-payload", "response_shape": "POST /v1/images/generations returns HTTP 200 JSON with data[0].b64_json containing a synthetic PNG data string; IMG-02 uses malformed base64."},
    },
    "IMG-03": {
        "stimulus": "Generate header and /imagine; empty prompt; pending attachments",
        "expected": "Same prompt-only request; empty blocked; attachments retained and excluded; generated turn excluded from later chat context",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; no image-generation control is invoked, so the b64_json response route is exercised only by the unit fixture check.",
        "fixture": {"name": "image-b64-json", "response_shape": "POST /v1/images/generations returns HTTP 200 JSON with data[0].b64_json containing a synthetic PNG data string; IMG-02 uses malformed base64."},
    },
    "IMG-04": {
        "stimulus": "Stop, timeout, Retry, regenerate failure/success",
        "expected": "Shared lifecycle semantics; no duplicate user prompt; previous image kept on failed regeneration",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; no image-generation control is invoked, so the b64_json response route is exercised only by the unit fixture check.",
        "fixture": {"name": "image-b64-json", "response_shape": "POST /v1/images/generations returns HTTP 200 JSON with data[0].b64_json containing a synthetic PNG data string; IMG-02 uses malformed base64."},
    },
    "FILE-01": {
        "stimulus": "Filename fence vs `swift` fence, open fence completed incrementally",
        "expected": "File only for valid basename/extension; code unchanged; card appears on completed fence once",
        "probe": "Send one synthetic chat request whose response contains the scripted file/link sample; opening, downloading, and saving a file are not automated.",
        "fixture": {"name": "file-file-card-code", "response_shape": "HTTP 200 SSE with the scripted file/link sample in the content delta and normal terminal frames."},
    },
    "FILE-02": {
        "stimulus": "base64 with/without name, data URI, whitespace, invalid padding",
        "expected": "Exact decoded bytes/safe fallback name; invalid encoding is card error, not crash",
        "probe": "Send one synthetic chat request whose response contains the scripted file/link sample; opening, downloading, and saving a file are not automated.",
        "fixture": {"name": "file-data-url", "response_shape": "HTTP 200 SSE with the scripted file/link sample in the content delta and normal terminal frames."},
    },
    "FILE-03": {
        "stimulus": "File URL with query/trailing punctuation, ordinary link, unsupported scheme",
        "expected": "Suffix/punctuation rules; URL card has no size fetch; unsupported scheme ignored; no automatic network",
        "probe": "Send one synthetic chat request whose response contains the scripted file/link sample; opening, downloading, and saving a file are not automated.",
        "fixture": {"name": "file-ordinary-link", "response_shape": "HTTP 200 SSE with the scripted file/link sample in the content delta and normal terminal frames."},
    },
    "FILE-04": {
        "stimulus": "Duplicate incremental parses, unsafe path/control/long filename",
        "expected": "Stable source-range identity; one companion per match; sanitized basename <=128 characters",
        "probe": "Send one synthetic chat request whose response contains the scripted file/link sample; opening, downloading, and saving a file are not automated.",
        "fixture": {"name": "file-unsafe-filename", "response_shape": "HTTP 200 SSE with the scripted file/link sample in the content delta and normal terminal frames."},
    },
    "FILE-05": {
        "stimulus": "Download beyond cap, expired URL, cross-origin/downgrade redirect, error echo",
        "expected": "Cancel safely with actionable card error; no credential forwarding or raw sensitive error body",
        "probe": "Send one synthetic chat request whose response contains the scripted file/link sample; opening, downloading, and saving a file are not automated.",
        "fixture": {"name": "file-expired-file-link", "response_shape": "HTTP 200 SSE with the scripted file/link sample in the content delta and normal terminal frames."},
    },
    "ATT-01": {
        "stimulus": "PNG/JPEG/WebP, GIF, HEIC with metadata",
        "expected": "Vision parts match converted MIME; GIF first frame; bounded resize/pixels; metadata removed in RAM",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "ATT-02": {
        "stimulus": "UTF-8/BOM, multibyte character at 512 KiB boundary, embedded backticks",
        "expected": "Valid UTF-8 truncation and note; wrapping fence cannot be broken by source text",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "ATT-03": {
        "stimulus": "Invalid UTF-8 known-text file, small binary, oversized binary",
        "expected": "Invalid text explained; <=1 MiB exact base64; larger binary name/size note with no full read",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "ATT-04": {
        "stimulus": "Directory/package/symlink/unreadable/changing file",
        "expected": "Per-file rejection, no crash, no bookmark or retained private path",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "ATT-05": {
        "stimulus": "Count 10/11, image >20 MiB, aggregate >40 MiB, encoded body >10 MiB",
        "expected": "Exact boundaries; excess rejected before send; accepted chips/draft preserved",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "ATT-06": {
        "stimulus": "Remove chip/delete chat/quit while reading",
        "expected": "Canceled read/access released; no late chip resurrection or disk staging",
        "probe": "Send one synthetic chat request with the existing fill-then-press path; attachment selection/drop and attachment-specific request inspection are not automated.",
        "fixture": {"name": "attachment-unexercised-chat-sse", "response_shape": "HTTP 200 SSE completion; no attachment is supplied by the current driver."},
        "partial_reason": "Attachment selection/drop and attachment-specific payload inspection are outside the current driver; this execution is partial by design.",
    },
    "CFG-01": {
        "stimulus": "Codable round-trip, missing config, schema newer than 1, malformed/oversized JSON",
        "expected": "Round-trip settings only; missing defaults/no write; unsupported/corrupt disabled networking and recovery UI",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; settings editing, save/reload, and configuration-field assertions are not automated.",
        "fixture": {"name": "settings-unmodified-chat-sse", "response_shape": "HTTP 200 SSE completion; the case-specific settings mutation is not applied by this probe."},
    },
    "CFG-02": {
        "stimulus": "Edit settings and appearance preview; Cancel/Save; invalid field; failed write",
        "expected": "Cancel restores committed config/theme; valid Save atomic; invalid Save disabled; failure keeps old config and draft",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; settings editing, save/reload, and configuration-field assertions are not automated.",
        "fixture": {"name": "settings-unmodified-chat-sse", "response_shape": "HTTP 200 SSE completion; the case-specific settings mutation is not applied by this probe."},
        "partial_reason": "The required settings-field edit/save control is outside the current driver; this execution is partial by design.",
    },
    "CFG-03": {
        "stimulus": "File/dir symlinks, permissions, interrupted temp write, next launch",
        "expected": "Symlinks rejected; dir 0700/file and temps 0600; stale app-owned settings temps safely removed; no personal data backup",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; settings editing, save/reload, and configuration-field assertions are not automated.",
        "fixture": {"name": "settings-unmodified-chat-sse", "response_shape": "HTTP 200 SSE completion; the case-specific settings mutation is not applied by this probe."},
    },
    "CFG-04": {
        "stimulus": "Unknown fonts, missing selected model, provider removed during request",
        "expected": "Font fallback; disconnected selection visible; in-flight snapshot stable; retry requires valid explicit provider choice",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; settings editing, save/reload, and configuration-field assertions are not automated.",
        "fixture": {"name": "settings-unmodified-chat-sse", "response_shape": "HTTP 200 SSE completion; the case-specific settings mutation is not applied by this probe."},
        "partial_reason": "The required settings-field edit/save control is outside the current driver; this execution is partial by design.",
    },
    "ERR-01": {
        "stimulus": "400/401/403/429/500, JSON/HTML errors containing credentials and sent text",
        "expected": "Bounded sanitized <=1024-character notice; no raw body/headers/query; corrective vs retry actions as specified",
        "probe": "Send one synthetic chat request and record the scripted HTTP 401 response; authentication-error UI and recovery behavior are not asserted.",
        "fixture": {"name": "http-401-auth-error", "response_shape": "Chat POST returns HTTP 401 application/json with a synthetic error envelope."},
    },
    "ERR-02": {
        "stimulus": "Offline/DNS/TLS/deadline/stream interruption",
        "expected": "Stable safe error; no crash/content log; partial retained; no automatic POST replay",
        "probe": "Send one synthetic chat request and record the scripted HTTP 503 response; transport-error UI and retry behavior are not asserted.",
        "fixture": {"name": "http-503-transport-error", "response_shape": "Chat POST returns HTTP 503 application/json with a synthetic error envelope."},
    },
    "ERR-03": {
        "stimulus": "429 Retry-After; repeated Retry click; image retry",
        "expected": "Suggested wait only; one attempt at a time; user prompted about possible new billable request",
        "probe": "Send one synthetic chat request and record the scripted HTTP 429 response and Retry-After header name; rate-limit UI and retry behavior are not asserted.",
        "fixture": {"name": "http-429-retry-after", "response_shape": "Chat POST returns HTTP 429 application/json with Retry-After response header."},
    },
    "ERR-04": {
        "stimulus": "Save/config/local validation failure",
        "expected": "Error remains at relevant control; chat unaffected; old settings/file preserved",
        "probe": "Send one synthetic chat request through the existing fill-then-press path; the save-failure control and user-visible local-save failure are not automated.",
        "fixture": {"name": "save-failure-unmodified-chat-sse", "response_shape": "HTTP 200 SSE completion; no save-failure control is activated by this probe."},
        "partial_reason": "The save-failure control is outside the current driver; this execution is partial by design.",
    },
}

LAUNCHER_SOURCE = r'''import AppKit
import Foundation
@main struct CandidateLauncher {
    static func main() async {
        guard CommandLine.arguments.count == 3 else { exit(64) }
        let bundleURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).standardizedFileURL
        let home = CommandLine.arguments[2]
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        config.promptsUserIfNeeded = false
        config.environment = ["HOME": home, "CFFIXED_USER_HOME": home]
        do {
            let app = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: config)
            let path = app.bundleURL?.standardizedFileURL.path ?? ""
            print("LAUNCH " + String(app.processIdentifier) + " " + (app.bundleIdentifier ?? "") + " " + (path == bundleURL.path ? "MATCH" : "MISMATCH"))
            fflush(stdout)
            let start = ProcessInfo.processInfo.systemUptime
            while !app.isTerminated && ProcessInfo.processInfo.systemUptime - start < 120 {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard app.isTerminated else { exit(2) }
            print("TERMINATED " + String(app.processIdentifier))
        } catch { fputs("LAUNCH_FAILED\\n", stderr); exit(1) }
    }
}'''


class CaseError(RuntimeError):
    """A bounded setup, fixture, or GUI-driver failure for one acceptance case."""


class CaseMockHandler(http.server.BaseHTTPRequestHandler):
    """Serve scripted loopback responses and retain metadata without bodies or secret values."""
    protocol_version = "HTTP/1.1"

    def _serve_fixture(self, method: str) -> None:
        """Discard request bytes, record safe metadata, and serve the route's finite queue."""
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length < 0:
                self.send_error(400)
                return
            if length > 2_000_000:
                path = self.path.split("?", 1)[0]
                record = {
                    "method": method, "path": path, "status": 413,
                    "request_bytes": length,
                    "authorization_present": bool(self.headers.get("Authorization")),
                    "header_names": sorted({name.lower() for name in self.headers.keys()}),
                }
                with self.server.fixture_lock:  # type: ignore[attr-defined]
                    self.server.observations.append(record)  # type: ignore[attr-defined]
                self.send_error(413)
                return
            if length:
                self.rfile.read(length)
            path = self.path.split("?", 1)[0]
            record = {
                "method": method, "path": path, "request_bytes": length,
                "authorization_present": bool(self.headers.get("Authorization")),
                "header_names": sorted({name.lower() for name in self.headers.keys()}),
            }
            with self.server.fixture_lock:  # type: ignore[attr-defined]
                route = (method, path)
                index = self.server.route_indices.get(route, 0)  # type: ignore[attr-defined]
                self.server.route_indices[route] = index + 1  # type: ignore[attr-defined]
                queue = fixture_queue_for(self.server.case_id, method, path)  # type: ignore[attr-defined]
                status, content_type, body, headers = queue[min(index, len(queue) - 1)]
                record["status"] = status
                self.server.observations.append(record)  # type: ignore[attr-defined]
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            for name, value in headers.items():
                if value == "__CASE_MOCK_REDIRECT__":
                    port = self.server.server_address[1]  # type: ignore[attr-defined]
                    value = f"http://127.0.0.1:{port}/redirect-target"
                self.send_header(name, value)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            return

    def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler interface.
        """Serve a case-specific GET fixture while logging only request metadata."""
        self._serve_fixture("GET")

    def do_POST(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler interface.
        """Serve a case-specific POST fixture while discarding its request body."""
        self._serve_fixture("POST")

    def log_message(self, _format: str, *_args: Any) -> None:
        """Suppress BaseHTTPRequestHandler's request-line logging."""
        return


def sse_completion(content: str, reasoning: str | None = None) -> bytes:
    """Serialize a bounded synthetic OpenAI-compatible SSE completion."""
    frames: list[bytes] = []
    if reasoning is not None:
        payload = {"choices": [{"index": 0, "delta": {"reasoning_content": reasoning}, "finish_reason": None}]}
        frames.append(("data: " + json.dumps(payload, separators=(",", ":")) + "\n\n").encode())
    payload = {"choices": [{"index": 0, "delta": {"content": content}, "finish_reason": None}]}
    frames.append(("data: " + json.dumps(payload, separators=(",", ":")) + "\n\n").encode())
    frames.append(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\n')
    frames.append(b"data: [DONE]\n\n")
    return b"".join(frames)


Fixture = tuple[int, str, bytes, dict[str, str]]


def fixture_queue_for(
    case_id: str, method: str = "POST", path: str = "/v1/chat/completions"
) -> tuple[Fixture, ...]:
    """Return bounded scripted responses for one case and route; queues repeat their last item."""
    if case_id not in CASES:
        raise CaseError(f"Unknown acceptance case: {case_id}")
    route = path.split("?", 1)[0]
    no_headers: dict[str, str] = {}

    if method == "GET":
        if case_id == "API-03" and route == "/v1/models":
            body = json.dumps({
                "object": "list",
                "data": [{"id": "synthetic-model", "object": "model", "owned_by": "synthetic"}],
            }, separators=(",", ":")).encode()
            return ((200, "application/json; charset=utf-8", body, no_headers),)
        if case_id == "API-05" and route == "/redirect-target":
            return ((200, "application/octet-stream", b"synthetic redirect target", no_headers),)
        body = b'{"error":{"message":"synthetic route not found"}}'
        return ((404, "application/json; charset=utf-8", body, no_headers),)
    if method != "POST":
        body = b'{"error":{"message":"synthetic method not allowed"}}'
        return ((405, "application/json; charset=utf-8", body, no_headers),)

    if route == "/v1/images/generations" and case_id.startswith("IMG-"):
        encoded_png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII="
        image_data = "not-valid-base64" if case_id == "IMG-02" else encoded_png
        body = json.dumps({"created": 0, "data": [{"b64_json": image_data}]}, separators=(",", ":")).encode()
        return ((200, "application/json; charset=utf-8", body, no_headers),)

    if route != "/v1/chat/completions":
        body = b'{"error":{"message":"synthetic route not found"}}'
        return ((404, "application/json; charset=utf-8", body, no_headers),)
    if case_id == "STATE-05":
        retry_error: Fixture = (
            503, "application/json; charset=utf-8",
            b'{"error":{"message":"synthetic retry fixture"}}', no_headers,
        )
        completion: Fixture = (
            200, "text/event-stream; charset=utf-8",
            sse_completion("Synthetic pilot reply"), no_headers,
        )
        return retry_error, completion
    if case_id == "API-05":
        return ((
            302, "text/plain; charset=utf-8", b"synthetic redirect fixture",
            {"Location": "__CASE_MOCK_REDIRECT__"},
        ),)
    if case_id == "ERR-01":
        return ((401, "application/json; charset=utf-8", b'{"error":{"message":"synthetic authentication failure"}}', no_headers),)
    if case_id == "ERR-02":
        return ((503, "application/json; charset=utf-8", b'{"error":{"message":"synthetic transport failure"}}', no_headers),)
    if case_id == "ERR-03":
        return ((429, "application/json; charset=utf-8", b'{"error":{"message":"synthetic rate limit"}}', {"Retry-After": "60"}),)
    if case_id == "SSE-02":
        body = (
            b": synthetic keepalive\n\n"
            b'data: {"choices":[\n'
            b'data: {"index":0,"delta":{"role":"assistant"},"finish_reason":null}]}\n\n'
            b'data: {"choices":[{"index":0,"delta":{"content":"Synthetic pilot reply"},"finish_reason":null}]}\n\n'
            b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\n'
            b"data: [DONE]\n\n"
        )
        return ((200, "text/event-stream; charset=utf-8", body, no_headers),)
    if case_id == "SSE-03":
        body = (
            b'data: {"choices":[{"index":0,"delta":{"content":"Synthetic pilot reply"},"finish_reason":null},'
            b'{"index":1,"delta":{"content":"synthetic decoy"},"finish_reason":null}]}\n\n'
            b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\n'
            b"data: [DONE]\n\n"
        )
        return ((200, "text/event-stream; charset=utf-8", body, no_headers),)
    if case_id == "SSE-05":
        return ((200, "text/event-stream; charset=utf-8", b"data: {not-json}\n\ndata: [DONE]\n\n", no_headers),)

    content = {
        "MD-01": "Synthetic pilot reply\\n\\n# Heading\\n\\n- item",
        "MD-02": 'Synthetic pilot reply\\n\\n```swift\\nprint("synthetic")\\n```',
        "MD-03": "Synthetic pilot reply\\n\\n| a | b |\\n| - | - |\\n| 1 | 2 |",
        "MD-04": "Synthetic pilot reply\\n\\n<em>literal HTML probe</em> and $x^2$",
        "FILE-01": 'Synthetic pilot reply\\n\\n```file:note.txt\\nsynthetic file\\n```\\n\\n```swift\\nlet value = 1\\n```',
        "FILE-02": "Synthetic pilot reply\\n\\nFile data fixture: data:text/plain;base64,c3ludGhldGlj",
        "FILE-03": "Synthetic pilot reply\\n\\n[ordinary link](https://example.invalid/item.txt?name=synthetic).",
        "FILE-04": "Synthetic pilot reply\\n\\n```../../unsafe.txt\\nsynthetic file\\n```",
        "FILE-05": "Synthetic pilot reply\\n\\n[synthetic file](https://example.invalid/expired-file)",
    }.get(case_id, "Synthetic pilot reply")
    reasoning = "Synthetic thought fixture" if case_id.startswith("THOUGHT-") or case_id == "STATE-06" else None
    return ((200, "text/event-stream; charset=utf-8", sse_completion(content, reasoning), no_headers),)


def configure_mock_server(server: http.server.ThreadingHTTPServer, case_id: str) -> None:
    """Initialize case identity, route counters, and metadata-only observations."""
    if case_id not in CASES:
        raise CaseError(f"Unknown acceptance case: {case_id}")
    server.case_id = case_id  # type: ignore[attr-defined]
    server.route_indices = {}  # type: ignore[attr-defined]
    server.fixture_lock = threading.Lock()  # type: ignore[attr-defined]
    server.observations = []  # type: ignore[attr-defined]


def candidate_paths(candidate: Path) -> tuple[Path, Path]:
    """Resolve an app bundle and its executable from the user-supplied candidate path."""
    bundle = candidate.expanduser().resolve()
    if bundle.is_file() and bundle.name == "ForgetfulChatApp":
        executable = bundle
        bundle = executable.parent.parent.parent
    else:
        executable = bundle / "Contents/MacOS/ForgetfulChatApp"
    if not bundle.is_dir() or not executable.is_file():
        raise CaseError(f"Candidate app bundle or executable is missing: {bundle}")
    return bundle, executable


def verify_candidate(bundle: Path, executable: Path) -> str:
    """Require the exact reviewed candidate bytes and bundle identifier."""
    actual = hashlib.sha256(executable.read_bytes()).hexdigest()
    if actual != EXPECTED_SHA256:
        raise CaseError(f"Candidate executable SHA-256 mismatch: {actual}")
    try:
        bundle_id = plistlib.loads((bundle / "Contents/Info.plist").read_bytes()).get("CFBundleIdentifier")
    except (OSError, plistlib.InvalidFileException) as exc:
        raise CaseError("Candidate bundle has no readable Info.plist.") from exc
    if bundle_id != EXPECTED_BUNDLE_ID:
        raise CaseError(f"Candidate bundle identifier mismatch: {bundle_id!r}")
    return actual


def write_receipt(record: dict[str, Any]) -> None:
    """Append one completed case record atomically without overwriting prior records."""
    RECEIPT.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if RECEIPT.exists():
        try:
            data = json.loads(RECEIPT.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise CaseError(f"Existing receipt is invalid; refusing to replace it: {exc}") from exc
    else:
        data = {"schemaVersion": 1, "records": []}
    if not isinstance(data, dict) or not isinstance(data.get("records"), list):
        raise CaseError("Receipt must be an object containing a records array.")
    if any(item.get("case_id") == record["case_id"] for item in data["records"] if isinstance(item, dict)):
        raise CaseError(f"Receipt already contains {record['case_id']}; refusing duplicate execution.")
    data["records"].append(record)
    temp = RECEIPT.with_suffix(".json.tmp")
    temp.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    os.chmod(temp, 0o600)
    os.replace(temp, RECEIPT)


def run_case(case_id: str, candidate: Path, debug: bool = False) -> int:
    """Run one bounded loopback probe and append truthful lifecycle evidence."""
    if sys.platform != "darwin":
        raise CaseError("Candidate GUI runs require macOS.")
    bundle, executable = candidate_paths(candidate)
    initial_hash = verify_candidate(bundle, executable)
    plan = CASES[case_id]
    record: dict[str, Any] = {
        "case_id": case_id, "started_utc": datetime.now(timezone.utc).isoformat(),
        "status": "failed", "stimulus": plan["stimulus"], "expected": plan["expected"],
        "fixture": plan["fixture"], "observed_outcome": None,
        "candidate_sha256": initial_hash, "live_inference": False,
    }
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-case-") as temp_dir:
        work = Path(temp_dir)
        home = work / "home"
        support = home / "Library/Application Support/ForgetfulChat"
        support.mkdir(mode=0o700, parents=True)
        sdk = subprocess.check_output([sys.executable, str(ROOT / "scripts/select_sdk.py")], text=True, timeout=10).strip()
        driver = work / "privacy-driver"
        subprocess.run(["swiftc", "-sdk", sdk, "-module-cache-path", str(work / "swift-modules"), str(DRIVER_SOURCE), "-o", str(driver)], check=True, timeout=60, capture_output=True)
        preflight = subprocess.run([str(driver), "preflight"], capture_output=True, text=True, timeout=10)
        if preflight.returncode:
            raise CaseError(f"GUI input preflight failed: {preflight.stdout}{preflight.stderr}")
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), CaseMockHandler)
        configure_mock_server(server, case_id)
        server_thread = threading.Thread(target=server.serve_forever, daemon=True)
        server_thread.start()
        port = server.server_address[1]
        settings = json.loads(FIXTURE_SOURCE.read_text(encoding="utf-8"))
        base_url = f"http://127.0.0.1:{port}/v1"
        settings["providers"][0]["baseURL"] = base_url
        settings["imageProvider"]["baseURL"] = base_url
        (support / "config.json").write_text(json.dumps(settings, indent=2) + "\n", encoding="utf-8")
        launcher_source = work / "candidate-launcher.swift"
        launcher_binary = work / "candidate-launcher"
        launcher_source.write_text(LAUNCHER_SOURCE, encoding="utf-8")
        subprocess.run(["swiftc", "-parse-as-library", "-sdk", sdk, "-module-cache-path", str(work / "launcher-modules"), str(launcher_source), "-o", str(launcher_binary)], check=True, timeout=60, capture_output=True)
        crash_roots = {
            "temporary_home": home / "Library/Logs/DiagnosticReports",
            "console_home": Path.home() / "Library/Logs/DiagnosticReports",
        }
        crash_baseline = {
            label: {
                item.name: (item.stat().st_mtime_ns, item.stat().st_size)
                for item in root.glob("*")
                if item.is_file() and item.name.startswith(("ForgetfulChatApp", "ForgetfulChat"))
            } if root.exists() else {}
            for label, root in crash_roots.items()
        }
        # The reviewed executable is re-hashed immediately before LaunchServices.
        before_launch_hash = hashlib.sha256(executable.read_bytes()).hexdigest()
        if before_launch_hash != EXPECTED_SHA256:
            server.shutdown()
            raise CaseError(f"Candidate changed immediately before launch: {before_launch_hash}")
        launcher_log = work / "launch.log"
        with launcher_log.open("w", encoding="utf-8") as log:
            launcher = subprocess.Popen([str(launcher_binary), str(bundle), str(home)], stdout=log, stderr=subprocess.STDOUT)
            deadline = time.monotonic() + 25
            launch_line = ""
            while time.monotonic() < deadline:
                log.flush()
                text = launcher_log.read_text(encoding="utf-8", errors="replace")
                launch_line = next((line for line in text.splitlines() if line.startswith("LAUNCH ")), "")
                if launch_line or launcher.poll() is not None:
                    break
                time.sleep(0.1)
            if not launch_line:
                server.shutdown()
                raise CaseError("LaunchServices did not report the candidate process.")
            fields = launch_line.split(maxsplit=3)
            if len(fields) != 4 or fields[2] != EXPECTED_BUNDLE_ID or fields[3] != "MATCH":
                server.shutdown()
                raise CaseError(f"LaunchServices opened an unexpected app: {launch_line}")
            pid = int(fields[1])
            record["launch"] = {"pid": pid, "bundle_id": fields[2], "bundle_path_matches": True, "sha256_immediately_before_launch": before_launch_hash}
            record["status"] = "partial"
            record["blocking_reason"] = (
                "Full multi-step case stimulus remains outside the current privacy-driver action vocabulary; "
                "this receipt records only the named probe."
                if plan["probe"] else
                "State-only multi-step GUI stimulus is documented but not fully automated by the existing privacy-driver."
            )
            send_attempts: list[dict[str, Any]] = []
            wait_target = "Synthetic pilot reply"
            wait_result_line = "WAIT_TEXT_NOT_RUN"
            gate_text = ""
            final_ax_text = ""
            gate_failure = ""
            wait_failure = ""

            if plan["probe"]:
                record["stimulus_probe"] = plan["probe"]
                gate_path = work / "window.ax.txt"
                try:
                    gate = subprocess.run(
                        [str(driver), "dump", str(pid), str(gate_path)],
                        capture_output=True, text=True, timeout=25,
                    )
                    gate_output = gate.stdout + gate.stderr
                    if "AX_DUMP" in gate_output and "AX_DUMP_FAIL" not in gate_output and gate_path.exists():
                        gate_text = gate_path.read_text(encoding="utf-8", errors="replace")
                    else:
                        gate_text = gate_output
                    gate_ready = gate.returncode == 0 and "AX_DUMP" in gate.stdout and "AX_DUMP_FAIL" not in gate.stdout
                    if not gate_ready:
                        gate_failure = f"exit {gate.returncode}: {gate_output.strip() or 'no AX_DUMP output'}"
                except subprocess.TimeoutExpired as exc:
                    gate_output = "\n".join(
                        part.decode(errors="replace") if isinstance(part, bytes) else part
                        for part in (exc.stdout or "", exc.stderr or "")
                    )
                    gate_text = gate_path.read_text(encoding="utf-8", errors="replace") if gate_path.exists() else gate_output
                    gate_ready = False
                    gate_failure = f"subprocess timeout after 25 seconds: {str(gate_output).strip() or 'no AX_DUMP output'}"

                if gate_ready:
                    send_count = 2 if case_id == "STATE-05" else 1
                    for attempt in range(send_count):
                        prompt = f"Synthetic {case_id} pilot probe {attempt + 1}; reply only: Synthetic pilot reply."
                        send_attempt: dict[str, Any] = {
                            "attempt": attempt + 1, "return_code": "not_run",
                            "fill_return_code": "not_run", "fill_stdout": "", "fill_stderr": "",
                            "press_return_code": "not_run", "press_stdout": "", "press_stderr": "",
                        }
                        try:
                            fill = subprocess.run(
                                [str(driver), "fill", str(pid), prompt],
                                capture_output=True, text=True, timeout=40,
                            )
                            send_attempt.update({
                                "return_code": fill.returncode,
                                "fill_return_code": fill.returncode,
                                "fill_stdout": fill.stdout,
                                "fill_stderr": fill.stderr,
                            })
                        except subprocess.TimeoutExpired as exc:
                            fill_stdout = exc.stdout or ""
                            fill_stderr = exc.stderr or ""
                            if isinstance(fill_stdout, bytes):
                                fill_stdout = fill_stdout.decode(errors="replace")
                            if isinstance(fill_stderr, bytes):
                                fill_stderr = fill_stderr.decode(errors="replace")
                            send_attempt.update({
                                "return_code": "timeout",
                                "fill_return_code": "timeout",
                                "fill_stdout": fill_stdout,
                                "fill_stderr": fill_stderr,
                            })
                            send_attempts.append(send_attempt)
                            gate_failure = f"GUI fill action {attempt + 1} timed out after 40 seconds"
                            break

                        if fill.returncode != 0 or "FILL_OK" not in fill.stdout:
                            send_attempts.append(send_attempt)
                            gate_failure = (
                                f"GUI fill action {attempt + 1} failed: exit {fill.returncode}; "
                                f"stdout={fill.stdout.strip()!r}; stderr={fill.stderr.strip()!r}"
                            )
                            break

                        try:
                            press = subprocess.run(
                                [str(driver), "press", str(pid), "Send"],
                                capture_output=True, text=True, timeout=20,
                            )
                            send_attempt.update({
                                "return_code": press.returncode,
                                "press_return_code": press.returncode,
                                "press_stdout": press.stdout,
                                "press_stderr": press.stderr,
                            })
                        except subprocess.TimeoutExpired as exc:
                            press_stdout = exc.stdout or ""
                            press_stderr = exc.stderr or ""
                            if isinstance(press_stdout, bytes):
                                press_stdout = press_stdout.decode(errors="replace")
                            if isinstance(press_stderr, bytes):
                                press_stderr = press_stderr.decode(errors="replace")
                            send_attempt.update({
                                "return_code": "timeout",
                                "press_return_code": "timeout",
                                "press_stdout": press_stdout,
                                "press_stderr": press_stderr,
                            })
                            send_attempts.append(send_attempt)
                            gate_failure = f"GUI Send press {attempt + 1} timed out after 20 seconds"
                            break

                        send_attempts.append(send_attempt)
                        if press.returncode != 0 or "PRESS_OK" not in press.stdout:
                            gate_failure = (
                                f"GUI Send press {attempt + 1} failed: exit {press.returncode}; "
                                f"stdout={press.stdout.strip()!r}; stderr={press.stderr.strip()!r}"
                            )
                            break

                    if not gate_failure:
                        try:
                            wait = subprocess.run(
                                [str(driver), "wait-text", str(pid), wait_target, "30"],
                                capture_output=True, text=True, timeout=35,
                            )
                            wait_output = wait.stdout + wait.stderr
                            wait_result_line = next(
                                (line for line in wait_output.splitlines() if line.startswith(("WAIT_TEXT_OK", "WAIT_TEXT_TIMEOUT"))),
                                wait_output.strip() or f"wait-text exit {wait.returncode}",
                            )
                            if wait.returncode != 0:
                                wait_failure = wait_output.strip() or f"wait-text exit {wait.returncode}"
                        except subprocess.TimeoutExpired as exc:
                            wait_output = "\n".join(
                                part.decode(errors="replace") if isinstance(part, bytes) else part
                                for part in (exc.stdout or "", exc.stderr or "")
                            )
                            wait_result_line = f"WAIT_TEXT_TIMEOUT: subprocess exceeded 35 seconds; {wait_output.strip()}"
                            wait_failure = wait_result_line
                    else:
                        wait_result_line = "WAIT_TEXT_NOT_RUN: send action failed"
                else:
                    wait_result_line = f"WAIT_TEXT_NOT_RUN: window readiness failed ({gate_failure})"

                if debug:
                    final_path = work / "final-window.ax.txt"
                    try:
                        final_dump = subprocess.run(
                            [str(driver), "dump", str(pid), str(final_path)],
                            capture_output=True, text=True, timeout=25,
                        )
                        final_ax_text = final_path.read_text(encoding="utf-8", errors="replace") if final_path.exists() else final_dump.stdout + final_dump.stderr
                        if final_dump.returncode != 0:
                            final_ax_text += f"\nFINAL_DUMP_EXIT={final_dump.returncode}\n{final_dump.stdout}{final_dump.stderr}"
                    except subprocess.TimeoutExpired as exc:
                        final_ax_text = f"FINAL_DUMP_TIMEOUT after 25 seconds: {exc.stdout or ''}{exc.stderr or ''}"

            alive = subprocess.run(["ps", "-p", str(pid), "-o", "stat="], capture_output=True, text=True, timeout=5).stdout.strip()
            with server.fixture_lock:  # type: ignore[attr-defined]
                observed_requests = list(server.observations)  # type: ignore[attr-defined]
            request_summary = ", ".join(
                f"{item.get('path', '<unknown>')} status {item.get('status', '<unknown>')}"
                for item in observed_requests
            ) or "none"
            should_dump_zero_request = (
                case_id == "STATE-03" and not observed_requests and any(
                    item.get("fill_return_code") == 0 and "FILL_OK" in item.get("fill_stdout", "")
                    and item.get("press_return_code") != "not_run"
                    for item in send_attempts
                )
            )
            if should_dump_zero_request:
                if not final_ax_text:
                    stop_dump_path = work / "state-03-after-send.ax.txt"
                    try:
                        stop_dump = subprocess.run(
                            [str(driver), "dump", str(pid), str(stop_dump_path)],
                            capture_output=True, text=True, timeout=25,
                        )
                        final_ax_text = (
                            stop_dump_path.read_text(encoding="utf-8", errors="replace")
                            if stop_dump_path.exists() else stop_dump.stdout + stop_dump.stderr
                        )
                        if stop_dump.returncode != 0:
                            final_ax_text += f"\nSTOP_DUMP_EXIT={stop_dump.returncode}\n{stop_dump.stdout}{stop_dump.stderr}"
                    except subprocess.TimeoutExpired as exc:
                        final_ax_text = f"STOP_DUMP_TIMEOUT after 25 seconds: {exc.stdout or ''}{exc.stderr or ''}"
                evidence_dir = ROOT / "docs/development/evidence/final-gates-20261110/case-matrix-20261112"
                evidence_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
                stop_evidence_path = evidence_dir / "state-03-zero-request-after-send.ax.txt"
                stop_evidence_path.write_text(final_ax_text, encoding="utf-8")
                os.chmod(stop_evidence_path, 0o600)
                record["stop_diagnostic"] = {
                    "path": str(stop_evidence_path.relative_to(ROOT)),
                    "reason": "STATE-03 fill succeeded, Send was attempted, and the loopback mock observed zero requests.",
                }
            record["observed_outcome"] = {
                "app_process_state_before_quit": alive,
                "mock_request_count": len(observed_requests),
                "mock_requests": observed_requests,
                "response_shape": plan["fixture"]["response_shape"],
            }
            subprocess.run([str(driver), str(pid), "quit", "CASE_MATRIX_QUIT"], capture_output=True, text=True, timeout=15, check=False)
            try:
                launcher.wait(timeout=25)
            except subprocess.TimeoutExpired:
                os.kill(pid, signal.SIGTERM)
                launcher.wait(timeout=10)
                record["blocking_reason"] += " LaunchServices required SIGTERM after the quit request."
            time.sleep(1.0)
            crash_reports = []
            for label, reports_dir in crash_roots.items():
                if not reports_dir.exists():
                    continue
                for item in reports_dir.glob("*"):
                    if not item.is_file() or not item.name.startswith(("ForgetfulChatApp", "ForgetfulChat")):
                        continue
                    signature = (item.stat().st_mtime_ns, item.stat().st_size)
                    if crash_baseline[label].get(item.name) != signature:
                        crash_reports.append({"location": label, "name": item.name})
            record["clean_exit_no_crash"] = {
                "crash_report_count": len(crash_reports),
                "crash_reports": crash_reports,
            }
            if crash_reports:
                record["blocking_reason"] += f" Crash reports observed: {crash_reports}."
            server.shutdown()
            record["lifecycle"] = {"launchservices_exit": launcher.returncode, "terminated": launcher.returncode == 0}
            record["send_attempts"] = send_attempts
            if plan["probe"]:
                expected_request_statuses = [503, 200] if case_id == "STATE-05" else [200]
                observed_statuses = [item.get("status") for item in observed_requests]
                terminal_failure = ""
                if gate_failure:
                    terminal_failure = f"GUI input stage failed after window readiness: {gate_failure}"
                elif wait_failure:
                    terminal_failure = f"WAIT_TEXT_TIMEOUT on {wait_target}: {wait_failure}"
                elif len(observed_requests) != len(expected_request_statuses):
                    terminal_failure = (
                        f"mock_request_count mismatch: expected {len(expected_request_statuses)}, "
                        f"observed {len(observed_requests)} ({request_summary})"
                    )
                elif observed_statuses != expected_request_statuses:
                    terminal_failure = (
                        f"mock response status mismatch: expected {expected_request_statuses}, "
                        f"observed {observed_statuses}"
                    )
                elif launcher.returncode != 0:
                    terminal_failure = f"LaunchServices termination failed with exit {launcher.returncode}"
                elif crash_reports:
                    terminal_failure = f"Crash reports observed: {crash_reports}"

                if terminal_failure:
                    record["status"] = "partial"
                    record["blocking_reason"] = terminal_failure
                else:
                    record["status"] = "passed"
                    record.pop("blocking_reason", None)
                    record["coverage_limit"] = (
                        "Only the named synthetic pilot probe was exercised; the full multi-step case stimulus remains outside this runner."
                    )
            if debug:
                evidence_dir = ROOT / "docs/development/evidence/final-gates-20261110/case-matrix-20261112"
                evidence_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
                probe_path = evidence_dir / f"probe-{case_id.lower()}.txt"
                send_text = "\n".join(
                    f"attempt {item['attempt']}: return_code={item['return_code']}" for item in send_attempts
                ) or "none (window readiness failed before sends)"
                mock_text = "\n".join(
                    f"{item.get('path', '<unknown>')} status {item.get('status', '<unknown>')}" for item in observed_requests
                ) or "none"
                probe_text = (
                    f"case_id: {case_id}\nwait_target: {wait_target}\n\nsend_attempts:\n{send_text}\n"
                    f"\nmock_observed_requests:\n{mock_text}\n\nwindow_gate_ax_text:\n{gate_text}\n"
                    f"\nfinal_ax_text_after_wait:\n{final_ax_text}\n\nwait_result: {wait_result_line}\n"
                )
                probe_path.write_text(probe_text, encoding="utf-8")
                os.chmod(probe_path, 0o600)
        server.server_close()
        server_thread.join(timeout=5)
    if debug:
        print(json.dumps({"case_id": case_id, "status": record["status"], "probe": str(probe_path.relative_to(ROOT))}, sort_keys=True))
    else:
        write_receipt(record)
        print(json.dumps({"case_id": case_id, "status": record["status"], "receipt": str(RECEIPT.relative_to(ROOT))}, sort_keys=True))
    return 0 if record["status"] == "passed" else 2


def post_mock_request(port: int) -> tuple[int, str, bytes]:
    """Issue one real loopback HTTP POST and return only its status, type, and body."""
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        connection.request(
            "POST", "/v1/chat/completions", body=b"{}",
            headers={"Content-Type": "application/json", "Connection": "close"},
        )
        response = connection.getresponse()
        return response.status, response.getheader("Content-Type", ""), response.read()
    finally:
        connection.close()


def start_selftest_server(case_id: str) -> tuple[http.server.ThreadingHTTPServer, threading.Thread]:
    """Bind the mock handler to an ephemeral raw IPv4 loopback TCP socket."""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), CaseMockHandler)
    configure_mock_server(server, case_id)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    if not isinstance(server.socket, socket.socket) or server.socket.getsockname()[0] != "127.0.0.1":
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)
        raise CaseError("Selftest mock server did not bind a raw 127.0.0.1 socket.")
    return server, thread


def stop_selftest_server(server: http.server.ThreadingHTTPServer, thread: threading.Thread) -> None:
    """Stop a selftest HTTP server and join its serving thread."""
    server.shutdown()
    server.server_close()
    thread.join(timeout=5)


def run_selftest() -> int:
    """Exercise scripted and single-fixture queues using real HTTP over loopback."""
    retry_server, retry_thread = start_selftest_server("STATE-05")
    try:
        first = post_mock_request(retry_server.server_address[1])
        second = post_mock_request(retry_server.server_address[1])
        third = post_mock_request(retry_server.server_address[1])
        try:
            error_payload = json.loads(first[2])
        except json.JSONDecodeError as exc:
            raise CaseError("STATE-05 first response was not valid JSON.") from exc
        if first[0] != 503 or not first[1].lower().startswith("application/json"):
            raise CaseError("STATE-05 first POST did not return HTTP 503 JSON.")
        if error_payload != {"error": {"message": "synthetic retry fixture"}}:
            raise CaseError("STATE-05 first POST returned an unexpected synthetic error body.")
        if any(response[0] != 200 or not response[1].lower().startswith("text/event-stream") for response in (second, third)):
            raise CaseError("STATE-05 subsequent POSTs did not return HTTP 200 SSE.")
        if any(b"data: [DONE]" not in response[2] for response in (second, third)):
            raise CaseError("STATE-05 subsequent SSE fixtures did not terminate with [DONE].")
        if [item["status"] for item in retry_server.observations] != [503, 200, 200]:
            raise CaseError("STATE-05 mock observation order did not match the scripted response queue.")
    finally:
        stop_selftest_server(retry_server, retry_thread)

    single_server, single_thread = start_selftest_server("STATE-02")
    try:
        repeated_first = post_mock_request(single_server.server_address[1])
        repeated_second = post_mock_request(single_server.server_address[1])
        if repeated_first != repeated_second:
            raise CaseError("STATE-02 single-shot fixture changed on a repeated request.")
        if [item["status"] for item in single_server.observations] != [200, 200]:
            raise CaseError("STATE-02 single-shot queue did not repeat its fixture for both requests.")
    finally:
        stop_selftest_server(single_server, single_thread)

    print("selftest: STATE-05 real loopback HTTP sequence 503 JSON, then 200 SSE, 200 SSE: ok")
    print("selftest: STATE-02 real loopback HTTP single fixture repeats unchanged: ok")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse one accepted case run or the no-app queue selftest."""
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--case", choices=tuple(CASES), help="Acceptance case ID")
    mode.add_argument("--selftest", action="store_true", help="Exercise local mock queues without launching the app")
    parser.add_argument("--candidate", type=Path, help="Candidate .app bundle path (required with --case)")
    parser.add_argument("--debug", action="store_true", help="Write probe evidence without appending a receipt record")
    args = parser.parse_args(argv)
    if args.selftest and args.candidate is not None:
        parser.error("--candidate cannot be used with --selftest")
    if args.selftest and args.debug:
        parser.error("--debug requires --case")
    if args.case and args.candidate is None:
        parser.error("--candidate is required with --case")
    return args


def main(argv: list[str] | None = None) -> int:
    """Run one requested case or a no-app mock selftest with clear failure exits."""
    args = parse_args(argv)
    try:
        if args.selftest:
            return run_selftest()
        return run_case(args.case, args.candidate, debug=args.debug)
    except (CaseError, OSError, ValueError, subprocess.SubprocessError) as exc:
        print(f"case-matrix: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
