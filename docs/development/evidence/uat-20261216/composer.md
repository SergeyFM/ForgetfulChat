# Composer and image prompts · 2026-12-16

Local 0.2.9-uat.20261216.5, macOS 26.7.1 (25G241) arm64, Swift 6.4.
R-07/R-13/R-15. SelectedTextView limits history to empty input and
unmodified recall, with AppKit line End and Shift+End. ChatModels,
ChatDetailView, TranscriptViews and ChatHTMLExporter show the exact
generation prompt once per picture in a secondary block. Paired duplicate
user rows remain in the model for history. Distinct instructions stay visible.

- sh scripts/build.sh -c release exited 0. sh scripts/test-core.sh focused
  filters RequestedControlsTests, ContextualImageBatchTests, ChatExportTests,
  ImageSeedUATTests and SceneBatchIntegrationTests exited 0 (24 tests).
  Checked edited recall, multiline Unicode, empty line, Shift+End, ordinary
  batch prompts, 50-turn matching and HTML export.
- Initial packaging rejected stale offline documentation. Regenerated with
  scripts/render_readme.py and Markdown 3.7. python3 scripts/package_release.py
  --version 0.2.9-uat.20261216.5 --skip-build then passed. ZIP SHA-256
  4e4f69f77250f950a0fac9a7ecdfe7eb9730991b848b08c58a967ab999fdadca.
  External checksum, CRC, staged bytes, 13 extracted hashes and both strict
  signatures passed. Local ad-hoc UAT only.
- Fresh LaunchServices extraction fm.sergey.ForgetfulChat PID 4100. Active
  console, Accessibility trusted, temporary HOME/CFFIXED_USER_HOME with
  synthetic config. AX probe sent “Generate a picture of a dog”. Loopback
  chat mock returned a native tool call. Image mock checked the prompt and
  returned a synthetic image. AX observed the exact prompt, Copy generation
  prompt control and generated picture. Up recalled nonempty text, Down
  cleared it, Up preserved a multiline draft and Home then End landed at
  offset 15 before the first newline. No clipboard actions. Normal exit.
  Post-launch PID-only fs_usage filesys trace 8 s, exit 0, 1358 rows and
  zero WrData matches. Only unchanged config in temporary home. Scoped
  evidence only. No full-suite rerun or prior Voice Mode test fix claimed.
