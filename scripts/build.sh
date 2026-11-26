#!/bin/sh
# Reproducible SwiftPM build entry point sharing SDK/cache selection with tests.
set -eu
task_project_root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
. "$task_project_root/scripts/toolchain.sh"
exec swift build --package-path "$task_project_root" --sdk "$SDKROOT" "$@"
