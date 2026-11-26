# Output controls, tables and vector-source saves — 2026-11-18

Final build0.1.0-uat.20261118.8; macOS26.7.1 (25G241), arm64.
Existing R-02/R-06/R-07/R-08/R-10/R-13 and UI-02/04/06/08, IMG-03, MD-01/02,
SAVE-01/02, CFG-01/02; definitions and statuses remain unchanged.

Saved Characters per estimated token defaults30/7=4.2857142857. Since the prior
conversion used4characters/token,22.5*4/(30/7)=21. The setting validates0.1–100
and stays draft-only until Save. Status help is short; completed text throughput
shows avg with its frozen estimate. Native hover tracking is preserved. Other
long constant hover descriptions were shortened without removing visible notices.

Table columns use the actual viewport via onGeometryChange, shrinking toward
numeric readability minima and wrapping text. Tables whose minimum widths cannot
fit retain horizontal scrolling. Initial .7 used600points too long and wrapped
more than needed; final .8 tracks the real viewport. No data is silently removed.

Explicit vector/SVG creation, including /imagine, stays on the selected LLM with
an SVG source instruction and no raster tool/template. Ordinary vector discussion
remains text. Provider provenance is unchanged for Retry. Code fences expose Save
beside Copy. Exact UTF-8 is saved through the existing memory reservation/native
panel/atomic writer with safe language extensions and.txt fallback. SVG is also
recognized from XML/unlabelled source and uses chat-title/timestamp.svg names.
No source is executed or rendered as an SVG preview. Clear Chat precedes Export,
deletes the current chat and opens a new automatic-name empty one, honoring the
saved deletion confirmation preference.

Final core426/59, gallery6/1, focused5/1 and release build/package exit0. New
regressions cover calibration/encoding, month-column width bounds, source
extensions, no-tool vector admission and unchanged request provenance, uppercase
/imagine detection, and clear-chat replacement. An initial test macro expression
exceeded compiler type-check time; splitting its numeric expression fixed that
test-only compile issue. Diagnostic .7 also passed426/59 and6/1, before final
viewport tracking and tooltip adjustments.

Native CUA used active console and temporary app settings, a synthetic local SSE
provider, and synthetic code/table fixtures. .7 PID8816 verified the
4.285714 field, avg rate marker, LLM-only vector completion, SVG Save filename,
exact204byte UTF-8 save (mode0600), and Clear Chat to empty focused Chat2. Final
.8 PID9211 verified a full-width table with all12months and both
numeric rows visible, Save next to Copy for Python, a timestamped.py save-panel
name and Cancel/no output, short help/avg marker, and Clear Chat again. Saved SVG
is retained as saved-synthetic.svg with SHA256
`f05dbd410932f8b5919d194a25c61c9c83b1d3df7ec8220db5c05525f93140c3`. Request metadata proves only chat/completions
was called and the vector request had no tools. Screenshots were inspected in the
tool, not saved separately. No personal settings were targeted, no explicit
clipboard actions or permission changes were requested. Both apps quit normally.

ZIP CRC and 10 payload hashes pass; fresh-extract strict signature
passes. ZIP SHA256 `b5c0703658c0453cfbb181f1bc8317084bbe89611ca0b7c703e415ece80ccd3d`. Ad-hoc signed UAT only; existing SDK/linker warnings
remain. Full OS privacy traces, minimum-macOS14/Intel, quarantine/Open Anyway,
notarization and full acceptance gates remain open. Synthetic server, saved-file
test home and associated temporary fixture were cleaned after retaining evidence.
