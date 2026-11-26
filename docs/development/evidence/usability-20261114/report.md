# Chat usability revision — 2026-11-14

Delivery: **0.1.0-uat.20261114.9**, macOS 26.7.1 (25G241), arm64.
App and ZIP: release/0.1.0-uat.20261114.9/.
Author: SergeyFM. MIT. Implementation/review assistance: Codex / GPT-6.1 Sol.

The user authorized these changes in UAT feedback and asked that completion be
recorded in project files. SPEC's final amendment preserves the original approval
audit and authorizes explicit chat/text export. Existing requirement IDs, titles,
weights and prior evidence remain unchanged. Hermes ledger tools were unavailable;
native Codex workers used disjoint ownership, ended and were reviewed.

## Completed request checklist

- [x] Grey thoughts stay visible during and after completion by default. A saved
  Hide thoughts by default preference starts them collapsed; manual choices win.
- [x] Compact header, transcript spacing and composer; full usable transcript
  width. Removed composer help, Reset Chat menu and standalone Generate Image.
- [x] Long streaming uses small revision keys, coalesced unanimated following,
  measured text rows and a reader scroll pause/Jump to Latest.
- [x] Provider fields have permanent labels, including allowed image resolutions
  versus the default resolution.
- [x] “Generate this image” resolves the last completed description. Reply and
  selection actions generate from exact text while preserving the pending draft.
- [x] Reply Copy, Regenerate and Generate Image icons. Historical regeneration
  targets its original snapshot, preserves later turns and keeps the old reply
  on failure.
- [x] Native transcript selection menu: Copy, Share, Save as Text File, Generate
  Image, Search with Google. Composer adds Cut/Paste. Services/Writing Tools
  insertions disabled. Unicode boundaries, IME guard and Shift-Return preserved.
- [x] New chats inherit the previous selected provider/model, image choice and
  system override, with empty independent content/drafts.
- [x] Multiple image profiles in Settings and an independent chat image picker;
  legacy configuration decodes without migration writes.
- [x] Clicking the sidebar icon selects the chat; its name opens Rename/Delete,
  matching the row context menu.
- [x] Export Chat writes complete offline HTML containing retained turns,
  thoughts, notices, attachments and embedded images. Raw markup is escaped;
  no scripts or remote image fetches. Output is bounded to 128 MiB and its
  materialization peak is reserved against the shared memory budget.
- [x] Image Save is in the image context menu. Suggested HTML/text/image/file-card
  names use sanitized chatname_YYMMDDHHmmSS plus extension. Unicode titles are
  byte-limited so the basename fits the filesystem.

## Actual checks and corrections

All commands used project wrappers. Actual log files retain results:

| Check | Actual result | Artifact |
|---|---|---|
| Focused initial | exit 1; exporter attachment tuple compile error | focused.log |
| Focused second | exit 1; throwing test assertion compile error | focused-r2.log |
| Focused third | exit 1; 50 tests, parser punctuation and Unicode selection failures | focused-r3.log |
| Focused fourth | exit 1; ambiguous native CGFloat literal | focused-r4.log |
| Focused fifth | exit 0; 51 tests / six suites | focused-r5.log |
| Full suite | exit 0; 308 tests / 35 suites | tests.log |
| Final full suite | exit 0; 309 tests / 35 suites | tests-r2.log |
| Final Unicode filename/export checks | exit 0; three tests | export-final.log |
| Final sidebar shell checks | exit 0; 29 tests | sidebar-tests.log |
| Release build, final source | exit 0 | build-final.log |
| Package final source | exit 0 | package-final.log |
| ZIP CRC, payload hashes, original/fresh-extract strict signatures | passed | validation.json |
| Documentation consistency | exit 0 | docs-check.log |

Focused command: `sh scripts/test-core.sh --filter
'UATChatBehaviorTests|UATSettingsPresentationTests|SelectedTextActionTests|ChatExportTests|AppShellTests|ProviderSettingsUATTests'`.
Full command: `sh scripts/test-core.sh`. Release: `sh scripts/build.sh -c release`.
Package: `python3 scripts/package_release.py --version 0.1.0-uat.20261114.9 --skip-build`.
Python fixture compilation passed with its bytecode destination confined to /tmp;
the initial default cache destination was blocked by the sandbox.

GUI build .4 exposed a blank viewport after image insertion below 300 thought
lines: native measured text and lazy estimated row heights disagreed. Eager
measured rows fixed it in .5. GUI build .5 passed layout, reply image generation,
selected-text/HTML saves, image context menu, image inheritance and field labels,
but AppKit appended Services. Disabling AppKit context plug-ins and Writing Tools
fixed the exact menus in .6. .7 adds only the tested Unicode filename byte bound;
the complete interaction checks below were on .6. .8 packages the same final
source with the new release notes. .9 implements the literal name-click menu;
29 AppShell tests passed and the extracted delivery GUI showed Rename/Delete
on a name click, with Local Qwen and Stable Diffusion present. PID 59060 exited
cleanly (launcher exit 0), and the empty temporary home gained no files.
Each prior candidate is retained.

## GUI and privacy evidence

Active console account, temporary app home, synthetic providers only, loopback
fixture scripts/usability-mock-server.py. Existing CUA AX/click/keyboard grants
worked; no permission changes. No clipboard writes, real provider inference,
external Share submissions or Google searches were performed. No clipboard
sentinel was required because no clipboard-changing UI action was tested.

LaunchServices matched the requested extracted bundles. Build .4 PID 57876,
.5 PID 58043 and .6 PID 58318 each terminated cleanly (launcher exit 0).
The final .6 GUI observed:

- Exact five-item transcript and seven-item composer menus, no Services submenu.
- Shift-Return kept a multiline draft; Return sent it. 300 grey thought lines
  remained open after completion; reply controls stayed reachable.
- Selected “blue bicycle” generated an image; “generate this image” generated
  another from the completed description.
- Export produced six turns, two embedded PNG images and all 300 thought lines.
  The native panel suggested the chat name plus a 12-digit timestamp.
- Explicit Save of Hide thoughts by default persisted true; a subsequent new
  chat's streaming disclosure started off. No prompt or thought reached config.
- Sidebar name did not edit the title; right-click offered Rename/Delete Chat.
  Final delivery additionally makes clicking the name open that same menu.

Build .5 also saved exactly “blue bicycle” as UTF-8. Synthetic exports are retained
as synthetic-chat.html, synthetic-chat.txt and final-synthetic-chat.html.
All GUI output files were mode 0600. The temporary home contained only the
explicitly saved settings config.json, also 0600. Personal settings were
hash-checked unchanged. Temporary launch/extraction/home data and fixture server
were cleaned up. Full continuous fs_usage was not run; this is snapshot/component
privacy evidence, not complete production acceptance.

Real IME operator traversal, minimum macOS 14/Intel and actual quarantine remain
unverified. Smoothness was checked with a synthetic 300-line stream, not a formal
frame-time benchmark. OS/provider/browser/share-service retention remains external.

Final documentation check initially caught a hyphen split across SVG text lines;
word wrapping was corrected without changing the label, then the check passed.
