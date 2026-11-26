# Status hover, estimated tok/s and ordering — 2026-11-18

Final build0.1.0-uat.20261118.6; macOS26.7.1 (25G241), arm64.
Existing requirements R-10/R-13; cases UI-06/UI-08.

The native label-help implementation did not reliably show hover help. A first
SwiftUI onHover-only replacement (.5 diagnostic build) passed compilation/tests
but the GUI still reproduced absent bubbles. The final .6 implementation overlays
native AppKit views with stable activeAlways tracking areas. Pointer entry/exit
shows/hides a bubble outside the timer-driven row; clicking an indicator also
reveals help without taking input focus. Trackers are retained across value
updates rather than recreated. The bubble does not intercept pointer events.

Generation speed now displays approximate tok/s: streamed Unicode characters
(including thoughts) /4 /output duration. The tooltip explicitly states the
heuristic; language, code and tokenizer/model differences can produce substantial
error. This is not provider-reported token throughput. The final average freezes
at completion. Output limit moves one position right, after Speed; other ordering
is preserved. No requests/settings/schema changes or provider probes are added.

Final full isolated core421/58, gallery6/1 and focused7/1 exit0. Release build and
packager exit0. New regressions verify fixed/frozen estimates, invalid conversion
factors, stable native tracking areas, activeAlways entry/exit and preservation
of keyboard focus. .5's earlier420/58 plus6/1 tests passed but did not establish
working GUI hover, so .5 is not the delivered fix.

CUA GUI on the active console used a temporary app home and synthetic loopback
SSE provider. Final .6 PID6085 visibly showed memory and speed
help bubbles, including speed help during Receiving and20Hz timer updates. The
four-character formula was readable in the bubble. The strip showed approx
55.9/48.2/58.0tok/s observations, with128 output tokens immediately to its right.
The tool positions the pointer by clicking; in-process tests separately exercise
native entry/exit and unchanged trackers across repeated updates. .5 PID5696
was diagnostic. Both apps quit normally. No explicit clipboard actions or OS
permission changes were requested. No personal settings were targeted; the app
showed only the synthetic fixture. Screenshots were inspected in the tool, not
saved as separate artifacts. See gui-observations.json.

ZIP CRC and 10 payload hashes pass; fresh-extract strict signature
passes. SHA-256 `3eb63cfa76d3e040ee47ef856c516715f21dc849ec03b92d08d0976dd431aa7a`. Ad-hoc signed UAT only. Existing SDK/linker warnings,
full OS privacy trace, minimum-macOS14/Intel, quarantine/Open Anyway and
notarization acceptance remain open. Native UI evidence does not close those
gates. Synthetic server and temporary home were cleaned after the checks.
