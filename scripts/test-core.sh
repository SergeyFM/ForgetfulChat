#!/bin/sh
# Focused core tests using Swift Testing bundled with the selected toolchain.
set -eu
task_project_root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
task_swiftc=$(xcrun --find swiftc)
task_plugin_dir="$(dirname "$task_swiftc")/../lib/swift/host/plugins/testing"
task_user_arg_count=$#
# Some CLT/Swift Build combinations fail automatic macro discovery. Supply the
# toolchain's own directory if present; no hard-coded installation or download.
. "$task_project_root/scripts/toolchain.sh"

task_swift_test() {
    if [ -f "$task_plugin_dir/libTestingMacros.dylib" ]; then
        swift test --package-path "$task_project_root" --sdk "$SDKROOT" --disable-xctest -Xswiftc -plugin-path -Xswiftc "$task_plugin_dir" "$@"
    else
        swift test --package-path "$task_project_root" --sdk "$SDKROOT" --disable-xctest "$@"
    fi
}

task_test_log=$(mktemp "${TMPDIR:-/tmp}/forgetfulchat-test.XXXXXX")
task_test_list=$(mktemp "${TMPDIR:-/tmp}/forgetfulchat-test-list.XXXXXX")
task_suite_list=$(mktemp "${TMPDIR:-/tmp}/forgetfulchat-suites.XXXXXX")
trap 'rm -f "$task_test_log" "$task_test_list" "$task_suite_list"' 0

task_run_filter() {
    task_filter=$1
    task_run_expected_count=$2
    task_test_status=0
    if [ "$task_first_run" -eq 1 ]; then
        task_swift_test --filter "$task_filter" >"$task_test_log" 2>&1 || task_test_status=$?
        task_first_run=0
    else
        task_swift_test --skip-build --filter "$task_filter" >"$task_test_log" 2>&1 || task_test_status=$?
    fi
    cat "$task_test_log"
    if [ "$task_test_status" -ne 0 ]; then
        return "$task_test_status"
    fi
    task_actual_count=$(sed -nE 's/^✔ Test run with ([0-9]+) tests? in [0-9]+ suites? passed after .*/\1/p' "$task_test_log")
    if [ "$task_actual_count" != "$task_run_expected_count" ]; then
        printf 'error: filter %s expected %s passing tests, observed %s.\n' "$task_filter" "$task_run_expected_count" "${task_actual_count:-no completed run}" >&2
        return 1
    fi
}

if [ "$task_user_arg_count" -gt 0 ]; then
    task_test_status=0
    task_swift_test "$@" >"$task_test_log" 2>&1 || task_test_status=$?
    cat "$task_test_log"
    if [ "$task_test_status" -ne 0 ]; then
        exit "$task_test_status"
    fi
    if ! grep -Eq '^✔ Test run with [0-9]+ tests? in [0-9]+ suites? passed after ' "$task_test_log"; then
        printf '%s\n' 'error: Swift Testing did not report a fully passing run.' >&2
        exit 1
    fi
    exit 0
fi

# The Swift Testing helper ended before reporting completion during native
# gallery-window tests. Isolate suites and each gallery test, then verify every
# discovered test has a complete passing summary.
task_list_status=0
if [ -f "$task_plugin_dir/libTestingMacros.dylib" ]; then
    swift test list --package-path "$task_project_root" --sdk "$SDKROOT" --disable-xctest -Xswiftc -plugin-path -Xswiftc "$task_plugin_dir" >"$task_test_list" 2>&1 || task_list_status=$?
else
    swift test list --package-path "$task_project_root" --sdk "$SDKROOT" --disable-xctest >"$task_test_list" 2>&1 || task_list_status=$?
fi
cat "$task_test_list"
if [ "$task_list_status" -ne 0 ]; then
    exit "$task_list_status"
fi
sed -n 's#^\(ForgetfulChatTests\.[^/]\{1,\}\)/.*$#\1#p' "$task_test_list" | sort -u >"$task_suite_list"
if [ ! -s "$task_suite_list" ]; then
    printf '%s\n' 'error: Swift Testing listed no ForgetfulChat test suites.' >&2
    exit 1
fi

task_first_run=1
task_run_count=0
task_total_count=0
while IFS= read -r task_suite; do
    task_expected_count=$(awk -v suite="$task_suite" 'index($0, suite "/") == 1 { count += 1 } END { print count + 0 }' "$task_test_list")
    if [ "$task_suite" = 'ForgetfulChatTests.ImageGalleryNavigationTests' ]; then
        while IFS= read -r task_test; do
            printf 'Running isolated AppKit test: %s\n' "$task_test"
            task_run_filter "$task_test" 1 || exit $?
            task_run_count=$((task_run_count + 1))
        done <<EOF
$(awk -v suite="$task_suite" 'index($0, suite "/") == 1 { print $0 }' "$task_test_list")
EOF
    else
        printf 'Running test suite: %s (%s tests)\n' "$task_suite" "$task_expected_count"
        task_run_filter "$task_suite/" "$task_expected_count" || exit $?
        task_run_count=$((task_run_count + 1))
    fi
    task_total_count=$((task_total_count + task_expected_count))
done <"$task_suite_list"
printf 'Core verification passed: %s tests in %s isolated runs.\n' "$task_total_count" "$task_run_count"
