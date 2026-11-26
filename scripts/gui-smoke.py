#!/usr/bin/env python3
"""Run one deterministic chat and image smoke check in the active macOS console with temporary settings."""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import errno
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
DRIVER = ROOT / 'scripts/privacy-driver.swift'
MOCK = ROOT / 'scripts/privacy-mock-server.py'
FIXTURE = ROOT / 'scripts/fixtures/gui-smoke-settings.json'
BINARY = ROOT / '.build/release/ForgetfulChatApp'
TRACE_BINARY = ROOT / '.build/smoke-trace/release/ForgetfulChatApp'
CANDIDATE_BUNDLE = ROOT / 'release/0.1.0-dev.20261112/ForgetfulChat.app'
CANDIDATE_BINARY = CANDIDATE_BUNDLE / 'Contents/MacOS/ForgetfulChatApp'
CANDIDATE_SHA256 = '7ca2c510db5986f2950d81fc60f24584fec52359f1f04d582ea4152b0a6924df'
EVIDENCE = ROOT / 'docs/development/evidence/gui-smoke'


LAUNCHER_SOURCE = r'''import AppKit
import Foundation

/// Opens the approved candidate with LaunchServices and observes its termination.
@main struct CandidateLauncher {
    static func main() async {
        let arguments = CommandLine.arguments
        guard arguments.count == 3 else {
            fputs("Usage: candidate-launcher <bundle> <temporary-home>\\n", stderr)
            exit(64)
        }
        let bundleURL = URL(fileURLWithPath: arguments[1], isDirectory: true).standardizedFileURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        configuration.promptsUserIfNeeded = false
        configuration.environment = ["HOME": arguments[2], "CFFIXED_USER_HOME": arguments[2]]
        do {
            let app = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration)
            let actualBundle = app.bundleURL?.standardizedFileURL.path ?? ""
            let launch: [String: Any] = [
                "event": "LAUNCHSERVICES", "pid": Int(app.processIdentifier),
                "bundle_id": app.bundleIdentifier ?? "",
                "bundle_path_matches": actualBundle == bundleURL.path,
            ]
            let launchData = try JSONSerialization.data(withJSONObject: launch, options: [.sortedKeys])
            print(String(decoding: launchData, as: UTF8.self))
            fflush(stdout)
            let launchedAt = ProcessInfo.processInfo.systemUptime
            while !app.isTerminated && ProcessInfo.processInfo.systemUptime - launchedAt < 120 {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard app.isTerminated else {
                fputs("APP_TERMINATION_TIMEOUT\\n", stderr)
                exit(2)
            }
            let termination: [String: Any] = [
                "event": "TERMINATED", "pid": Int(app.processIdentifier),
                "elapsed_seconds": (ProcessInfo.processInfo.systemUptime - launchedAt),
            ]
            let terminationData = try JSONSerialization.data(withJSONObject: termination, options: [.sortedKeys])
            print(String(decoding: terminationData, as: UTF8.self))
        } catch {
            fputs("LAUNCH_FAILED \\(error)\\n", stderr)
            exit(1)
        }
    }
}'''


class SmokeError(Exception):
    """A sanitized failure classified at the stage that produced it."""


def sha(path):
    """Hash the reviewed fixture, implementation or built binary."""
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fixture(port):
    """Set only the ephemeral mock endpoint in the synthetic app settings."""
    config = json.loads(FIXTURE.read_text())
    config['providers'][0]['baseURL'] = config['imageProvider']['baseURL'] = f'http://127.0.0.1:{port}/v1'
    return (json.dumps(config, indent=2) + '\n').encode()


def require_console():
    """Require an active non-root console and avoid concurrent copies of the app."""
    uid = os.getuid()
    if uid == 0 or Path('/dev/console').stat().st_uid != uid:
        raise SmokeError('Run this from the active macOS console account.')
    if subprocess.run(['pgrep', '-x', '-u', str(uid), 'ForgetfulChatApp'],
                      stdout=subprocess.DEVNULL, timeout=5).returncode != 1:
        raise SmokeError('Quit existing ForgetfulChat instances before starting.')


@contextmanager
def owned_process(argv, output, *, env=None):
    """Reap only the process this check started, with bounded teardown."""
    with output.open('wb') as stream:
        proc = subprocess.Popen(argv, stdout=stream, stderr=subprocess.STDOUT, env=env)
        try:
            yield proc
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=3)


def mock_port(proc, output):
    """Resolve the mock's ephemeral port from its ready line."""
    deadline = time.monotonic() + 5
    while proc.poll() is None and time.monotonic() < deadline:
        words = output.read_text(errors='replace').strip().split()
        if len(words) == 2 and words[0] == 'READY' and words[1].isdigit():
            port = int(words[1])
            if 0 < port < 65536:
                return port
        time.sleep(0.1)
    raise SmokeError('Mock startup failed before the port became ready.')


def reserve_attempt(folder, fingerprint, retry):
    """Persist attempts before launch so session resets cannot grant extra retries."""
    attempts = []
    for path in EVIDENCE.glob('*/attempt.json'):
        record = json.loads(path.read_text())
        if record['fingerprint'] == fingerprint:
            attempts.append(path)
    if len(attempts) >= 2 or (attempts and not retry):
        raise SmokeError('This build and test fixture already ran. One replay requires a named change; two attempts exhaust the budget.')
    if retry and not attempts:
        raise SmokeError('A replay requires a prior attempt of this build and fixture.')
    (folder/'attempt.json').write_text(json.dumps({
        'fingerprint': fingerprint, 'attempt': len(attempts) + 1, 'retry_change': retry,
    }, indent=2) + '\n')


def bundle_binary(work, source):
    """Copy and sign the actual release executable in a temporary app bundle."""
    bundle = work/'ForgetfulChat.app'
    binary = bundle/'Contents/MacOS/ForgetfulChatApp'
    binary.parent.mkdir(parents=True)
    shutil.copy2(source, binary)
    (bundle/'Contents/Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'com.sergeyfm.ForgetfulChat', 'CFBundleName': 'ForgetfulChat',
        'CFBundleExecutable': 'ForgetfulChatApp', 'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1',
    }))
    subprocess.run(['codesign', '--force', '--sign', '-', str(bundle)], check=True,
                   capture_output=True, timeout=15)
    return binary


def verify_journal(path):
    """Require real app requests and a successful image download in the clean mock journal."""
    lines = path.read_text().splitlines()
    chat = lines.count('POST\t/v1/chat/completions\t200')
    image = lines.count('POST\t/v1/images/generations\t200')
    asset = lines.count('GET\t/assets/img-NEXT.png\t200')
    writes = sum(line.startswith('SSE_BODY_SENT\t') for line in lines)
    if (chat, image, writes) != (1, 1, 1) or asset < 1:
        raise SmokeError('Mock journal did not confirm exactly one chat, one image and a completed image download.')
    return {'chat': chat, 'image': image, 'image_asset_gets': asset, 'sse_body_writes': writes}


def compile_candidate_launcher(work, sdk):
    """Compile the small LaunchServices owner into the temporary work tree."""
    source_path = work / 'candidate-launcher.swift'
    binary_path = work / 'candidate-launcher'
    source_path.write_text(LAUNCHER_SOURCE, encoding='utf-8')
    subprocess.run([
        'swiftc', '-parse-as-library', '-sdk', str(sdk),
        '-module-cache-path', str(work / 'swift-modules'),
        str(source_path), '-o', str(binary_path),
    ], check=True, timeout=60, capture_output=True, text=True)
    return binary_path


def read_launch_event(log_path, event):
    """Return the requested structured LaunchServices event, if it was written."""
    if not log_path.exists():
        return None
    for line in log_path.read_text(encoding='utf-8', errors='replace').splitlines():
        try:
            event_record = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event_record.get('event') == event:
            return event_record
    return None


def wait_for_launch_event(log_path, launcher, event, timeout=25):
    """Wait briefly for a LaunchServices event while detecting helper failure."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        event_record = read_launch_event(log_path, event)
        if event_record is not None:
            return event_record
        if launcher.poll() is not None:
            output = log_path.read_text(encoding='utf-8', errors='replace') if log_path.exists() else ''
            raise SmokeError(f'LaunchServices helper exited {launcher.returncode} before {event}: {output}')
        time.sleep(0.1)
    raise SmokeError(f'LaunchServices helper did not report {event} within {timeout}s')


def verify_candidate_journal(path):
    """Require exactly the mock chat/image exchange and its single image fetch."""
    lines = path.read_text(encoding='utf-8').splitlines()
    requests = [line for line in lines if line.startswith(('POST\t', 'GET\t', 'PUT\t', 'DELETE\t'))]
    expected = [
        'POST\t/v1/chat/completions\t200',
        'POST\t/v1/images/generations\t200',
        'GET\t/assets/img-NEXT.png\t200',
    ]
    writes = [line for line in lines if line.startswith('SSE_BODY_SENT\t')]
    if sorted(requests) != sorted(expected) or len(writes) != 1 or len(lines) != 4:
        raise SmokeError(f'candidate mock journal did not match the exact three-request contract: {lines}')
    return {'request_lines': requests, 'sse_body_writes': len(writes), 'all_lines': lines}


def process_state(pid):
    """Return the process state string, or an empty string after the PID exits."""
    result = subprocess.run(['ps', '-p', str(pid), '-o', 'stat='], capture_output=True, text=True, check=False)
    return result.stdout.strip()


def port_is_freed(port):
    """Confirm the mock's loopback TCP port refuses new connections after teardown."""
    probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    probe.settimeout(1)
    try:
        result = probe.connect_ex(('127.0.0.1', port))
    finally:
        probe.close()
    return result == errno.ECONNREFUSED, result


def exercise_candidate(work, folder, support, home, driver, launcher_binary, record):
    """Run one mock chat/image flow in the candidate opened by LaunchServices."""
    journal = folder / 'mock.log'
    mock_stdout = folder / 'mock.stdout'
    launcher_log = folder / 'launchservices.log'
    app_pid = None
    launcher = None
    launcher_stream = None
    mock = None
    port = None
    quit_attempted = False
    record['teardown'] = {
        'app_stopped': False, 'launcher_stopped': False, 'mock_stopped': False,
        'temporary_home_removed': False, 'port_freed': False,
    }
    try:
        with owned_process(
            [sys.executable, str(MOCK), '--port', '0', '--log-file', str(journal)],
            mock_stdout,
        ) as mock:
                port = mock_port(mock, mock_stdout)
                record['mock'] = {
                    'bind_host': '127.0.0.1', 'port': port,
                    'base_url': f'http://127.0.0.1:{port}/v1',
                    'journal_path': journal.relative_to(ROOT).as_posix(),
                }
                config_path = support / 'config.json'
                support.mkdir(mode=0o700, parents=True)
                settings_data = fixture(port)
                settings = json.loads(settings_data)
                if settings['providers'][0]['baseURL'] != record['mock']['base_url']:
                    raise SmokeError('Synthetic provider settings did not resolve to the loopback mock.')
                if settings['imageProvider']['baseURL'] != record['mock']['base_url']:
                    raise SmokeError('Synthetic image settings did not resolve to the loopback mock.')
                config_path.write_bytes(settings_data)
                record['host_prerequisites']['synthetic_settings_fixture'] = True
                crash_roots = {
                    'temporary_home': home / 'Library/Logs/DiagnosticReports',
                    'console_home': Path.home() / 'Library/Logs/DiagnosticReports',
                }
                crash_baseline = {
                    label: {
                        item.name: (item.stat().st_mtime_ns, item.stat().st_size)
                        for item in root.glob('*')
                        if item.is_file() and item.name.startswith(('ForgetfulChatApp', 'ForgetfulChat'))
                    } if root.exists() else {}
                    for label, root in crash_roots.items()
                }
                launch_hash = sha(CANDIDATE_BINARY)
                if launch_hash != CANDIDATE_SHA256 or launch_hash != record['candidate_sha256']['actual']:
                    raise SmokeError(f'Pinned candidate SHA-256 changed before LaunchServices: {launch_hash}')
                record['candidate_sha256']['immediately_before_launch'] = launch_hash
                launcher_stream = launcher_log.open('w', encoding='utf-8')
                launcher = subprocess.Popen(
                    [str(launcher_binary), str(CANDIDATE_BUNDLE), str(home)],
                    stdout=launcher_stream, stderr=subprocess.STDOUT, text=True,
                )
                launch = wait_for_launch_event(launcher_log, launcher, 'LAUNCHSERVICES')
                app_pid = int(launch['pid'])
                if app_pid <= 0 or not launch.get('bundle_path_matches'):
                    raise SmokeError(f'LaunchServices did not open the pinned candidate bundle: {launch}')
                if launch.get('bundle_id') != record['bundle_id']:
                    raise SmokeError(f'LaunchServices bundle identifier mismatch: {launch}')
                launch_seen_at = time.monotonic()
                record['app'] = {
                    'pid': app_pid,
                    'bundle_path': 'release/0.1.0-dev.20261112/ForgetfulChat.app',
                    'bundle_id': launch['bundle_id'],
                    'bundle_path_matches': launch['bundle_path_matches'],
                }

                tree_path = work / 'window.ax.txt'
                window_result = subprocess.run(
                    [str(driver), 'dump', str(app_pid), str(tree_path)],
                    capture_output=True, text=True, timeout=20, check=False,
                )
                node_match = re.search(r'AX_DUMP .* nodes=(\d+)', window_result.stdout)
                if window_result.returncode != 0 or not tree_path.is_file() or node_match is None:
                    raise SmokeError(
                        f'candidate window discovery failed (exit={window_result.returncode}): '
                        f'{window_result.stdout}{window_result.stderr}'
                    )
                record['window'] = {
                    'observed': True, 'accessibility_nodes': int(node_match.group(1)),
                    'observation': 'privacy-driver dump of the first app window',
                }

                driver_result = subprocess.run(
                    [str(driver), 'smoke', str(app_pid), str(folder.relative_to(ROOT))],
                    capture_output=True, timeout=100, check=False,
                )
                driver_stdout = driver_result.stdout.decode('utf-8')
                driver_stderr = driver_result.stderr.decode('utf-8')
                (folder / 'driver.log').write_bytes(driver_result.stdout)
                if driver_stderr:
                    (folder / 'driver.stderr').write_bytes(driver_result.stderr)
                record['observed_stdout'] = {'gui_driver': driver_stdout}
                if driver_result.returncode != 0:
                    raise SmokeError(
                        f'candidate GUI driver exited {driver_result.returncode}: '
                        f'{driver_stdout}{driver_stderr}'
                    )
                record['mock']['journal'] = verify_candidate_journal(journal)

                while time.monotonic() - launch_seen_at < 5.2:
                    if launcher.poll() is not None or not process_state(app_pid) or process_state(app_pid).startswith('Z'):
                        raise SmokeError('candidate process exited before the required five-second alive interval')
                    time.sleep(0.1)
                alive_at_quit = time.monotonic() - launch_seen_at
                state_at_quit = process_state(app_pid)
                if not state_at_quit or state_at_quit.startswith('Z'):
                    raise SmokeError('candidate process was not alive after the five-second minimum')
                record['launchservices_alive'] = {
                    'minimum_seconds': 5.0, 'observed_seconds_before_quit': round(alive_at_quit, 2),
                    'alive_at_quit': True, 'process_state': state_at_quit,
                }

                quit_attempted = True
                quit_result = subprocess.run(
                    [str(driver), str(app_pid), 'quit', 'PRIVACY_CANARY_QUIT'],
                    capture_output=True, text=True, timeout=15, check=False,
                )
                record['observed_stdout']['quit_driver'] = quit_result.stdout
                if quit_result.returncode != 0:
                    raise SmokeError(
                        f'candidate quit driver exited {quit_result.returncode}: '
                        f'{quit_result.stdout}{quit_result.stderr}'
                    )
                launcher.wait(timeout=25)
                if launcher.returncode != 0:
                    raise SmokeError(f'LaunchServices termination observer exited {launcher.returncode}')
                termination = read_launch_event(launcher_log, 'TERMINATED')
                if termination is None or int(termination.get('pid', -1)) != app_pid:
                    raise SmokeError('LaunchServices did not confirm termination of the candidate PID')
                time.sleep(1.0)
                crash_reports = []
                for label, reports_dir in crash_roots.items():
                    if not reports_dir.exists():
                        continue
                    for item in reports_dir.glob('*'):
                        if not item.is_file() or not item.name.startswith(('ForgetfulChatApp', 'ForgetfulChat')):
                            continue
                        signature = (item.stat().st_mtime_ns, item.stat().st_size)
                        if crash_baseline[label].get(item.name) != signature:
                            crash_reports.append({'location': label, 'name': item.name})
                record['clean_exit_no_crash'] = {
                    'quit_action': 'Cmd+Q via privacy-driver',
                    'terminated_pid': int(termination['pid']),
                    'terminated_pid_matches_app': int(termination['pid']) == app_pid,
                    'process_terminated': True,
                    'launchservices_observed_elapsed_seconds': round(float(termination['elapsed_seconds']), 2),
                    'launcher_exit_code': launcher.returncode,
                    'crash_report_count': len(crash_reports),
                    'crash_reports': crash_reports,
                    'process_exit_status_available': False,
                    'process_exit_status_note': 'LaunchServices owns the process; no wait status is exposed by NSRunningApplication.',
                }
                if crash_reports:
                    raise SmokeError(f'candidate crash reports were written: {crash_reports}')
                record['observed_stdout']['launchservices'] = launcher_log.read_text(encoding='utf-8')
                record['observed_stdout']['mock_server'] = mock_stdout.read_text(encoding='utf-8')
    finally:
        if launcher is not None and launcher.poll() is None:
            if app_pid is not None and not quit_attempted:
                subprocess.run(
                    [str(driver), str(app_pid), 'quit', 'PRIVACY_CANARY_QUIT'],
                    capture_output=True, timeout=10, check=False,
                )
            if app_pid is not None:
                for signal_number in (signal.SIGTERM, signal.SIGKILL):
                    if not process_state(app_pid):
                        break
                    try:
                        os.kill(app_pid, signal_number)
                    except ProcessLookupError:
                        break
                    time.sleep(0.3)
            try:
                launcher.wait(timeout=5)
            except subprocess.TimeoutExpired:
                launcher.terminate()
                launcher.wait(timeout=5)
        if launcher_stream is not None:
            launcher_stream.close()
        app_state_after_cleanup = process_state(app_pid) if app_pid is not None else ''
        record['teardown']['app_stopped'] = app_pid is None or not app_state_after_cleanup or app_state_after_cleanup.startswith('Z')
        record['teardown']['app_process_state'] = app_state_after_cleanup or 'absent'
        record['teardown']['launcher_stopped'] = launcher is None or launcher.poll() is not None
        record['teardown']['mock_stopped'] = mock is None or mock.poll() is not None
        if mock is not None:
            record['teardown']['mock_exit_code'] = mock.returncode
        if port is not None:
            port_freed, probe_result = port_is_freed(port)
            record['teardown']['port_freed'] = port_freed
            record['teardown']['port_refusal_proven'] = port_freed and probe_result == errno.ECONNREFUSED
            record['teardown']['port_probe_errno'] = probe_result
        if launcher_log.exists():
            record.setdefault('observed_stdout', {})['launchservices'] = launcher_log.read_text(
                encoding='utf-8', errors='replace'
            )
        if mock_stdout.exists():
            record.setdefault('observed_stdout', {})['mock_server'] = mock_stdout.read_text(
                encoding='utf-8', errors='replace'
            )



def exercise(work, folder, support, app_env, driver, source, record):
    """Seed synthetic settings under the temporary home and exercise the release executable."""
    binary = bundle_binary(work, source)
    record['signed_binary_sha256'] = sha(binary)
    journal = folder/'mock.log'
    journal.touch()
    mock_out = work/'mock.out'
    with owned_process([sys.executable, str(MOCK), '--port', '0', '--log-file', str(journal)], mock_out) as mock:
        port = mock_port(mock, mock_out)
        data = fixture(port)
        support.mkdir(mode=0o700, parents=True)
        config = support/'config.json'
        try:
            with config.open('xb') as stream:
                stream.write(data)
            app_out = work/'app.out'
            try:
                with owned_process([str(binary)], app_out, env=app_env) as app:
                    record['app_pid'] = app.pid
                    with (folder/'driver.log').open('wb') as output:
                        subprocess.run([str(driver), 'smoke', str(app.pid),
                                        str(folder.relative_to(ROOT))], stdout=output,
                                       stderr=subprocess.STDOUT, check=True, timeout=100)
            finally:
                if source == TRACE_BINARY and app_out.exists():
                    # Retain only bounded, metadata-only diagnostic lines.
                    with app_out.open('rb') as lines, (folder/'chat-trace.log').open('wb') as trace:
                        for _ in range(4096):
                            line = lines.readline(256)
                            if not line:
                                break
                            if re.fullmatch(rb'FC_SMOKE [0-9]+ (?:chat|transport)\.[a-z]+ [0-9]+\n', line):
                                trace.write(line)
            record['requests'] = verify_journal(journal)
        finally:
            if config.is_symlink() or (config.exists() and (not config.is_file() or config.read_bytes() != data)):
                raise SmokeError('The synthetic test settings changed unexpectedly.')
            config.unlink(missing_ok=True)
            support.rmdir()


def stop_requested(_signal, _frame):
    """Let TERM unwind owned processes and synthetic settings through the cleanup blocks."""
    raise SmokeError('Run interrupted; stopped owned processes and collected evidence.')


def main():
    """Preflight one GUI attempt, then save its bounded result in the selected mode."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--trace-chat', action='store_true', help='Use the separate synthetic diagnostic build')
    parser.add_argument('--candidate', action='store_true', help='Exercise the pinned release bundle through LaunchServices')
    parser.add_argument('--retry-change', choices=('gui-permission', 'desktop-focus', 'launch-environment'),
                        help='Named environment change for the single allowed replay')
    args = parser.parse_args()
    if args.candidate and (args.trace_chat or args.retry_change):
        parser.error('--candidate cannot be combined with --trace-chat or --retry-change')
    source = CANDIDATE_BINARY if args.candidate else (TRACE_BINARY if args.trace_chat else BINARY)
    os.umask(0o077)
    signal.signal(signal.SIGTERM, stop_requested)
    try:
        require_console()
        candidate_hash = None
        candidate_bundle_id = None
        if args.candidate:
            if not CANDIDATE_BUNDLE.is_dir() or not CANDIDATE_BINARY.is_file():
                raise SmokeError('The pinned candidate bundle or executable is missing.')
            candidate_hash = sha(CANDIDATE_BINARY)
            if candidate_hash != CANDIDATE_SHA256:
                raise SmokeError(f'Pinned candidate SHA-256 mismatch: {candidate_hash}')
            try:
                candidate_bundle_id = plistlib.loads(
                    (CANDIDATE_BUNDLE/'Contents/Info.plist').read_bytes()
                ).get('CFBundleIdentifier')
            except (OSError, plistlib.InvalidFileException) as exc:
                raise SmokeError('The pinned candidate bundle has no readable Info.plist.') from exc
            if candidate_bundle_id != 'com.sergeyfm.ForgetfulChat':
                raise SmokeError('The pinned candidate bundle identifier did not match the app contract.')
        lock_path = Path(tempfile.gettempdir())/'forgetfulchat-gui-smoke.lock'
        with lock_path.open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            temp_context = tempfile.TemporaryDirectory(prefix='forgetfulchat-smoke-')
            with temp_context as temp:
                work = Path(temp)
                driver = work/'privacy-driver'
                home = (work/'home').resolve()
                home.mkdir(mode=0o700)
                support = home/'Library/Application Support/ForgetfulChat'
                app_env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home))
                if args.trace_chat:
                    app_env['FORGETFULCHAT_SMOKE_TRACE'] = '1'
                if not args.candidate and not source.is_file():
                    build = ('sh scripts/build.sh -c release --scratch-path .build/smoke-trace -Xswiftc -DFORGETFULCHAT_SMOKE_TRACE'
                             if args.trace_chat else 'sh scripts/build.sh -c release')
                    raise SmokeError(f'Build the selected executable first with {build}.')
                sdk = subprocess.check_output([sys.executable, str(ROOT/'scripts/select_sdk.py')],
                                              text=True, timeout=10).strip()
                swift_version = subprocess.check_output(['swift', '--version'], text=True, timeout=10).splitlines()[0]
                module_cache = ROOT/'.build/gui-driver-modules'
                module_cache.mkdir(parents=True, exist_ok=True)
                subprocess.run(['swiftc', '-sdk', sdk, '-module-cache-path', str(module_cache),
                                str(DRIVER), '-o', str(driver)], check=True, capture_output=True, timeout=45)
                probe = subprocess.run([str(driver), 'support-path'], env=app_env, timeout=5,
                                       check=True, capture_output=True, text=True)
                if Path(probe.stdout.strip()).resolve() != support.parent:
                    raise SmokeError('Foundation did not use the temporary Application Support path.')
                preflight = subprocess.run([str(driver), 'preflight'], timeout=5,
                                           capture_output=True, text=True)
                if preflight.returncode != 0:
                    sys.stdout.write(preflight.stdout)
                    sys.stderr.write(preflight.stderr)
                    raise SmokeError('GUI input preflight failed. No test attempt was started.')
                sys.stdout.write(preflight.stdout)
                if args.candidate:
                    launcher_binary = compile_candidate_launcher(work, sdk)
                    folder = EVIDENCE/'20261112-candidate-smoke'
                    if folder.exists():
                        raise SmokeError('The fixed candidate evidence folder already exists; refusing to overwrite or repeat the attempt.')
                    folder.mkdir(parents=True)
                    fingerprint_material = ''.join(
                        sha(path) for path in (CANDIDATE_BINARY, DRIVER, MOCK, FIXTURE, Path(__file__))
                    ) + LAUNCHER_SOURCE
                    fingerprint = hashlib.sha256(fingerprint_material.encode()).hexdigest()
                    try:
                        reserve_attempt(folder, fingerprint, None)
                    except (SmokeError, OSError, ValueError):
                        folder.rmdir()
                        raise
                    started = datetime.now(timezone.utc).isoformat()
                    record = {
                        'scope': 'candidate-bound-mock-gui-smoke-only',
                        'started_utc': started,
                        'status': 'failed',
                        'requirement_ids': ['UI-01', 'REL-01'],
                        'candidate_sha256': {
                            'path': 'release/0.1.0-dev.20261112/ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp',
                            'expected': CANDIDATE_SHA256,
                            'actual': candidate_hash,
                            'verified_before_launch': True,
                        },
                        'bundle_id': candidate_bundle_id,
                        'gui_preflight_stdout': preflight.stdout,
                        'host_prerequisites': {
                            'active_console_session': 'invoking user matched /dev/console',
                            'macos_version': platform.mac_ver()[0],
                            'architecture': platform.machine(),
                            'swift_version': swift_version,
                            'sdk_version': sdk,
                            'temporary_app_home': True,
                            'synthetic_settings_fixture': True,
                            'exclusive_gui_lock': 'held',
                            'live_inference': False,
                            'expected_mock_requests': {
                                'chat_post': 1, 'image_post': 1, 'image_asset_get': 1,
                                'sse_body_write': 1,
                            },
                        },
                        'check_ids': {},
                    }
                    started_at = time.monotonic()
                    try:
                        exercise_candidate(work, folder, support, home, driver, launcher_binary, record)
                        record['status'] = 'passed'
                    except SmokeError as exc:
                        record['failure'] = str(exc)
                    except subprocess.TimeoutExpired:
                        record['failure'] = 'A bounded candidate GUI or LaunchServices subprocess expired.'
                    except (OSError, ValueError, KeyError, subprocess.CalledProcessError):
                        record['failure'] = 'Candidate setup, GUI, LaunchServices, or teardown failed; see retained stage logs.'
                    finally:
                        record['elapsed_seconds'] = round(time.monotonic() - started_at, 2)
                        temp_context.cleanup()
                        if 'teardown' in record:
                            record['teardown']['temporary_home_removed'] = not home.exists()
                        (folder/'evidence.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
                    print(f"Candidate GUI smoke {record['status']}. Evidence {folder.relative_to(ROOT)}/evidence.json")
                    return 0 if record['status'] == 'passed' else 1
                stamp = datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S-%f')
                folder = EVIDENCE/stamp
                folder.mkdir(parents=True)
                fingerprint = hashlib.sha256(''.join(sha(p) for p in (source, DRIVER, MOCK, FIXTURE, Path(__file__))).encode()).hexdigest()
                try:
                    reserve_attempt(folder, fingerprint, args.retry_change)
                except (SmokeError, OSError, ValueError):
                    folder.rmdir()
                    raise
                record = {'scope': 'diagnostic-gui-smoke-only' if args.trace_chat else 'mock-gui-smoke-only',
                          'started_utc': stamp, 'binary_sha256': sha(source), 'status': 'failed'}
                if not args.trace_chat:
                    record['release_sha256'] = record['binary_sha256']
                start = time.monotonic()
                try:
                    exercise(work, folder, support, app_env, driver, source, record)
                    record['status'] = 'passed'
                except SmokeError as exc:
                    record['failure'] = str(exc)
                except subprocess.TimeoutExpired:
                    record['failure'] = 'A bounded subprocess expired. See the last stage in driver.log.'
                except (OSError, subprocess.CalledProcessError):
                    record['failure'] = 'A setup, GUI, or cleanup command failed. See the last stage in driver.log.'
                finally:
                    record['elapsed_seconds'] = round(time.monotonic() - start, 2)
                    (folder/'evidence.json').write_text(json.dumps(record, indent=2) + '\n')
                print(f"GUI smoke {record['status']}. Evidence {folder.relative_to(ROOT)}/evidence.json")
                return 0 if record['status'] == 'passed' else 1
    except SmokeError as exc:
        print(f'GUI smoke preflight: {exc}', file=sys.stderr)
    except (OSError, ValueError, subprocess.SubprocessError):
        print('GUI smoke preflight could not prepare the build, driver, or exclusive test lease.', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
