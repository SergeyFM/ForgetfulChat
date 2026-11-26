# REL-04 Open Anyway observation — 2026-11-07

## Outcome

**Partial; trusted Open Anyway workflow not observed.** The quarantined app launched from AppTranslocation and quit cleanly, but no Gatekeeper alert appeared in the immediate captures and System Settings showed no ForgetfulChat-specific blocked-app row or **Open Anyway** control. No button was clicked, no quarantine attribute was removed, and no post-Open-Anyway launch was attempted. REL-04 / R-15 remains open; this run is not a pass.

## Artifact and host identity

- Release: `0.1.0-dev.20261107`; bundle ID `com.sergeyfm.ForgetfulChat`; `CFBundleShortVersionString=0.1.0`, `CFBundleVersion=0.1.0`.
- Staged and surviving-scratch ZIP SHA-256: `7780328c46ad8f6a618fee8c5736305856c4fb36163af3dcaf48edacb2da52e6` (matched).
- Executable SHA-256: `4a8da9b14196d922375431f6166772b1eb4eb4bf84f2376940a29e0012017df0` (matched); mode 0755. The six archive entries and three bundle files matched the staged build.
- Surviving quarantined bundle: `~/Library/Caches/ForgetfulChat/rel04-openanyway-20261107-200003/extract/ForgetfulChat.app`; `com.apple.quarantine` was present before launch (`xattr -p` exit 0). Verification: `docs/development/checks/20261107-211058-python3-7d2239e9.log`.
- Host, as recorded in `release/0.1.0-dev.20261107/VALIDATION.md`: Darwin 25.6.0, macOS 26.7.1 build 25G241, arm64.

## Observed sequence

1. **First quarantined launch — 2026-11-07 21:14:42 +03:00.** The operator opened the surviving bundle with LaunchServices using `open -n`. The command returned exit 0. The immediate vision capture (`first-quarantined-launch.png`) showed the ForgetfulChat main window; no Gatekeeper dialog was visible. The concurrent accessibility capture showed the app window and no alert/sheet or Gatekeeper alert text/buttons. Therefore, there is no alert wording to transcribe from this capture; its absence is limited to the captured moment. Screenshot: `docs/development/evidence/quarantine/20261107-openanyway/first-quarantined-launch.png`.
2. **Process lifecycle.** PID 21523 ran from `.../AppTranslocation/C2C0CFE5-AC12-459E-811B-FC3FF90BA772/d/ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp`, not the direct scratch path. It remained alive for 5.381 seconds after the process-path observation. The staged smoke's normal AppleScript quit method (`tell application id "com.sergeyfm.ForgetfulChat" to quit`) returned exit 0 with empty stdout/stderr, and PID 21523 was gone. Raw check: `docs/development/checks/20261107-211441-python3-f647a551.log`.
3. **Privacy & Security — 2026-11-07, same session.** The operator opened System Settings directly with `open 'x-apple.systempreferences:com.apple.preference.security?Privacy'`; System Settings came to the foreground at the Privacy & Security pane. The captured Security section showed `Allow applications from` with `App Store & Known Developers` selected. The pane showed no ForgetfulChat-specific row/text, no `Open Anyway` control, and no app-specific blocked warning; AX reported zero `Open Anyway` labels and zero alert/sheet/dialog elements. Screenshot, cropped to exclude the account sidebar: `docs/development/evidence/quarantine/20261107-openanyway/privacy-security.png`. AX summary: `docs/development/checks/20261107-211701-python3-d0e101e7.log`.
4. **No recovery action.** Because there was no app-specific Open Anyway control, the operator clicked no button. The quarantine attribute was not removed as a fallback, and no second launch was made. Thus no trusted direct-path launch or post-recovery hold/quit is established. No global Gatekeeper setting or TCC authorization was changed.

Preflight and chronology are preserved in `steps.log`. The read-only TCC event-log query during this resume exited 0 but emitted no matching authorization result for its probe PID; an earlier recorded read-only probe showed Accessibility and PostEvent `authValue=2`, `authReason=4`. The GUI-input preflight passed; no TCC settings were changed. These checks do not alter the observed lack of an Open Anyway control.

## Cleanup and final verification

The report was written before cleanup. The canonical scratch directory and its evidence-directory symlink were subsequently removed; the cleanup command exited 0. The pre-cleanup check confirmed the quarantined attribute was still present and the app PID was gone (`20261107-212725-python3-1c94043a`). The post-cleanup check confirmed both scratch paths are absent. The staged ZIP SHA-256 remains `7780328c46ad8f6a618fee8c5736305856c4fb36163af3dcaf48edacb2da52e6`; read-only `/usr/sbin/spctl --status` exited 0 with `assessments enabled` (`20261107-212958-python3-76a4cb43`). The Privacy & Security pane had shown `App Store & Known Developers` selected; this workflow issued no global Gatekeeper or TCC setting change.

The post-cleanup audit check exited 1 because `git status` reported modified/untracked source and script paths outside this assignment's write scope; the check log lists them. This worker made no source/script edits, but the exact initial per-path status was not preserved in the resumed context, so the provenance of those dirty paths cannot be established here. The staged ZIP itself matched the expected digest and did not appear in the targeted dirty-path list. No source/script change is attributed to this assignment.
