#!/bin/sh
# Builds and lifecycle-smokes the release app binary using the selected toolchain SDK.
set -eu

task_project_root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
. "$task_project_root/scripts/toolchain.sh"

swift build --package-path "$task_project_root" -c release
printf '%s\n' 'Release build succeeded.'

task_binary="$task_project_root/.build/release/ForgetfulChatApp"
task_pid=
# Reap the child on early failure or interruption so the smoke never leaks an app process.
task_cleanup() {
    if [ -n "$task_pid" ]; then
        if kill -0 "$task_pid" 2>/dev/null; then
            kill -TERM "$task_pid" 2>/dev/null || true
        fi
        wait "$task_pid" 2>/dev/null || true
        task_pid=
    fi
}
trap task_cleanup EXIT
trap 'exit 1' HUP INT TERM

"$task_binary" &
task_pid=$!
sleep 5
task_state=$(ps -p "$task_pid" -o stat= 2>/dev/null || true)
case "$task_state" in
    ''|Z*)
        if wait "$task_pid"; then task_exit=0; else task_exit=$?; fi
        task_pid=
        printf 'ERROR: release binary exited before the 5-second liveness check (status %s).\n' "$task_exit" >&2
        exit 1
        ;;
esac
if ! kill -0 "$task_pid" 2>/dev/null; then
    if wait "$task_pid"; then task_exit=0; else task_exit=$?
    fi
    task_pid=
    printf 'ERROR: release binary was not alive after 5 seconds (status %s).\n' "$task_exit" >&2
    exit 1
fi
printf '%s\n' 'Release binary remained alive for at least 5 seconds.'

if ! kill -TERM "$task_pid"; then
    printf '%s\n' 'ERROR: could not send SIGTERM to the release binary.' >&2
    exit 1
fi
if wait "$task_pid"; then
    task_exit=0
else
    task_exit=$?
fi
task_pid=
if [ "$task_exit" -ne 0 ]; then
    printf 'ERROR: release binary did not terminate cleanly after SIGTERM (status %s).\n' "$task_exit" >&2
    exit 1
fi
printf '%s\n' 'Release binary terminated cleanly after SIGTERM.'
