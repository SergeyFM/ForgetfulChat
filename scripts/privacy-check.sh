#!/bin/sh
# privacy-check.sh — temporary-home R-12 mock harness for ForgetfulChat on macOS.
set -eu
umask 077

# Prints the supported options and exits as a usage error.
usage() {
    printf '%s\n' 'Usage: privacy-check.sh [--scenario priv01..priv06] [--app-bundle ForgetfulChat.app] [--driver none] [--selftest] [--no-build] [--operator-timeout 1..1800]' >&2
    exit 2
}

scenario=priv01
driver=none
selftest=0
no_build=0
app_bundle_arg=
operator_timeout=900
while [ "$#" -gt 0 ]; do
    case "$1" in
        --scenario) [ "$#" -ge 2 ] || usage; scenario=$2; shift 2 ;;
        --scenario=*) scenario=${1#*=}; shift ;;
        --driver) [ "$#" -ge 2 ] || usage; driver=$2; shift 2 ;;
        --driver=*) driver=${1#*=}; shift ;;
        --app-bundle) [ "$#" -ge 2 ] || usage; app_bundle_arg=$2; shift 2 ;;
        --app-bundle=*) app_bundle_arg=${1#*=}; shift ;;
        --selftest) selftest=1; shift ;;
        --no-build) no_build=1; shift ;;
        --operator-timeout) [ "$#" -ge 2 ] || usage; operator_timeout=$2; shift 2 ;;
        -h|--help) usage ;;
        *) usage ;;
    esac
done
case "$scenario" in priv01|priv02|priv03|priv04|priv05|priv06) ;; *) usage ;; esac
case "$driver" in
    none) ;;
    *) usage ;;
esac
case "$operator_timeout" in ''|0*|*[!0-9]*) usage ;; esac
[ "${#operator_timeout}" -le 4 ] && [ "$operator_timeout" -le 1800 ] || usage

# Resolves project-relative inputs without depending on the caller's directory.
script_dir=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
repo_root=$(CDPATH= cd "$script_dir/.." && pwd -P)
mock_server=$script_dir/privacy-mock-server.py
canary_file=$script_dir/privacy-canaries.txt
settings_fixture=$script_dir/fixtures/privacy-check-settings.json
release_binary=$repo_root/.build/release/ForgetfulChatApp
app_bundle_source=
if [ -n "$app_bundle_arg" ]; then
    case "$app_bundle_arg" in
        /*) app_bundle_source=$app_bundle_arg ;;
        *) app_bundle_source=$repo_root/$app_bundle_arg ;;
    esac
    if [ -L "$app_bundle_source" ] || [ ! -d "$app_bundle_source" ]; then
        printf '%s\n' 'Infrastructure error: the requested app bundle must be an existing non-symlink directory.' >&2
        exit 2
    fi
    app_bundle_source=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$app_bundle_source")
    release_binary=$app_bundle_source/Contents/MacOS/ForgetfulChatApp
fi

if [ "$(uname -s)" != Darwin ]; then
    printf '%s\n' 'Infrastructure error: this harness requires macOS.' >&2
    exit 2
fi
if [ ! -f "$mock_server" ] || [ ! -f "$canary_file" ] || [ ! -f "$settings_fixture" ]; then
    printf '%s\n' 'Infrastructure error: mock server, canary fixture or synthetic settings fixture is missing.' >&2
    exit 2
fi
if [ "$selftest" -eq 0 ] && [ -z "$app_bundle_source" ] && [ "$no_build" -eq 0 ]; then
    if ! sh "$script_dir/build.sh" -c release >/dev/null 2>&1; then
        printf '%s\n' 'Infrastructure error: release build failed; build output was withheld to avoid exposing local paths.' >&2
        exit 2
    fi
fi
if [ "$selftest" -eq 0 ] && [ ! -x "$release_binary" ]; then
    printf '%s\n' 'Infrastructure error: an executable release binary is required for bundle metadata.' >&2
    exit 2
fi
if [ "$selftest" -eq 1 ] && ! command -v cc >/dev/null 2>&1; then
    printf '%s\n' 'Infrastructure error: --selftest requires cc to compile its dummy application.' >&2
    exit 2
fi

# Discovers the home that Foundation uses and prepares a private run directory.
real_home=$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')
real_tmpdir=$(python3 -c 'import os; print(os.path.realpath(os.environ.get("TMPDIR", "/tmp")))')
# LaunchServices and ps report canonical /private/var paths even when TMPDIR uses /var's symlink form.
scratch_parent=$real_tmpdir
scratch=$(mktemp -d "${scratch_parent%/}/privacy-check.XXXXXX")
test_home=$scratch/home
support_dir="$test_home/Library/Application Support/ForgetfulChat"
run_lock=$real_tmpdir/forgetfulchat-privacy-check.lock
run_stamp=$(date -u '+%Y%m%d-%H%M%S')
run_started=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
run_local=$(TZ=Europe/Moscow date '+%Y-%m-%d %H:%M:%S %Z')
evidence_root=$repo_root/docs/development/evidence/privacy
evidence_dir=$evidence_root/${run_stamp}-${scenario}
if ! mkdir -p "$evidence_root" || ! mkdir "$evidence_dir"; then
    rm -rf "$scratch"
    printf '%s\n' 'Infrastructure error: could not create a unique evidence directory.' >&2
    exit 2
fi
run_log=$evidence_dir/run.log
: > "$run_log"

if [ -n "$app_bundle_source" ]; then
    bundle=$app_bundle_source
else
    bundle=$scratch/ForgetfulChat.app
fi
binary=$bundle/Contents/MacOS/ForgetfulChatApp
attachment=$scratch/PRIVACY_CANARY_ATTACHMENT_007.txt
mock_log=$scratch/mock.log
mock_out=$scratch/mock.out
mock_selftest_out=$scratch/mock-selftest.out
trace_raw=$scratch/fs-usage.raw
app_output=$scratch/app-output.txt
pid_file=$scratch/processes.tsv
manifest_key=$scratch/manifest-key
mock_pid=
trace_pid=
app_pid=
port=unavailable
trace_method=unavailable
lock_owned=0
support_diff_result=not-run
scratch_diff_result=not-run
settings_change_result=not-required
canary_result=not-run
mock_test_result=not-run
paste_equal=unknown
assertion_failure=0
infrastructure_failure=0
baseline_ready=0
trace_failed=0
app_process_name=
operator_phase=setup
operator_timer_pid=
launch_requested=0
operator_timed_out=0
os_product=$(sw_vers -productName 2>/dev/null || printf 'macOS')
os_version=$(sw_vers -productVersion 2>/dev/null || printf 'unknown')
os_build=$(sw_vers -buildVersion 2>/dev/null || printf 'unknown')
swift_version=$(swift --version 2>/dev/null | sed -n '1p' || printf 'unavailable')
bundle_sha256=unavailable
release_sha256=not-applicable
bundle_id=unknown

# Replaces personal roots in the one-line operational log before it is retained.
sanitize_text() {
    HOME_TOKEN=$real_home TMP_TOKEN=$real_tmpdir TMP_PARENT=$scratch_parent \
    SCRATCH_TOKEN=$scratch BUNDLE_TOKEN=$bundle PROJECT_TOKEN=$repo_root \
    python3 -c '
import os, sys
text = sys.stdin.read()
pairs = [(os.environ.get("BUNDLE_TOKEN", ""), "BUNDLE"),
         (os.environ.get("SCRATCH_TOKEN", ""), "SCRATCH"),
         (os.environ.get("TMP_PARENT", ""), "SCRATCH"),
         (os.environ.get("TMP_TOKEN", ""), "SCRATCH"),
         (os.environ.get("HOME_TOKEN", ""), "TESTHOME"),
         (os.environ.get("PROJECT_TOKEN", ""), "PROJECT")]
for old, new in sorted(pairs, key=lambda pair: len(pair[0]), reverse=True):
    if old:
        text = text.replace(old, new)
sys.stdout.write(text)'
}

# Writes an operator-visible line and its sanitized form to run.log.
log() {
    printf '%s\n' "$1" | sanitize_text | tee -a "$run_log"
}

# Returns a SHA-256 digest without exposing file contents.
hash_file() {
    shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
}

# Records a process identifier once, with its role for later trace filtering.
record_pid() {
    pid_value=$1
    pid_role=$2
    if ! grep -q "^${pid_value}[[:space:]]" "$pid_file" 2>/dev/null; then
        printf '%s\t%s\n' "$pid_value" "$pid_role" >> "$pid_file"
    fi
}

# Recursively records child processes so trace filtering includes spawned helpers.
record_descendants() {
    parent_pid=$1
    child_pids=$(pgrep -P "$parent_pid" 2>/dev/null || true)
    for child_pid in $child_pids; do
        if ! grep -q "^${child_pid}[[:space:]]" "$pid_file" 2>/dev/null; then
            record_pid "$child_pid" child
            record_descendants "$child_pid"
        fi
    done
}

# Writes before/after listings with per-run opaque entry identifiers.
manifest() {
    MANIFEST_SUPPORT=$support_dir MANIFEST_SCRATCH=$scratch MANIFEST_OUT=$1 MANIFEST_KEY=$manifest_key python3 - <<'PY'
import hashlib, hmac, os, stat
key = open(os.environ["MANIFEST_KEY"], "rb").read()
def entry_id(label, rel):
    digest = hmac.new(key, (label + "\0" + rel).encode(), hashlib.sha256).hexdigest()[:24]
    return label + "/ENTRY-" + digest
roots = [("TESTHOME/Library/Application%20Support/ForgetfulChat", os.environ["MANIFEST_SUPPORT"]),
         ("SCRATCH", os.environ["MANIFEST_SCRATCH"])]
rows = []
for label, root in roots:
    if not os.path.lexists(root):
        rows.append("ABSENT\t0\t0\t{}/ROOT\t0".format(label))
        continue
    if label.startswith("TESTHOME/"):
        try:
            info = os.lstat(root)
            kind = "dir" if stat.S_ISDIR(info.st_mode) and not stat.S_ISLNK(info.st_mode) else "other"
            rows.append("{}\t{}\t{:o}\t{}/ROOT\t{}".format(
                kind, info.st_size, stat.S_IMODE(info.st_mode), label, info.st_mtime_ns))
        except OSError as error:
            rows.append("ERROR\t0\t0\t{}/ROOT\t{}".format(label, type(error).__name__))
    stack = [(root, "")]
    while stack:
        parent, parent_rel = stack.pop()
        try:
            entries = sorted(os.scandir(parent), key=lambda entry: entry.name)
        except OSError as error:
            rows.append("ERROR\t0\t0\t{}\t{}".format(label + "/ROOT", type(error).__name__))
            continue
        for entry in entries:
            rel = entry.name if not parent_rel else parent_rel + "/" + entry.name
            try:
                info = os.lstat(entry.path)
            except OSError as error:
                rows.append("ERROR\t0\t0\t{}\t{}".format(entry_id(label, rel), type(error).__name__))
                continue
            if stat.S_ISDIR(info.st_mode) and not stat.S_ISLNK(info.st_mode):
                kind = "dir"
                stack.append((entry.path, rel))
            elif stat.S_ISREG(info.st_mode): kind = "file"
            elif stat.S_ISLNK(info.st_mode): kind = "symlink"
            else: kind = "other"
            rows.append("{}\t{}\t{:o}\t{}\t{}".format(
                kind, info.st_size, stat.S_IMODE(info.st_mode), entry_id(label, rel), info.st_mtime_ns))
with open(os.environ["MANIFEST_OUT"], "w", encoding="utf-8") as output:
    output.write("kind\tsize\tmode-octal\ttokenized-path\tmtime-ns\n")
    output.write("\n".join(sorted(rows)) + "\n")
PY
}

# Compares the support directory alone and scratch apart from harness-owned files.
compare_manifests() {
    DIFF_BEFORE=$1 DIFF_AFTER=$2 DIFF_OUT=$3 DIFF_KIND=$4 DIFF_KEY=$manifest_key python3 - <<'PY'
import hashlib, hmac, os

def read(path):
    rows = {}
    with open(path, encoding="utf-8") as stream:
        next(stream, None)
        for line in stream:
            fields = line.rstrip("\n").split("\t")
            rows[fields[3]] = line.rstrip("\n")
    return rows
before, after = read(os.environ["DIFF_BEFORE"]), read(os.environ["DIFF_AFTER"])
key = open(os.environ["DIFF_KEY"], "rb").read()
def scratch_id(rel):
    digest = hmac.new(key, ("SCRATCH\0" + rel).encode(), hashlib.sha256).hexdigest()[:24]
    return "SCRATCH/ENTRY-" + digest
ignore = {scratch_id(name) for name in (
    "mock.log", "mock.out", "mock-selftest.out", "fs-usage.raw", "app-output.txt",
    "processes.tsv", "manifest-key", "codesign.out", "support-changes.count",
    "scratch-changes.count", "canary-scan.out")}
changed = []
for path in sorted(set(before) | set(after)):
    if path.endswith("/ROOT"):
        continue
    if os.environ["DIFF_KIND"] == "support" and not path.startswith("TESTHOME/"):
        continue
    if os.environ["DIFF_KIND"] == "scratch":
        if not path.startswith("SCRATCH/") or path in ignore:
            continue
    if before.get(path) != after.get(path):
        changed.append((path, before.get(path, "ABSENT"), after.get(path, "ABSENT")))
with open(os.environ["DIFF_OUT"], "w", encoding="utf-8") as output:
    if not changed:
        output.write("EMPTY\n")
    for path, old, new in changed:
        output.write("PATH\t{}\nBEFORE\t{}\nAFTER\t{}\n".format(path, old, new))
print(len(changed))
PY
}

# Accepts only the explicit PRIV-04 config save and its containing directory metadata change.
validate_priv04_settings_change() {
    SETTING_BEFORE=$1 SETTING_AFTER=$2 SETTING_KEY=$3 SETTING_OUT=$4 python3 - <<'PY'
import hashlib, hmac, json, os

key = open(os.environ["SETTING_KEY"], "rb").read()
def entry_id(label, relative):
    digest = hmac.new(key, (label + "\0" + relative).encode(), hashlib.sha256).hexdigest()[:24]
    return label + "/ENTRY-" + digest
def read_manifest(path):
    entries = {}
    with open(path, encoding="utf-8") as stream:
        next(stream, None)
        for line in stream:
            fields = line.rstrip("\n").split("\t")
            entries[fields[3]] = {"kind": fields[0], "size": int(fields[1]),
                                  "mode": int(fields[2], 8), "mtime": fields[4]}
    return entries

before = read_manifest(os.environ["SETTING_BEFORE"])
after = read_manifest(os.environ["SETTING_AFTER"])
support_label = "TESTHOME/Library/Application%20Support/ForgetfulChat"
support_config = entry_id(support_label, "config.json")
scratch_config = entry_id("SCRATCH", "home/Library/Application Support/ForgetfulChat/config.json")
scratch_directory = entry_id("SCRATCH", "home/Library/Application Support/ForgetfulChat")
scratch_internal = {entry_id("SCRATCH", name) for name in (
    "mock.log", "mock.out", "mock-selftest.out", "fs-usage.raw", "app-output.txt",
    "processes.tsv", "manifest-key", "codesign.out", "support-changes.count",
    "scratch-changes.count", "canary-scan.out")}
def changed(entries_before, entries_after, predicate):
    return {path for path in set(entries_before) | set(entries_after)
            if predicate(path) and entries_before.get(path) != entries_after.get(path)}

support_changes = changed(before, after, lambda path: path.startswith("TESTHOME/") and not path.endswith("/ROOT"))
scratch_changes = changed(before, after, lambda path: path.startswith("SCRATCH/") and path not in scratch_internal)
expected_support = {support_config}
expected_scratch = {scratch_config, scratch_directory}
support_ok = support_changes == expected_support
scratch_ok = scratch_changes == expected_scratch
before_file = before.get(support_config, {})
after_file = after.get(support_config, {})
before_dir = before.get(support_label + "/ROOT", {})
after_dir = after.get(support_label + "/ROOT", {})
metadata_ok = (before_file.get("kind") == after_file.get("kind") == "file" and
               before_file.get("mode") == after_file.get("mode") == 0o600 and
               after_file.get("size", 0) > 0 and
               before_dir.get("kind") == after_dir.get("kind") == "dir" and
               before_dir.get("mode") == after_dir.get("mode") == 0o700)
valid = support_ok and scratch_ok and metadata_ok
record = {"status": "verified" if valid else "failed",
          "scope": "PRIV-04 explicit config.json save only",
          "checks": {"support_config_only": support_ok,
                     "scratch_contains_only_config_and_directory_metadata": scratch_ok,
                     "config_mode_0600_and_support_directory_mode_0700": metadata_ok}}
with open(os.environ["SETTING_OUT"], "w", encoding="utf-8") as output:
    json.dump(record, output, indent=2, sort_keys=True)
    output.write("\n")
raise SystemExit(0 if valid else 1)
PY
}

# Hashes clipboard text in memory without writing the raw clipboard to disk.
capture_pasteboard() {
    PB_SELFTEST=$selftest PB_REQUIRE_SENTINEL=${2:-0} python3 - <<'PYCLIP' > "$1"
import hashlib, os, subprocess
try:
    raw = (b"synthetic selftest clipboard" if os.environ["PB_SELFTEST"] == "1"
           else subprocess.check_output(["/usr/bin/pbpaste"], stderr=subprocess.DEVNULL, timeout=5))
except (OSError, subprocess.SubprocessError):
    print("capture=unavailable")
    raise SystemExit(1)
if os.environ["PB_REQUIRE_SENTINEL"] == "1" and raw != b"FORGETFULCHAT_SYNTHETIC_CLIPBOARD":
    print("capture=synthetic-sentinel-required")
    raise SystemExit(1)
print("capture=available\tbytes={}\tsha256={}".format(len(raw), hashlib.sha256(raw).hexdigest()))
PYCLIP
}

# Starts a process-name-filtered trace before LaunchServices opens the app.
start_trace() {
    trace_process_name=$1
    if ! sudo -n true >/dev/null 2>&1; then trace_failed=1; return 0; fi
    sudo -n fs_usage -w -f filesys "$trace_process_name" >> "$trace_raw" 2>&1 &
    trace_pid=$!
    sleep 1
    trace_state=$(ps -p "$trace_pid" -o stat= 2>/dev/null | tr -d ' ' || true)
    case "$trace_state" in
    ''|Z*|z*)
        wait "$trace_pid" 2>/dev/null || true
        trace_pid=
        trace_failed=1
        ;;
    *)
        trace_method=fs_usage
        record_pid "$trace_pid" trace
        ;;
    esac
}

# Stops only the current instance capture with a bounded TERM/wait/KILL sequence.
stop_trace() {
    if [ -n "$trace_pid" ]; then
        # fs_usage runs as root, so signal only its captured child and parent with noninteractive sudo.
        trace_children=$(pgrep -P "$trace_pid" 2>/dev/null || true)
        for child_pid in $trace_children; do sudo -n kill -TERM "$child_pid" 2>/dev/null || true; done
        sudo -n kill -TERM "$trace_pid" 2>/dev/null || true
        trace_wait_steps=0
        while [ "$trace_wait_steps" -lt 25 ]; do
            trace_alive=0
            sudo -n kill -0 "$trace_pid" 2>/dev/null && trace_alive=1
            for child_pid in $trace_children; do
                sudo -n kill -0 "$child_pid" 2>/dev/null && trace_alive=1
            done
            [ "$trace_alive" -eq 1 ] || break
            sleep 0.2
            trace_wait_steps=$((trace_wait_steps + 1))
        done
        for child_pid in $trace_children; do
            sudo -n kill -0 "$child_pid" 2>/dev/null && sudo -n kill -KILL "$child_pid" 2>/dev/null || true
        done
        sudo -n kill -0 "$trace_pid" 2>/dev/null && sudo -n kill -KILL "$trace_pid" 2>/dev/null || true
        # Reap only after the process exits. Failed privilege/escalation must stay bounded.
        trace_wait_steps=0
        while kill -0 "$trace_pid" 2>/dev/null && [ "$trace_wait_steps" -lt 5 ]; do
            sleep 0.2
            trace_wait_steps=$((trace_wait_steps + 1))
        done
        if kill -0 "$trace_pid" 2>/dev/null; then
            trace_failed=1
            log 'Infrastructure error: the trace process did not stop.'
        else
            wait "$trace_pid" 2>/dev/null || true
        fi
        trace_pid=
    fi
}

# Keeps only the target app process-name rows and sanitizes their path roots.
parse_trace() {
    if [ "$trace_method" = fs_usage ] && [ -s "$trace_raw" ]; then
        TRACE_RAW=$trace_raw TRACE_OUT=$evidence_dir/fs_usage.txt TRACE_APP_NAME=$app_process_name \
        TRACE_HOME=$real_home TRACE_TEST_HOME=$test_home TRACE_TMP=$real_tmpdir TRACE_SCRATCH=$scratch \
        TRACE_BUNDLE=$bundle TRACE_PROJECT=$repo_root python3 - <<'PY'
import os, re
process_name = os.environ["TRACE_APP_NAME"]
if not process_name:
    raise SystemExit("app process name was not recorded")
paths = [(os.environ["TRACE_BUNDLE"], "BUNDLE"), (os.environ["TRACE_TEST_HOME"], "TESTHOME"),
         (os.environ["TRACE_SCRATCH"], "SCRATCH"), (os.environ["TRACE_HOME"], "HOSTHOME"), (os.environ["TRACE_TMP"], "SCRATCH"),
         (os.environ["TRACE_PROJECT"], "PROJECT")]
kept = []
with open(os.environ["TRACE_RAW"], "r", encoding="utf-8", errors="replace") as source:
    for line in source:
        labels = line.rstrip().split()
        if not labels: continue
        label = labels[-1]
        if label != process_name and not (label.startswith(process_name + ".") and label[len(process_name) + 1:].isdigit()): continue
        for old, new in sorted(paths, key=lambda pair: len(pair[0]), reverse=True):
            if old: line = line.replace(old, new)
        # fs_usage may show macOS' /private/var/folders alias instead of TMPDIR.
        # Normalize every runtime temp root so sanitized evidence never retains it.
        line = re.sub(r"/?(?:private/)?var/folders/[^\s]+", "TMPDIR", line)
        kept.append(line[:-1] if line.endswith(chr(10)) else line)
with open(os.environ["TRACE_OUT"], "w", encoding="utf-8") as output:
    newline = chr(10)
    output.write(newline.join(kept) + (newline if kept else ""))
PY
        rm -f "$trace_raw"
    elif [ "$trace_method" = fs_usage ]; then
        trace_method=unavailable
    fi
    if [ "$trace_method" = unavailable ]; then
        printf '%s\n' 'trace_method=unavailable' 'reason=noninteractive tracing privilege was unavailable or tracing did not start' > "$evidence_dir/trace-unavailable.txt"
    fi
}

# Scans monitored files and sanitized trace for the configured synthetic forms.
scan_canaries() {
    SCAN_CANARIES=$canary_file SCAN_SUPPORT=$support_dir SCAN_SCRATCH=$scratch \
    SCAN_TRACE=$evidence_dir/fs_usage.txt SCAN_OUT=$evidence_dir/canary-results.tsv SCAN_KEY=$manifest_key python3 - <<'PY'
import base64, hashlib, hmac, os, stat
from pathlib import Path
key = open(os.environ["SCAN_KEY"], "rb").read()
def entry_id(label, rel):
    digest = hmac.new(key, (label + "\0" + rel).encode(), hashlib.sha256).hexdigest()[:24]
    return label + "/ENTRY-" + digest
canaries = []
for line in Path(os.environ["SCAN_CANARIES"]).read_text(encoding="utf-8").splitlines():
    if line and not line.startswith("#"):
        label, value = line.split("\t", 1)
        canaries.append((label, value.encode("utf-8")))
roots = [("TESTHOME/Library/Application%20Support/ForgetfulChat", Path(os.environ["SCAN_SUPPORT"])),
         ("SCRATCH", Path(os.environ["SCAN_SCRATCH"]))]
trace = Path(os.environ["SCAN_TRACE"])
if trace.is_file(): roots.append(("EVIDENCE/fs_usage.txt", trace))
files, errors = [], []
for token, root in roots:
    if not os.path.lexists(root): continue
    if root.is_file(): files.append((token, root.name, str(root), root)); continue
    for parent, dirs, names in os.walk(root, followlinks=False):
        dirs[:] = [name for name in dirs if not (Path(parent) / name).is_symlink()]
        for name in names:
            path = Path(parent) / name
            try: info = path.lstat()
            except OSError as error:
                errors.append(type(error).__name__); continue
            if stat.S_ISREG(info.st_mode):
                rel = path.relative_to(root).as_posix()
                path_token = entry_id(token, rel)
                files.append((path_token, path.name, str(path), path))
def contains(path, needle):
    overlap = max(0, len(needle) - 1); tail = b""
    try:
        with open(path, "rb") as stream:
            while True:
                chunk = stream.read(1024 * 1024)
                if not chunk: return False
                data = tail + chunk
                if needle in data: return True
                tail = data[-overlap:] if overlap else b""
    except OSError as error:
        errors.append(type(error).__name__); return False
rows, unexpected = [], False
attachment_name = "PRIVACY_CANARY_ATTACHMENT_007.txt"
for label, value in canaries:
    text = value.decode("utf-8")
    forms = [("utf8", value), ("utf16le", text.encode("utf-16le")),
             ("utf16be", text.encode("utf-16be")), ("base64", base64.b64encode(value))]
    for form, needle in forms:
        hits = []
        for path_token, basename, actual_path, path in files:
            path_hit = form == "utf8" and text in actual_path
            data_hit = contains(path, needle)
            if path_hit or data_hit:
                allowed = ((label == "ATTACHMENT_NAME" and form == "utf8" and
                            ((basename == attachment_name and path_token.startswith("SCRATCH/ENTRY-")) or
                             path_token == "EVIDENCE/fs_usage.txt")) or
                           (label == "ATTACHMENT_CONTENT" and form == "utf8" and
                            basename == attachment_name and path_token.startswith("SCRATCH/ENTRY-")))
                hits.append((path_token, allowed))
        if not hits: rows.append("{}\t{}\tMISS".format(label, form))
        for path_token, allowed in hits:
            state = "HIT_ALLOWED" if allowed else "HIT_UNEXPECTED"
            rows.append("{}\t{}\t{}\t{}".format(label, form, state, path_token))
            if not allowed: unexpected = True
if errors:
    rows.extend("SCAN_ERROR\t{}".format(error) for error in errors)
    unexpected = True
with open(os.environ["SCAN_OUT"], "w", encoding="utf-8") as output:
    output.write("label\tform\tresult\tpath-token\n")
    output.write("\n".join(rows) + "\n")
print("canaries={} unexpected={} errors={}".format(len(canaries), int(unexpected), len(errors)))
raise SystemExit(1 if unexpected else 0)
PY
}

# Stops one owned PID with a bounded grace period before forcing it to exit.
stop_owned_process() {
    owned_pid=$1
    kill -TERM "$owned_pid" 2>/dev/null || true
    for pause in 1 1 1; do
        kill -0 "$owned_pid" 2>/dev/null || return 0
        sleep "$pause"
    done
    kill -KILL "$owned_pid" 2>/dev/null || true
    sleep 1
    ! kill -0 "$owned_pid" 2>/dev/null
}

# Stops only processes whose command line names this run's private bundle executable.
stop_run_bundle_processes() {
    bundle_pids=$(pgrep -f "$bundle" 2>/dev/null || true)
    for bundle_pid in $bundle_pids; do
        [ "$bundle_pid" = "$$" ] && continue
        process_command=$(ps -p "$bundle_pid" -o command= 2>/dev/null || true)
        case "$process_command" in
            *"$bundle"*)
                # Requiring the executable path excludes pgrep itself, whose arguments include the bundle path.
                case "$process_command" in *"$binary"*) ;; *) continue ;; esac
                stop_owned_process "$bundle_pid" || return 1
                ;;
        esac
    done
}

# Closes test processes, removes the temporary home, and records evidence on normal or interrupted exit.
cleanup() {
    result=$?
    trap - EXIT
    trap '' HUP INT TERM USR1
    if [ -n "$operator_timer_pid" ]; then
        kill "$operator_timer_pid" 2>/dev/null || true
        wait "$operator_timer_pid" 2>/dev/null || true
    fi
    set +e
    if [ -z "$app_pid" ] && [ "$launch_requested" -eq 1 ]; then
        app_pid=$(find_bundle_pid)
    fi
    app_stopped=1
    if [ -n "$app_pid" ] && ! stop_owned_process "$app_pid"; then
        app_stopped=0
        infrastructure_failure=1
    fi
    if [ -n "$mock_pid" ] && ! stop_owned_process "$mock_pid"; then infrastructure_failure=1; fi
    if [ -f "$mock_log" ]; then cp "$mock_log" "$evidence_dir/mock.log"; fi
    stop_trace
    parse_trace
    if [ "$baseline_ready" -eq 1 ]; then
        manifest "$evidence_dir/manifest-after.txt"
        compare_manifests "$evidence_dir/manifest-before.txt" "$evidence_dir/manifest-after.txt" "$evidence_dir/support-diff.txt" support > "$scratch/support-changes.count"
        compare_manifests "$evidence_dir/manifest-before.txt" "$evidence_dir/manifest-after.txt" "$evidence_dir/scratch-diff.txt" scratch > "$scratch/scratch-changes.count"
        if [ "$(cat "$scratch/support-changes.count" 2>/dev/null)" = 0 ]; then support_diff_result=empty; else support_diff_result=changed; fi
        if [ "$(cat "$scratch/scratch-changes.count" 2>/dev/null)" = 0 ]; then scratch_diff_result=empty; else scratch_diff_result=changed; fi
        if [ "$scenario" = priv04 ]; then
            if validate_priv04_settings_change "$evidence_dir/manifest-before.txt" "$evidence_dir/manifest-after.txt" "$manifest_key" "$evidence_dir/settings-change-validation.json"; then
                settings_change_result=verified
                log 'ASSERTION priv04-explicit-settings-only-change=passed'
            else
                settings_change_result=failed
                log 'ASSERTION priv04-explicit-settings-only-change=failed'
            fi
        fi
    fi
    if [ "$baseline_ready" -eq 1 ]; then
        if ! capture_pasteboard "$evidence_dir/pasteboard-after.txt"; then
            infrastructure_failure=1
        elif cmp -s "$evidence_dir/pasteboard-before.txt" "$evidence_dir/pasteboard-after.txt"; then
            paste_equal=true
        else
            paste_equal=false
            [ "$scenario" = priv06 ] || assertion_failure=1
        fi
        if [ -f "$evidence_dir/support-diff.txt" ]; then
            if [ "$scenario" != priv03 ] && [ "$support_diff_result" != empty ] && [ "$settings_change_result" != verified ]; then assertion_failure=1; fi
            if [ "$scenario" != priv03 ] && [ "$scratch_diff_result" != empty ] && [ "$settings_change_result" != verified ]; then assertion_failure=1; fi
        fi
        if ! scan_canaries > "$scratch/canary-scan.out" 2>&1; then
            canary_result=unexpected
            assertion_failure=1
        else
            canary_result=clean-with-attachment-allowlist
        fi
    fi
    trace_events=0
    [ ! -f "$evidence_dir/fs_usage.txt" ] || trace_events=$(wc -l < "$evidence_dir/fs_usage.txt" | tr -d ' ')
    if [ "$trace_method" = unavailable ] || [ "$trace_failed" -eq 1 ] ||
        { [ "$selftest" -eq 0 ] && [ "$trace_events" -eq 0 ]; }; then infrastructure_failure=1; fi
    if [ "$result" -eq 0 ] && [ "$assertion_failure" -eq 1 ]; then result=1; fi
    if [ "$result" -eq 0 ] && [ "$infrastructure_failure" -eq 1 ]; then result=2; fi
    if [ "$result" -eq 0 ]; then final_status=complete; elif [ "$result" -eq 1 ]; then final_status=failed; else final_status=incomplete; fi
    ended=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
    if [ "$paste_equal" = true ]; then paste_assertion=unchanged; elif [ "$scenario" = priv06 ]; then paste_assertion=operator-review-required; else paste_assertion=failed-or-unavailable; fi
    E_PHASE=$operator_phase E_OPERATOR_TIMEOUT=$operator_timeout E_OPERATOR_TIMED_OUT=$operator_timed_out E_TRACE_FAILED=$trace_failed \
    E_STATUS=$final_status E_EXIT=$result E_SCENARIO=$scenario E_DRIVER=$driver E_SELFTEST=$selftest E_NO_BUILD=$no_build \
    E_STARTED=$run_started E_ENDED=$ended E_LOCAL=$run_local E_OS_PRODUCT=$os_product E_OS_VERSION=$os_version E_OS_BUILD=$os_build \
    E_SWIFT=$swift_version E_HASH=$release_sha256 E_BUNDLE_HASH=$bundle_sha256 E_TRACE=$trace_method E_EVENTS=$trace_events E_PORT=$port \
    E_PASTE_ASSERT=$paste_assertion \
    E_SUPPORT_DIFF=$support_diff_result E_SCRATCH_DIFF=$scratch_diff_result E_SETTINGS_CHANGE=$settings_change_result E_CANARY=$canary_result E_MOCK=$mock_test_result \
    E_PID_FILE=$pid_file E_BUNDLE_ID=$bundle_id E_BUNDLE_ARG=$app_bundle_arg python3 - <<'PY' > "$evidence_dir/evidence.json"
import json, os
processes = []
try:
    for row in open(os.environ["E_PID_FILE"], encoding="utf-8"):
        fields = row.rstrip("\n").split("\t", 1)
        if len(fields) == 2 and fields[0].isdigit(): processes.append({"pid": int(fields[0]), "role": fields[1]})
except OSError: pass
record = {
    "schema_version": 1,
    "status": os.environ["E_STATUS"], "exit_status": int(os.environ["E_EXIT"]),
    "scope": "harness-selftest-only" if os.environ["E_SELFTEST"] == "1" else "operator-driven-mock-scenario",
    "command": "scripts/privacy-check.sh --scenario {} --driver {}{}{}{} --operator-timeout {}".format(
        os.environ["E_SCENARIO"], os.environ["E_DRIVER"],
        " --selftest" if os.environ["E_SELFTEST"] == "1" else "",
        " --no-build" if os.environ["E_NO_BUILD"] == "1" else "",
        " --app-bundle " + ("BUNDLE" if os.path.isabs(os.environ["E_BUNDLE_ARG"]) else os.environ["E_BUNDLE_ARG"])
            if os.environ["E_BUNDLE_ARG"] else "",
        os.environ["E_OPERATOR_TIMEOUT"]),
    "operator": {"phase": os.environ["E_PHASE"], "timeout_seconds": int(os.environ["E_OPERATOR_TIMEOUT"]),
                 "timed_out": os.environ["E_OPERATOR_TIMED_OUT"] == "1"},
    "started_utc": os.environ["E_STARTED"], "ended_utc": os.environ["E_ENDED"], "local_time": os.environ["E_LOCAL"],
    "platform": {"product": os.environ["E_OS_PRODUCT"], "version": os.environ["E_OS_VERSION"],
                 "build": os.environ["E_OS_BUILD"], "architecture": os.uname().machine, "swift": os.environ["E_SWIFT"]},
    "application": {"bundle_id": os.environ["E_BUNDLE_ID"], "bundle_path": "BUNDLE",
                    "release_binary_sha256": os.environ["E_HASH"],
                    "launched_binary_sha256": os.environ["E_BUNDLE_HASH"]},
    "mock": {"bind": "127.0.0.1", "port": os.environ["E_PORT"]},
    "trace": {"method": os.environ["E_TRACE"], "attributed_lines": int(os.environ["E_EVENTS"] or "0"),
              "capture_failed": os.environ["E_TRACE_FAILED"] == "1",
              "artifact": "fs_usage.txt" if os.environ["E_TRACE"] == "fs_usage" else "trace-unavailable.txt"},
    "processes": processes,
    "configuration": {"mode": "temporary-home",
                       "settings_fixture": "none" if os.environ["E_SELFTEST"] == "1" else "synthetic-loopback"},
    "assertions": {"mock_selectors": os.environ["E_MOCK"], "support_diff": os.environ["E_SUPPORT_DIFF"],
                   "scratch_app_diff": os.environ["E_SCRATCH_DIFF"], "settings_change": os.environ["E_SETTINGS_CHANGE"],
                   "pasteboard": os.environ["E_PASTE_ASSERT"],
                   "canaries": os.environ["E_CANARY"]},
    "paths": {"support": "TESTHOME/Library/Application%20Support/ForgetfulChat", "scratch": "SCRATCH",
              "bundle": "BUNDLE", "evidence": "PROJECT/docs/development/evidence/privacy"},
    "limitations": ["Selftest launches a compiled dummy bundle via LaunchServices and is not an application R-12 pass.",
                    "Pasteboard evidence contains byte count and SHA-256 only, never raw content.",
                    "The trace and directory checks do not claim forensic OS or remote-provider erasure."],
}
print(json.dumps(record, indent=2, sort_keys=True))
PY
    log "RESULT status=$final_status exit=$result trace=$trace_method evidence=PROJECT/docs/development/evidence/privacy/${run_stamp}-${scenario}"
    if [ "$app_stopped" -eq 1 ]; then
        rm -rf "$scratch"
        if [ "$lock_owned" -eq 1 ]; then rmdir "$run_lock"; fi
    else
        rm -f "$trace_raw" "$app_output"
        printf 'App shutdown failed. Temporary test directory retained at %s\n' "$scratch" >&2
    fi
    exit "$result"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Real runs require the active desktop and an exclusive test session.
mkdir -m 700 "$test_home"
if [ "$selftest" -eq 0 ]; then
    if [ "$(id -u)" = 0 ] || [ "$(stat -f %u /dev/console)" != "$(id -u)" ]; then
        log 'Infrastructure error: run from the active macOS console account.'
        exit 2
    fi
    if ! mkdir "$run_lock" 2>/dev/null; then
        log 'Infrastructure error: another run or an unresolved app shutdown holds the privacy-run lock.'
        exit 2
    fi
    lock_owned=1
    if pgrep -x -u "$(id -u)" ForgetfulChatApp >/dev/null 2>&1; then
        app_lookup=0
    else
        app_lookup=$?
    fi
    if [ "$app_lookup" -ne 1 ]; then
        log 'Infrastructure error: quit existing ForgetfulChat instances and verify process lookup before running the harness.'
        exit 2
    fi
fi

# Creates the self-test dummy, uses a requested release bundle directly, or wraps the release executable.
if [ "$selftest" -eq 1 ]; then
    mkdir -p "$bundle/Contents/MacOS"
    cat > "$scratch/selftest-dummy.c" <<'C'
#include <unistd.h>

/* Keeps the exact executable path visible to LaunchServices polling for about two seconds. */
int main(void) {
    sleep(2);
    return 0;
}
C
    if ! cc "$scratch/selftest-dummy.c" -o "$binary" > "$scratch/cc.out" 2>&1; then
        log 'Infrastructure error: could not compile the selftest dummy application with cc.'
        infrastructure_failure=1
        exit 2
    fi
    chmod 700 "$binary"
    bundle_id=com.sergeyfm.ForgetfulChat
    BUNDLE_PLIST=$bundle/Contents/Info.plist python3 - <<'PY'
import os, plistlib
with open(os.environ["BUNDLE_PLIST"], "wb") as output:
    plistlib.dump({"CFBundleIdentifier": "com.sergeyfm.ForgetfulChat", "CFBundleName": "ForgetfulChat",
                   "CFBundleExecutable": "ForgetfulChatApp", "CFBundlePackageType": "APPL",
                   "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0"}, output, fmt=plistlib.FMT_XML)
PY
    if ! codesign -s - --force "$bundle" > "$scratch/codesign.out" 2>&1 || ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        log 'Infrastructure error: selftest dummy bundle signing or verification failed.'
        infrastructure_failure=1
        exit 2
    fi
    bundle_id=com.sergeyfm.ForgetfulChat
elif [ -n "$app_bundle_source" ]; then
    if [ ! -x "$binary" ]; then
        log 'Infrastructure error: the requested app bundle has no executable binary.'
        infrastructure_failure=1
        exit 2
    fi
    bundle_id=$(BUNDLE_PLIST=$bundle/Contents/Info.plist python3 - <<'PY'
import os, plistlib
with open(os.environ['BUNDLE_PLIST'], 'rb') as source:
    print(plistlib.load(source).get('CFBundleIdentifier', ''))
PY
)
    if [ "$bundle_id" != fm.sergey.ForgetfulChat ]; then
        log 'Infrastructure error: the requested app bundle identifier is not the ForgetfulChat product identifier.'
        infrastructure_failure=1
        exit 2
    fi
    if ! codesign --verify --deep --strict "$bundle" > "$scratch/codesign.out" 2>&1; then
        log 'Infrastructure error: the requested release bundle signature did not verify.'
        infrastructure_failure=1
        exit 2
    fi
else
    mkdir -p "$bundle/Contents/MacOS"
    cp "$release_binary" "$binary"
    chmod 700 "$binary"
    bundle_id=com.sergeyfm.ForgetfulChat
    BUNDLE_PLIST=$bundle/Contents/Info.plist python3 - <<'PY'
import os, plistlib
with open(os.environ["BUNDLE_PLIST"], "wb") as output:
    plistlib.dump({"CFBundleIdentifier": "com.sergeyfm.ForgetfulChat", "CFBundleName": "ForgetfulChat",
                   "CFBundleExecutable": "ForgetfulChatApp", "CFBundlePackageType": "APPL",
                   "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0"}, output, fmt=plistlib.FMT_XML)
PY
    if ! codesign -s - --force "$bundle" > "$scratch/codesign.out" 2>&1 || ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        log 'Infrastructure error: ad-hoc app-bundle signing or verification failed.'
        infrastructure_failure=1
        exit 2
    fi
fi
bundle_sha256=$(hash_file "$binary")
if [ "$selftest" -eq 0 ]; then release_sha256=$bundle_sha256; fi
printf '%s\n' 'PRIVACY_CANARY_ATTACHMENT_BYTES_008' > "$attachment"
: > "$mock_log"
: > "$mock_out"
: > "$mock_selftest_out"
: > "$trace_raw"
: > "$app_output"
: > "$pid_file"

# Starts the deterministic loopback server on the first free assigned port.
port=8899
mock_ready=0
while [ "$port" -ge 8891 ]; do
    python3 "$mock_server" --port "$port" --log-file "$mock_log" > "$mock_out" 2>&1 &
    mock_pid=$!
    tries=0
    while [ "$tries" -lt 15 ]; do
        if grep -q "^READY $port$" "$mock_out" 2>/dev/null; then mock_ready=1; break; fi
        if ! kill -0 "$mock_pid" 2>/dev/null; then break; fi
        sleep 0.2
        tries=$((tries + 1))
    done
    if [ "$mock_ready" -eq 1 ]; then break; fi
    kill "$mock_pid" 2>/dev/null || true
    wait "$mock_pid" 2>/dev/null || true
    mock_pid=
    port=$((port - 1))
done
if [ "$mock_ready" -ne 1 ]; then
    log 'Infrastructure error: no loopback mock-server port in the configured range was available.'
    infrastructure_failure=1
    exit 2
fi
record_pid "$mock_pid" mock-server

# Checks selector precedence, response fixtures and deterministic asset endpoints in memory.
if python3 - "$port" > "$mock_selftest_out" 2>&1 <<'PY'
import http.client, json, sys
port = int(sys.argv[1])
def post(text, header=None, path="/v1/chat/completions"):
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    headers = {"Content-Type": "application/json"}
    if header is not None: headers["X-Privacy-Scenario"] = header
    body = json.dumps({"messages": [{"role": "user", "content": text}]})
    connection.request("POST", path, body=body, headers=headers)
    response = connection.getresponse(); status = response.status; data = response.read(); connection.close()
    return status, data
assert post("PRIVSCN-429")[0] == 429
assert post("PRIVSCN-401")[0] == 401
assert post("PRIVSCN-ERR")[0] == 500
echo_status, echo_body = post("PRIVSCN-ECHO")
assert echo_status == 500 and b"PRIVSCN-ECHO" in echo_body
assert post("PRIVSCN-429", "ok")[0] == 200
assert post("no selector", "err401")[0] == 401
assert post("PRIVSCN-CHUNKED")[0] == 200
assert post("PRIVSCN-SLOW")[0] == 200
status1, chat1 = post("PRIVACY_CANARY_PRIV01_CHAT1")
status2, chat2 = post("PRIVACY_CANARY_PRIV01_CHAT2")
assert status1 == status2 == 200
for marker in (b"PRIVACY_CANARY_PRIV01_CHAT1_NATIVE", b"<thinking>", b"```text", b"/assets/file-NEXT.txt", b"image_url"):
    assert marker in chat1
assert b"PRIVACY_CANARY_PRIV01_CHAT2_NATIVE" in chat2
assert b"PRIVACY_CANARY_PRIV01_CHAT2_CODE" in chat2
status, image_json = post("PRIVACY_CANARY_PRIV01_CHAT1 PRIVSCN-IMG", path="/v1/images/generations")
assert status == 200
image_url = json.loads(image_json)["data"][0]["url"]
connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
connection.request("GET", image_url.replace("http://127.0.0.1:{}".format(port), ""))
response = connection.getresponse(); image = response.read(); assert response.status == 200
assert b"PRIVACY_CANARY_PRIV01_CHAT1_IMAGE_BYTES" in image
connection.close()
connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
connection.request("GET", "/assets/file-NEXT.txt?variant=chat2")
response = connection.getresponse(); file_data = response.read(); assert response.status == 200
assert b"PRIVACY_CANARY_PRIV01_CHAT2_FILE_BYTES" in file_data
connection.close()
for asset_path in ("/assets/big.txt?size=4096", "/assets/chunked.txt?size=4096&chunked=1"):
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    connection.request("GET", asset_path)
    response = connection.getresponse(); asset_data = response.read()
    assert response.status == 200 and len(asset_data) == 4096
    connection.close()
assert b"/assets/big.txt?size=33554433" in post("PRIVSCN-BIG-ASSET")[1]
assert b"/assets/chunked.txt?size=33554433" in post("PRIVSCN-CHUNKED-ASSET")[1]
print("mock-selftest=passed")
PY
then
    mock_test_result=passed
    log 'ASSERTION mock-selectors-and-assets=passed'
else
    mock_test_result=failed
    log 'Assertion failure: mock selector selftest failed; details withheld.'
    assertion_failure=1
fi

# Starts process-name-filtered tracing before each app launch to include startup I/O.
if sudo -n true >/dev/null 2>&1; then
    log 'TRACE method=fs_usage; process-name-filtered filesystem capture starts before each app launch.'
else
    trace_method=unavailable
    log 'TRACE method=unavailable; final status will be incomplete.'
fi
require_sentinel=0
if [ "$selftest" -eq 0 ] && [ "$scenario" = priv06 ]; then require_sentinel=1; fi
# Seeds provider settings that point only to this run's loopback mock before taking the baseline.
if [ "$selftest" -eq 0 ]; then
    FIXTURE_SOURCE=$settings_fixture FIXTURE_SUPPORT=$support_dir MOCK_PORT=$port python3 - <<'PY'
import json, os, pathlib
support = pathlib.Path(os.environ['FIXTURE_SUPPORT'])
support.mkdir(mode=0o700, parents=True, exist_ok=False)
os.chmod(support, 0o700)
settings = json.loads(pathlib.Path(os.environ['FIXTURE_SOURCE']).read_text(encoding='utf-8'))
endpoint = 'http://127.0.0.1:{}/v1'.format(os.environ['MOCK_PORT'])
for provider in settings.get('providers', []):
    provider['baseURL'] = endpoint
for provider in settings.get('additionalImageProviders', []):
    provider['baseURL'] = endpoint
if settings.get('imageProvider') is not None:
    settings['imageProvider']['baseURL'] = endpoint
encoded = (json.dumps(settings, indent=2, ensure_ascii=False) + '\n').encode('utf-8')
fd = os.open(support / 'config.json', os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(fd, 'wb') as output:
    output.write(encoded)
    output.flush()
    os.fsync(output.fileno())
PY
    log 'ASSERTION synthetic-loopback-settings=seeded-in-temporary-home mode=0600'
fi
if ! capture_pasteboard "$evidence_dir/pasteboard-before.txt" "$require_sentinel"; then
    log 'Infrastructure error: pasteboard capture failed or PRIV-06 synthetic sentinel is missing.'
    infrastructure_failure=1
    exit 2
fi
MANIFEST_KEY=$manifest_key python3 - <<'PY'
import os, secrets
path = os.environ["MANIFEST_KEY"]
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(fd, "wb") as output:
    output.write(secrets.token_bytes(32))
PY
manifest "$evidence_dir/manifest-before.txt"
baseline_ready=1
# A single timer enforces the shared GUI budget and lets EXIT cleanup preserve evidence.
operator_timeout_expired() {
    operator_timed_out=1
    log "TIMEOUT phase=$operator_phase limit=${operator_timeout}s; collecting evidence and cleaning up."
    exit 124
}

# Identifies only the executable in this run's uniquely named private bundle.
find_bundle_pid() {
    canonical_binary=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$binary") || return 1
    for search_path in "$binary" "$canonical_binary"; do
        candidate_pids=$(pgrep -f -x "$search_path" 2>/dev/null || true)
        for candidate in $candidate_pids; do
            candidate_command=$(ps -p "$candidate" -o command= 2>/dev/null || true)
            if [ "$candidate_command" = "$binary" ] || [ "$candidate_command" = "$canonical_binary" ]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
    done
    return 1
}

# Launches through LaunchServices and records the uniquely matched application PID.
launch_app() {
    app_process_name=$(basename "$binary")
    launch_failure=
    # Command-name filtering is safe only when no other live instance can match it.
    existing_app_pids=$(pgrep -x "$app_process_name" 2>/dev/null || true)
    for existing_app_pid in $existing_app_pids; do
        existing_app_state=$(ps -p "$existing_app_pid" -o stat= 2>/dev/null | tr -d ' ' || true)
        case "$existing_app_state" in
            ''|Z*|z*) ;;
            *)
                launch_failure=preexisting-process
                log 'Infrastructure error: close existing instances of the test app before tracing startup.'
                return 1
                ;;
        esac
    done
    start_trace "$app_process_name"
    launch_requested=1
    # Pass the overrides only to the test instance; LaunchServices does not inherit them.
    if ! open -n --env "HOME=$test_home" --env "CFFIXED_USER_HOME=$test_home" "$bundle" > "$app_output" 2>&1; then
        launch_failure=launch-request
        return 1
    fi
    tries=0
    while [ "$tries" -lt 100 ]; do
        found_pid=$(find_bundle_pid)
        if [ -n "$found_pid" ]; then
            app_pid=$found_pid
            if [ "$selftest" -eq 1 ]; then record_pid "$app_pid" dummy-app; else record_pid "$app_pid" app; fi
            return 0
        fi
        sleep 0.2
        tries=$((tries + 1))
    done
    launch_failure=pid-resolution
    return 1
}

# Waits for the captured PID to exit; only a direct shell child may be waited on explicitly.
wait_for_app() {
    [ -n "$app_pid" ] || return 1
    while kill -0 "$app_pid" 2>/dev/null; do
        process_state=$(ps -p "$app_pid" -o stat= 2>/dev/null | tr -d ' ' || true)
        case "$process_state" in Z*|z*) break ;; esac
        record_descendants "$app_pid"
        sleep 1
    done
    if [ "$selftest" -eq 1 ]; then
        app_parent_pid=$(ps -p "$app_pid" -o ppid= 2>/dev/null | tr -d ' ' || true)
        if [ "$app_parent_pid" = "$$" ]; then wait "$app_pid" || return 1; fi
    fi
    stop_trace
    app_pid=
    launch_requested=0
}

operator_phase=exercise
trap operator_timeout_expired USR1
# Use one clock across the run. Older macOS Python monotonic epochs are per process.
python3 -c '
import os, signal, sys, time
parent, seconds = map(int, sys.argv[1:])
time.sleep(seconds)
if os.getppid() == parent:
    os.kill(parent, signal.SIGUSR1)
' "$$" "$operator_timeout" &
operator_timer_pid=$!
if [ "$selftest" -eq 1 ]; then
    log 'SELFTEST: compiled dummy bundle launched via LaunchServices; the real GUI application is not launched.'
    if ! launch_app; then
        if [ "$launch_failure" = preexisting-process ]; then infrastructure_failure=1; exit 2; fi
        if [ "$launch_failure" = pid-resolution ]; then
            if ! stop_run_bundle_processes; then log 'Infrastructure error: could not stop the unresolved selftest bundle process.'; infrastructure_failure=1; fi
            log 'Assertion failed: selftest dummy application PID could not be resolved.'
            assertion_failure=1
            exit 1
        fi
        log 'Infrastructure error: selftest dummy bundle could not be launched by open.'
        infrastructure_failure=1
        exit 2
    fi
    if ! wait_for_app; then
        log 'Infrastructure error: dummy process wait failed.'
        infrastructure_failure=1
        exit 2
    fi
    if [ "$scenario" = priv01 ]; then
        operator_phase=reopen
        if ! launch_app; then
            if [ "$launch_failure" = preexisting-process ]; then infrastructure_failure=1; exit 2; fi
            if [ "$launch_failure" = pid-resolution ]; then
                if ! stop_run_bundle_processes; then log 'Infrastructure error: could not stop the unresolved selftest reopen process.'; infrastructure_failure=1; fi
                log 'Assertion failed: selftest dummy reopen PID could not be resolved.'
                assertion_failure=1
                exit 1
            fi
            log 'Infrastructure error: selftest dummy reopen bundle could not be launched by open.'
            infrastructure_failure=1
            exit 2
        fi
        if ! wait_for_app; then
            log 'Infrastructure error: dummy reopen wait failed.'
            infrastructure_failure=1
            exit 2
        fi
    fi
else
    log "OPERATOR: synthetic loopback settings are preseeded in the temporary home at http://127.0.0.1:$port/v1; do not enter a real credential or save any other settings."
    log "OPERATOR: synthetic attachment for applicable cases: $attachment"
    case "$scenario" in
        priv01)
            log 'OPERATOR: send PRIVACY_CANARY_PRIV01_CHAT1 and PRIVACY_CANARY_PRIV01_CHAT2 as separate chats; test native/tag thoughts, code, file card and generated-image URL.'
            log 'OPERATOR: use PRIVACY_CANARY_PRIV01_CHAT1 with PRIVSCN-IMG for image generation; leave PRIVACY_CANARY_DRAFT_006 pending; quit normally.' ;;
        priv02) log 'OPERATOR: test discovery and canceled Save; send PRIVSCN-429, PRIVSCN-401, PRIVSCN-ERR, PRIVSCN-ECHO, PRIVSCN-CHUNKED and PRIVSCN-SLOW in separate chats; then save PRIVSCN-BIG-ASSET and PRIVSCN-CHUNKED-ASSET links only to this test directory and confirm both are rejected by the byte limit.' ;;
        priv03) log "OPERATOR: explicitly save settings and generated/file outputs only inside this test directory: $scratch" ;;
        priv04) log 'OPERATOR: close during two streams, cancel quit once then confirm; repeat with confirmation disabled.' ;;
        priv05) log 'OPERATOR: force-quit during streaming/decoding/settings-temp activity, then relaunch for recovery review.' ;;
        priv06) log 'OPERATOR: test Copy, external clipboard replacement and browser handoff; verify owned clipboard clearing and newer external clipboard preservation.' ;;
    esac
    if ! launch_app; then
        if [ "$launch_failure" = preexisting-process ]; then infrastructure_failure=1; exit 2; fi
        if [ "$launch_failure" = pid-resolution ]; then
            if ! stop_run_bundle_processes; then log 'Infrastructure error: could not stop the unresolved application process.'; infrastructure_failure=1; fi
        fi
        log 'Infrastructure error: application PID could not be resolved.'
        infrastructure_failure=1
        exit 2
    fi
    if [ "$scenario" = priv01 ]; then log 'OPERATOR: when finished, choose Quit; do not reopen the app yourself. Wait for the harness empty-session verification prompt.'; fi
    if [ "$scenario" = priv05 ]; then log 'OPERATOR: force-quit the app, then wait for the harness to relaunch the same bundle with the temporary home. Verify the session is empty and quit normally.'; fi
    if ! wait_for_app; then log 'Infrastructure error: app process wait failed.'; infrastructure_failure=1; exit 2; fi
    if [ "$scenario" = priv01 ] || [ "$scenario" = priv05 ]; then
        operator_phase=reopen
        if ! launch_app; then
            if [ "$launch_failure" = preexisting-process ]; then infrastructure_failure=1; exit 2; fi
            if [ "$launch_failure" = pid-resolution ]; then
                if ! stop_run_bundle_processes; then log 'Infrastructure error: could not stop the unresolved reopened application process.'; infrastructure_failure=1; fi
            fi
            log 'Infrastructure error: reopened application PID could not be resolved.'
            infrastructure_failure=1
            exit 2
        fi
        if [ "$scenario" = priv01 ]; then
            log 'OPERATOR: verify the reopened app is empty and quit it within the same time limit.'
        else
            log 'OPERATOR: verify the reopened app is empty after force quit and quit it within the same time limit.'
        fi
        if ! wait_for_app; then log 'Infrastructure error: reopened app wait failed.'; infrastructure_failure=1; exit 2; fi
    fi
fi
operator_phase=finished
exit 0
