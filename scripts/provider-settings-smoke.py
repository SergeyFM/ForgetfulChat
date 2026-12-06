#!/usr/bin/env python3
"""Exercise native-switch theme persistence and curated model discovery against a GET-only synthetic server.

Reuses the existing console-account, LaunchServices and bounded Accessibility
harness. No private settings, inference endpoint, clipboard or microphone is used.
"""
import argparse
import copy
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('settings_audio_harness', ROOT / 'scripts/audio-smoke.py')
harness = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = harness
spec.loader.exec_module(harness)

NATIVE = r'''
    /// Checks the native appearance switch, fetched membership and per-model editor without saving provider changes.
    private static func checkProviderSettings(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        /// Finds one named button with a bounded wait.
        func button(_ name: String) throws -> AXUIElement {
            guard let element = waitForElement(in: app, seconds: 5, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXButtonRole &&
                (title($0) == name || stringAttribute($0, kAXDescriptionAttribute) == name)
            }) else { throw DriverFailure.action("missing-" + name) }
            return element
        }
        guard let theme = waitForElement(in: app, seconds: 5, predicate: { identifier($0) == "appearance-toggle" }) else {
            throw DriverFailure.action("theme-switch")
        }
        try press(theme, stage: "theme-dark")
        guard waitForPredicate(in: app, seconds: 5, predicate: {
            guard let control = findElement(in: app, identifier: "appearance-toggle") else { return false }
            return (copyAttribute(control, kAXValueAttribute) as? NSNumber)?.boolValue == true
        }) else { throw DriverFailure.action("dark-switch-state") }
        guard let settings = findElement(in: app, identifier: "sidebar-settings") else { throw DriverFailure.settingsList }
        try press(settings, stage: "open-settings")
        guard waitForElement(in: app, seconds: 5, predicate: { identifier($0) == "settings-provider-list" }) != nil else {
            throw DriverFailure.settingsList
        }
        guard waitForPredicate(in: app, seconds: 5, predicate: {
            guard let control = findElement(in: app, identifier: "appearance-toggle") else { return false }
            return (copyAttribute(control, kAXValueAttribute) as? NSNumber)?.boolValue == true
        }) else { throw DriverFailure.action("dark-switch-state") }
        guard findElement(in: app, predicate: {
            title($0) == "Test Connection" || title($0) == "Preview Test Request" || title($0) == "Connection Test"
        }) == nil else { throw DriverFailure.action("connection-test-still-visible") }
        /// Opens a named row and proves the matching editor endpoint is displayed without making a request.
        func chooseProvider(_ id: String, endpointFragment: String) throws {
            guard let row = waitForElement(in: app, seconds: 5, predicate: { identifier($0) == id }) else {
                throw DriverFailure.action("provider-row-missing")
            }
            try press(row, stage: "choose-provider")
            guard waitForElement(in: app, seconds: 5, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole &&
                stringAttribute($0, kAXDescriptionAttribute) == "Base URL" &&
                (stringAttribute($0, kAXValueAttribute)?.contains(endpointFragment) == true)
            }) != nil else { throw DriverFailure.action("wrong-provider-editor") }
        }
        try chooseProvider("settings-provider-11111111-2222-4333-8444-555555555555", endpointFragment: "second-chat.example.test")
        try chooseProvider("settings-image-provider-A0EFC130-263C-4B88-A4A6-C9E1163E31C2", endpointFragment: "127.0.0.1:8899")
        try chooseProvider("settings-image-provider-22222222-3333-4444-8555-666666666666", endpointFragment: "second-image.example.test")
        try chooseProvider("settings-audio-provider-33333333-4444-4555-8666-777777777777", endpointFragment: "tts.example.test")
        try chooseProvider("settings-audio-provider-44444444-5555-4666-8777-888888888888", endpointFragment: "stt.example.test")
        try chooseProvider("settings-provider-A71AA87A-8084-49FA-8B37-40CA815DB511", endpointFragment: "127.0.0.1")
        try press(try button("Fetch Models"), stage: "fetch-models")
        try press(try button("Add available"), stage: "add-available")
        try press(try button("Remove chosen"), stage: "remove-chosen-catalog")
        try press(try button("Add chosen"), stage: "restore-chosen-catalog")
        try press(try button("Done"), stage: "close-catalog")
        try press(try button("Settings for available"), stage: "model-settings")
        guard waitForElement(in: app, seconds: 5, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole &&
            stringAttribute($0, kAXDescriptionAttribute) == "Temperature (default 1)"
        }) != nil else { throw DriverFailure.action("model-temperature") }
        guard waitForElement(in: app, seconds: 5, predicate: {
            identifier($0) == "model-reported-metadata" &&
            (stringAttribute($0, kAXValueAttribute)?.contains("deliberate") == true || title($0)?.contains("deliberate") == true)
        }) != nil else { throw DriverFailure.action("reported-thinking-not-imported") }
        try press(try button("Use Reported Sampling Defaults"), stage: "apply-reported-defaults")
        guard waitForElement(in: app, seconds: 5, predicate: {
            stringAttribute($0, kAXDescriptionAttribute) == "Temperature (default 1)" &&
            stringAttribute($0, kAXValueAttribute) == "0.7"
        }) != nil else { throw DriverFailure.action("reported-temperature-not-applied") }
        try press(try button("Done"), stage: "close-model-settings")
        try press(try button("Remove available"), stage: "remove-model-row")
        try press(try button("Cancel"), stage: "cancel-settings")
        guard waitForPredicate(in: app, seconds: 5, predicate: {
            guard let control = findElement(in: app, identifier: "appearance-toggle") else { return false }
            return (copyAttribute(control, kAXValueAttribute) as? NSNumber)?.boolValue == true
        }) else { throw DriverFailure.action("dark-switch-state") }
        guard let newChat = findElement(in: app, identifier: "sidebar-new-chat") else { throw DriverFailure.action("new-chat") }
        try press(newChat, stage: "new-unsent-chat")
        guard waitForElement(in: app, seconds: 5, predicate: { identifier($0) == "chat-export-button" }) != nil,
              let chatSwitch = findElement(in: app, identifier: "appearance-toggle"),
              let footer = findElement(in: app, identifier: "sidebar-settings"),
              let footerRaw = copyAttribute(footer, kAXPositionAttribute),
              let switchRaw = copyAttribute(chatSwitch, kAXPositionAttribute),
              CFGetTypeID(footerRaw) == AXValueGetTypeID(), CFGetTypeID(switchRaw) == AXValueGetTypeID() else {
            throw DriverFailure.action("chat-switch-position")
        }
        var footerPoint = CGPoint.zero
        var switchPoint = CGPoint.zero
        guard AXValueGetValue(footerRaw as! AXValue, .cgPoint, &footerPoint),
              AXValueGetValue(switchRaw as! AXValue, .cgPoint, &switchPoint),
              switchPoint.x > footerPoint.x, abs(switchPoint.y - footerPoint.y) < 10 else {
            throw DriverFailure.action("switch-not-next-to-settings")
        }
        emit(["event": "PROVIDER_SETTINGS_UI", "theme_visible_in_welcome_settings_and_chat": true,
              "all_six_provider_rows_open_correct_editor": true,
              "switch_stays_beside_settings": true, "connection_test_absent": true,
              "theme_saved_independently": true, "catalog_add_remove": true,
              "reported_thinking_imported": true, "reported_sampling_defaults_applied": true,
              "model_settings_opened": true, "model_remove_icon": true, "cancel_pressed": true])
    }
'''


class CatalogHandler(BaseHTTPRequestHandler):
    """Serve deterministic discovery only; record and reject any inference attempt."""
    requests = []

    def do_GET(self):
        """Return two model IDs for the configured list path."""
        self.requests.append({'method': 'GET', 'path': self.path})
        body = json.dumps({"data": [{"id": "chosen"}, {"id": "available", "context_length": 32768,
            "max_output_tokens": 2048, "thinking": {"format": "reasoningEffort", "levels": ["off", "deliberate"], "defaultLevel": "deliberate"},
            "default_parameters": {"temperature": 0.7, "top_p": 0.9}, "supported_parameters": ["temperature", "top_p", "reasoning_effort"]}]}).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        """Reject and record unexpected generation without processing its body."""
        self.requests.append({'method': 'POST', 'path': self.path})
        self.send_error(405)

    def log_message(self, *_):
        """Suppress request logging, keeping only the explicit metadata journal."""


def main():
    """Launch the exact supplied bundle with a disposable home and verify only the theme reaches disk."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app-bundle', type=Path, required=True)
    args = parser.parse_args()
    bundle = args.app_bundle.resolve(strict=True)
    harness.require_console_account()
    harness.require_no_existing_app(os.getuid())
    with tempfile.TemporaryDirectory(prefix='forgetfulchat-provider-settings-') as temporary:
        work = Path(temporary)
        source = (ROOT / 'scripts/audio-smoke-driver.swift').read_text()
        source = source.replace('try addCopyAndCancelAudioDraft(pid: pid)', 'try checkProviderSettings(pid: pid)')
        source = source.replace('    /// Invokes the owned app\'s Quit', NATIVE + '\n    /// Invokes the owned app\'s Quit')
        native = work / 'settings-driver.swift'
        native.write_text(source)
        harness.DRIVER_SOURCE = native
        driver = harness.compile_driver(work)
        preflight = harness.driver_json(driver, 'preflight')
        assert preflight['accessibility'], preflight
        home = work / 'home'
        support = home / 'Library/Application Support/ForgetfulChat'
        support.mkdir(parents=True, mode=0o700)
        server = ThreadingHTTPServer(('127.0.0.1', 0), CatalogHandler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        settings = json.loads((ROOT / 'scripts/fixtures/privacy-check-settings.json').read_text())
        settings['providers'][0]['baseURL'] = f'http://127.0.0.1:{server.server_port}/v1'
        settings['providers'][0]['models'] = [{'id': 'chosen', 'name': 'chosen', 'chat': 'supported', 'vision': 'unsupported', 'imageGeneration': 'unsupported', 'isManual': True}]
        settings['providers'][0]['selectedModelID'] = 'chosen'
        second_chat = copy.deepcopy(settings['providers'][0])
        second_chat.update(id='11111111-2222-4333-8444-555555555555', name='Second synthetic chat',
                           baseURL='https://second-chat.example.test/v1')
        settings['providers'].append(second_chat)
        second_image = copy.deepcopy(settings['imageProvider'])
        second_image.update(id='22222222-3333-4444-8555-666666666666', name='Second synthetic image',
                            baseURL='https://second-image.example.test/v1')
        settings['additionalImageProviders'] = [second_image]
        # The public example supplies the complete speech schema; all identities and endpoints are synthetic.
        examples = json.loads((ROOT / 'docs/settings.example.json').read_text())['audioProviders']
        settings['audioProviders'] = []
        for kind, uid in [('tts', '33333333-4444-4555-8666-777777777777'), ('stt', '44444444-5555-4666-8777-888888888888')]:
            audio = copy.deepcopy(next(profile for profile in examples if profile['kind'] == kind))
            audio.update(id=uid, name='Synthetic ' + kind, baseURL='https://' + kind + '.example.test/v1')
            settings['audioProviders'].append(audio)
            settings['defaultTTSProviderID' if kind == 'tts' else 'defaultSTTProviderID'] = uid

        settings['appearance']['colorScheme'] = 'light'
        settings['behavior']['quitConfirm'] = False
        config = support / 'config.json'
        config.write_text(json.dumps(settings))
        config.chmod(0o600)
        subprocess.run([str(bundle / 'Contents/MacOS/ForgetfulChatConfig'), 'validate', str(config)], check=True, stdout=subprocess.DEVNULL)
        # Compare canonical persisted values: loading the older fixture fills newer optional defaults.
        canonical = work / 'canonical-settings.json'
        subprocess.run([str(bundle / 'Contents/MacOS/ForgetfulChatConfig'), '--config-dir', str(support),
                        'export', str(canonical)], check=True, stdout=subprocess.DEVNULL)
        settings = json.loads(canonical.read_text())
        launcher = subprocess.Popen([str(driver), 'launch', str(bundle), str(home)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        pid = None
        try:
            launch = harness.read_launch_event(launcher, 'LAUNCH', 20)
            pid = launch['pid']
            assert launch['bundle_path_matches']
            native_result = subprocess.run([str(driver), 'settings', str(pid)], capture_output=True, text=True, timeout=55)
            if native_result.returncode:
                print(native_result.stdout, flush=True)
                print(json.dumps(harness.driver_json(driver, 'diagnose', str(pid))), flush=True)
                raise AssertionError('Native settings driver failed')
            result = json.loads(native_result.stdout.strip().splitlines()[-1])
            saved = json.loads(config.read_text())
            assert saved['appearance']['colorScheme'] == 'dark'
            expected = json.loads(json.dumps(settings))
            expected['appearance']['colorScheme'] = 'dark'
            assert saved == expected
            assert config.stat().st_mode & 0o777 == 0o600
            assert CatalogHandler.requests == [{'method': 'GET', 'path': '/v1/models'}]
            harness.driver_json(driver, 'quit', str(pid))
            stdout, stderr = launcher.communicate(timeout=20)
            assert launcher.returncode == 0, stderr
            print(json.dumps({'build': __import__('plistlib').loads((bundle / 'Contents/Info.plist').read_bytes())['FCBuildLabel'],
                              'launch': launch, 'ui': result, 'requests': CatalogHandler.requests,
                              'theme_on_disk': 'dark', 'provider_settings_unchanged': True,
                              'config_mode': '0600', 'normal_quit': True,
                              'home_files': sorted(str(p.relative_to(home)) for p in home.rglob('*') if p.is_file())}, indent=2))
        finally:
            if pid and harness.process_is_alive(pid):
                subprocess.run([str(driver), 'quit', str(pid)], capture_output=True, timeout=15)
            if launcher.poll() is None:
                launcher.terminate()
                launcher.wait(timeout=10)
            server.shutdown()
            server.server_close()
            thread.join(timeout=3)


if __name__ == '__main__':
    main()
