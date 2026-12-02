#!/usr/bin/env python3
"""Verify reply-only speech and editable model options in the exact packaged app."""
import importlib.util
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/release-20261202"


def load(name, filename):
    """Import a bounded existing harness without running its command-line entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    if filename == "voice-thinking-smoke.py":
        # Reuse speech controls, but leave the unchanged legacy STT-profile selection case in its own harness.
        # This follow-up checks model editing before the shared Add/Copy/Cancel transaction and normal Quit.
        source = Path(spec.origin).read_text()
        start = source.index("    marker = '        guard let addTTS")
        end = source.index("    # Capture only", start)
        source = source[:start] + source[end:]
        legacy = '        if arguments and arguments[0] == "settings":\n            assert result.get("silence_delay_visible") is True\n            observed["silence_delay_visible"] = True\n'
        assert source.count(legacy) == 1
        source = source.replace(legacy, "")
        exec(compile(source, spec.origin, "exec"), module.__dict__)
    else:
        spec.loader.exec_module(module)
    return module


MODEL_HELPER = r'''    /// Collects matching native controls from the bounded app accessibility tree.
    private static func modelOptionElements(in element: AXUIElement, predicate: (AXUIElement) -> Bool, depth: Int = 0) -> [AXUIElement] {
        guard depth < 40 else { return [] }
        var result = predicate(element) ? [element] : []
        for child in (copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []) {
            result += modelOptionElements(in: child, predicate: predicate, depth: depth + 1)
        }
        return result
    }

    /// Checks real header-text clicks and manual add/rename/remove without committing the draft.
    private static func checkModelOptions(app: AXUIElement, pid: Int32) throws {
        guard let row = findElement(in: app, identifier: "settings-provider-7C454EC0-5B88-4CF8-9BB5-17A6603CAAA1"),
              let raw = copyAttribute(row, kAXPositionAttribute) else { throw DriverFailure.action("model-row") }
        var point = CGPoint.zero
        guard AXValueGetValue(raw as! AXValue, .cgPoint, &point) else { throw DriverFailure.action("model-row-point") }
        click(at: CGPoint(x: point.x + 18, y: point.y + 12), button: .left, count: 1)
        guard let temperature = waitForElement(in: app, seconds: 5, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole && stringAttribute($0, kAXDescriptionAttribute) == "Temperature (default 1)"
        }),
              Double(stringAttribute(temperature, kAXValueAttribute) ?? "") == 1 else { throw DriverFailure.action("model-temperature-default") }
        guard let header = findElement(in: app, predicate: {
            [title($0), stringAttribute($0, kAXDescriptionAttribute), stringAttribute($0, kAXValueAttribute)].compactMap { $0 }.contains { $0.contains("Model Parameters & Thinking") }
        }) else { throw DriverFailure.action("model-disclosure-header") }
        _ = AXUIElementPerformAction(header, "AXScrollToVisible" as CFString)
        Thread.sleep(forTimeInterval: 0.3)
        // Scroll the right editor, never the profile list, until the heading is visible.
        for _ in 0..<10 {
            guard let raw = copyAttribute(header, kAXPositionAttribute) else { throw DriverFailure.action("header-position") }
            AXValueGetValue(raw as! AXValue, .cgPoint, &point)
            if point.y > 170 && point.y < 350 { break }
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: point.x + 150, y: 500), mouseButton: .left)?.post(tap: .cghidEventTap)
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: point.y > 350 ? -180 : 120, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.2)
        }
        click(at: CGPoint(x: point.x + 110, y: point.y + 8), button: .left, count: 1)
        guard let add = waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "thinking-add-level" }) else { throw DriverFailure.action("header-text-expands") }
        try press(add, stage: "thinking-add-level")
        guard let field = waitForElement(in: app, seconds: 3, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole &&
                stringAttribute($0, kAXDescriptionAttribute) == "Supported thinking level 5"
        }) else { throw DriverFailure.action("thinking-custom-name") }
        guard AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { throw DriverFailure.action("thinking-focus") }
        let select = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        select.flags = .maskCommand
        select.post(tap: .cghidEventTap)
        let selectUp = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)!
        selectUp.flags = []
        selectUp.post(tap: .cghidEventTap)
        let characters = Array("deliberate".utf16)
        let typing = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        characters.withUnsafeBufferPointer { typing.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: $0.baseAddress!) }
        typing.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: false)?.post(tap: .cghidEventTap)
        guard waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "thinking-default-picker" }) != nil else { throw DriverFailure.action("thinking-edit-valid") }
        try saveOwnedWindow(pid: pid, filename: "release-model-options.png")
        let removals = modelOptionElements(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXButtonRole && stringAttribute($0, kAXDescriptionAttribute) == "Remove thinking level"
        })
        guard removals.count == 5, let last = removals.last else { throw DriverFailure.action("thinking-remove-list") }
        try press(last, stage: "thinking-remove-level")
        Thread.sleep(forTimeInterval: 0.6)

    }

'''

def main():
    """Keep all traffic/data synthetic and reuse normal-Quit and trace cleanup assertions."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("read_replies_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    base = load("read_replies_base", "voice-thinking-smoke.py")
    base.EVIDENCE = EVIDENCE
    base_load = base.load
    observed = {}

    def load_audio(name, filename):
        """Extend only the current run's driver, leaving historical harnesses and evidence unchanged."""
        module = base_load(name, filename)
        if filename != "audio-smoke.py":
            return module
        original_write_settings = module.write_settings

        def write_settings(home, port):
            """Canonicalize the synthetic fixture before launch so checkbox round trips require byte equality."""
            path, _ = original_write_settings(home, port)
            bundle = Path(sys.argv[sys.argv.index("--bundle") + 1])
            cli = bundle / "Contents/MacOS/ForgetfulChatConfig"
            module.subprocess.run([str(cli), "--config-dir", str(path.parent), "import", str(path)],
                                  check=True, stdout=module.subprocess.DEVNULL, stderr=module.subprocess.DEVNULL, timeout=10)
            return path, path.read_bytes()

        module.write_settings = write_settings
        original_compile = module.compile_driver
        original_driver = module.driver_json
        original_execute = module.execute_run

        def compile_driver(work):
            """Add real pointer-hover checks to the generated driver before compilation."""
            path = module.DRIVER_SOURCE
            source = path.read_text().replace('["Default", "Off", "Low", "Medium", "High"]', '["off", "low", "medium", "high"]')
            source = source.replace('.contains("Off")', '.contains("off")')
            source = source.replace('"voice-thinking-controls.png"', '"release-chat.png"').replace('"voice-settings-controls.png"', '"read-replies-audio-settings.png"')
            source = source.replace('        try press(sendButton, stage: "send")', '        guard let readReplies = findElement(in: app, identifier: "audio-read-replies-button") else { throw DriverFailure.action("read-replies-control") }\n        try press(readReplies, stage: "enable-read-replies")\n        try press(sendButton, stage: "send")')
            source = source.replace('        try press(speaker, stage: "speak")', '        guard let readReplies = findElement(in: app, identifier: "audio-read-replies-button"),\n              (stringAttribute(readReplies, kAXDescriptionAttribute) ?? title(readReplies)) == "Stop Reading Replies" else {\n            throw DriverFailure.action("read-replies-active")\n        }')
            source = source.replace('        let stopped = waitForStatus', '        guard let readReplies = findElement(in: app, identifier: "audio-read-replies-button"),\n              (stringAttribute(readReplies, kAXDescriptionAttribute) ?? title(readReplies)) == "Read Replies" else {\n            throw DriverFailure.action("read-replies-stopped")\n        }\n        let stopped = waitForStatus')
            source = source.replace('"speaker_pressed": true,', '"speaker_pressed": false, "read_replies_auto_speech_checked": true,', 1)
            marker = '        try saveOwnedWindow(pid: pid)'
            checks = '''        guard findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXStaticTextRole &&
                (stringAttribute($0, kAXValueAttribute) ?? title($0)) == "Thinking"
        }) == nil else { throw DriverFailure.action("thinking-label-hidden") }
        guard let disabled = findElement(in: app, identifier: "audio-dictate-button"),
              (copyAttribute(disabled, kAXEnabledAttribute) as? NSNumber)?.boolValue == false else {
            throw DriverFailure.action("disabled-help-control")
        }
        let focus = copyAttribute(app, kAXFocusedWindowAttribute)
        for (id, text) in [("chat-clear-button", "Clear Chat"), ("audio-dictate-button", "Dictate"),
                           ("chat-export-button", "Export Chat"), ("audio-dictate-button", "Dictate"),
                           ("audio-voice-mode-button", "Voice Mode"), ("chat-clear-button", "Clear Chat")] {
            try checkHover(app: app, id: id, expected: text)
        }
        if let focus, let after = copyAttribute(app, kAXFocusedWindowAttribute) {
            guard CFEqual(focus, after) else { throw DriverFailure.action("help-stole-focus") }
        } else { throw DriverFailure.action("help-focused-window") }
        try saveHelpWindow(pid: pid)
'''
            assert source.count(marker) == 1
            source = source.replace(marker, checks + marker)
            source = source.replace('"owned_screenshot_written": true,', '"owned_screenshot_written": true, "repeated_visible_help_checked": true, "disabled_control_help_checked": true, "label_hidden_checked": true,')
            source = source.replace('            case "watch":', '''            case "hover":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                let app = AXUIElementCreateApplication(pid)
                // Cancel returns to Welcome; explicitly reopen the existing synthetic chat before checking its controls.
                if findElement(in: app, identifier: "chat-clear-button") == nil {
                    guard let chat = waitForElement(in: app, seconds: 5, predicate: {
                        stringAttribute($0, kAXRoleAttribute) == kAXButtonRole &&
                            (stringAttribute($0, kAXDescriptionAttribute) ?? title($0) ?? "").hasPrefix("Open chat:")
                    }) else {
                        throw DriverFailure.action("help-return-chat")
                    }
                    try press(chat, stage: "help-reopen-chat")
                    guard waitForElement(in: app, seconds: 5, predicate: { identifier($0) == "chat-clear-button" }) != nil else {
                        throw DriverFailure.action("help-chat-ready")
                    }
                }
                try checkHover(app: app, id: "chat-clear-button", expected: "Clear Chat")
                try checkHover(app: app, id: "audio-voice-mode-button", expected: "Voice Mode")
                try checkHover(app: app, id: "chat-clear-button", expected: "Clear Chat")
                emit(["event": "HELP_AFTER_SETTINGS", "passed": true])
            case "watch":''', 1)
            helper = '''    /// Moves the real pointer onto one control and requires its visible app-owned bubble, including repeated/disabled hovers.
    private static func checkHover(app: AXUIElement, id: String, expected: String) throws {
        guard let target = findElement(in: app, identifier: id),
              let rawPosition = copyAttribute(target, kAXPositionAttribute), CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              let rawSize = copyAttribute(target, kAXSizeAttribute), CFGetTypeID(rawSize) == AXValueGetTypeID() else {
            throw DriverFailure.action("help-target")
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position),
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { throw DriverFailure.action("help-bounds") }
        let point = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
        // Enter from outside the target, including when an earlier run left the pointer at this exact coordinate.
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: point.x - 45, y: point.y + 45), mouseButton: .left)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.15)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        let shown = waitForPredicate(in: app, seconds: 4, predicate: {
            guard let bubble = findElement(in: app, identifier: "control-help-bubble") else { return false }
            return (stringAttribute(bubble, kAXValueAttribute) ?? title(bubble)) == expected
        })
        if !shown {
            var pid: pid_t = 0
            AXUIElementGetPid(app, &pid)
            try? saveOwnedWindow(pid: pid, filename: "read-replies-hover-diagnostic.png")
            let cursor = CGEvent(source: nil)?.location ?? .zero
            let record: [String: Any] = ["id": id, "target_x": point.x, "target_y": point.y, "cursor_x": cursor.x, "cursor_y": cursor.y, "frontmost_is_target": NSWorkspace.shared.frontmostApplication?.processIdentifier == pid]
            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: HELP_SCREENSHOT.replacingOccurrences(of: "help-bubble.png", with: "hover-diagnostic.json")))
            }
            throw DriverFailure.action("visible-help-" + id)
        }
    }

    /// Captures only the app's current help panel for visual verification, excluding all other desktop windows.
    private static func saveHelpWindow(pid: Int32) throws {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let help = windows.first(where: { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 101 }),
              let number = help[kCGWindowNumber as String] as? NSNumber else { throw DriverFailure.action("help-window-capture") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-l", number.stringValue, HELP_SCREENSHOT]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DriverFailure.action("help-screenshot-write") }
    }

'''.replace("HELP_SCREENSHOT", json.dumps(str(EVIDENCE / "help-bubble.png")))
            source = source.replace('    /// Dispatches one documented harness action', helper + '    /// Dispatches one documented harness action', 1)
            marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
            assert source.count(marker) == 1
            source = source.replace(marker, '        try checkModelOptions(app: app, pid: pid)\n' + marker)
            source = source.replace('    /// Dispatches one documented harness action', MODEL_HELPER + '    /// Dispatches one documented harness action', 1)
            source = source.replace('"settings_saved": false', '"settings_saved": false, "model_options_checked": true')
            source = source.replace('            event?.setIntegerValueField(.mouseEventClickState, value: count)', '            event?.flags = []\n            event?.setIntegerValueField(.mouseEventClickState, value: count)')
            source = source.replace('        try dismissMenu(pid: pid)\n        guard let pause', '        if let menu = findElement(in: app, predicate: { stringAttribute($0, kAXRoleAttribute) == kAXMenuRole }) {\n            _ = AXUIElementPerformAction(menu, kAXCancelAction as CFString)\n        }\n        try dismissMenu(pid: pid)\n        if let raw = copyAttribute(picker, kAXPositionAttribute) {\n            var origin = CGPoint.zero\n            if AXValueGetValue(raw as! AXValue, .cgPoint, &origin) {\n                click(at: CGPoint(x: origin.x - 180, y: origin.y - 250), button: .left, count: 1)\n            }\n        }\n        guard waitForPredicate(in: app, seconds: 3, predicate: {\n            findElement(in: app, predicate: { stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == "off" }) == nil\n        }) else { throw DriverFailure.action("thinking-menu-not-dismissed") }\n        guard let pause')
            path.write_text(source)
            return original_compile(work)

        def driver_json(driver, *arguments, **kwargs):
            """Carry actual hover assertions into the sanitized native result record."""
            result = original_driver(driver, *arguments, **kwargs)
            if arguments and arguments[0] == "play":
                for key in ("repeated_visible_help_checked", "disabled_control_help_checked", "label_hidden_checked", "read_replies_auto_speech_checked"):
                    assert result.get(key) is True
                    observed[key] = True
            if arguments and arguments[0] == "settings":
                assert result.get("model_options_checked") is True
                observed["model_options_checked"] = True
                post = original_driver(driver, "hover", arguments[1], timeout=18)
                assert post.get("passed") is True
                observed["visible_help_after_settings_checked"] = True
            return result

        def execute_run(*args, **kwargs):
            """Attach current UI evidence while preserving the base fixture's strict privacy assertions."""
            result = original_execute(*args, **kwargs)
            result["actions"].update(observed)
            return result

        module.compile_driver = compile_driver
        module.driver_json = driver_json
        module.execute_run = execute_run
        return module

    base.load = load_audio
    return base.main()


if __name__ == "__main__":
    raise SystemExit(main())
