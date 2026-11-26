# Settings and file attachments — 2026-11-18

Build 0.1.0-uat.20261118.1; macOS26.7.1 (25G241), arm64.
Existing requirements R-09/R-10; cases ATT-01..06, CFG-02, UI-05/UI-06.

Save is disabled when the Settings draft equals committed settings, including
reverted edits. The Chat capability selector and unknown badges are removed;
internal known-nonchat and vision validation is preserved. Actual reported token
limits remain because they are used to constrain context/generation requests.

The native input editor previously handled Finder file URLs as text insertion.
It now negotiates file drops and forwards local URLs to the same bounded
ChatsStore.attach path as window drops, retaining unfinished input. Existing text
and image transformations/serializer are reused. PDF files now extract selectable
text via PDFKit locally into text attachments. Limits are 20MiB source, 100 pages,
512KiB extracted UTF-8; truncation is visible in the attachment/request. Locked,
invalid and textless scanned PDFs are rejected with clear guidance (no OCR).
No provider file upload/ID or persistent extracted file is created. Generic ZIP
binary handling remains best effort, not a claim of model file understanding.
Explanatory comments are in AttachmentProcessor and RequestBuilder.

Focused27/3, full isolated core414/57 and gallery6/1 tests pass; release build and
packager exit0. Tests cover the private-pasteboard native routing callback,
retained draft, settings edit/revert, actual text/PDF canaries in serialized
request content, and textless-PDF rejection. Existing image processing/request
parts tests pass. No model/provider service requests were made, so this proves
request construction rather than a remote model's ability to interpret files.
Manual Finder drop and packaged Settings GUI checks were not performed.

Initial PDF tests exposed a missing dotted suffix comparison; fixed before the
final passing runs. Old generic binary/count tests used fake .pdf byte fixtures;
they now use .zip so the tests retain their original boundary/binary purpose.
That initial run failed and crashed after indexing its unexpectedly empty result;
it is not counted as a pass. Final logs are stored alongside this report.

ZIP CRC, 10 payload hashes and fresh-extract strict signature pass.
ZIP SHA-256 `8872dd28119e75262f3b3f04742d1c263d7cb3ff780ca47af95875219e10252a`. Ad-hoc signed UAT only. Full privacy tracing,
macOS14/Intel, quarantine/notarization and manual GUI acceptance remain open.
Existing SDK/linker warnings remain. No host settings or real clipboard was used.
