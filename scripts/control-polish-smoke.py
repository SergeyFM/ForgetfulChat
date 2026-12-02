#!/usr/bin/env python3
"""Verify label-free native levels and real, repeated hover bubbles in the exact packaged app."""
import importlib.util
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/control-polish-20261128"


def load(name, filename):
    """Import a bounded existing harness without running its command-line entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Keep all traffic/data synthetic and reuse normal-Quit and trace cleanup assertions."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("control_polish_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    base = load("control_polish_base", "voice-thinking-smoke.py")
    base.EVIDENCE = EVIDENCE
    base_load = base.load
    observed = {}

    def load_audio(name, filename):
        """Extend only the current run's driver, leaving historical harnesses and evidence unchanged."""
        module = base_load(name, filename)
        if filename != "audio-smoke.py":
            return module
        original_compile = module.compile_driver
        original_driver = module.driver_json
        original_execute = module.execute_run

        def compile_driver(work):
            """Add real pointer-hover checks to the generated driver before compilation."""
            path = module.DRIVER_SOURCE
            source = path.read_text().replace('["Default", "Off", "Low", "Medium", "High"]', '["off", "low", "medium", "high"]')
            source = source.replace('.contains("Off")', '.contains("off")')
            source = source.replace('"voice-thinking-controls.png"', '"control-polish-controls.png"').replace('"voice-settings-controls.png"', '"control-polish-settings.png"')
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
            marker = '        Thread.sleep(forTimeInterval: 0.5)\n        try saveOwnedWindow(pid: pid, filename: "control-polish-settings.png")'
            assert source.count(marker) == 1
            source = source.replace(marker, '        try checkHover(app: app, id: "settings-clear", expected: "Clear Settings")\n' + marker)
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
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        guard waitForPredicate(in: app, seconds: 4, predicate: {
            guard let bubble = findElement(in: app, identifier: "control-help-bubble") else { return false }
            return (stringAttribute(bubble, kAXValueAttribute) ?? title(bubble)) == expected
        }) else { throw DriverFailure.action("visible-help-" + id) }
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
            path.write_text(source)
            return original_compile(work)

        def driver_json(driver, *arguments, **kwargs):
            """Carry actual hover assertions into the sanitized native result record."""
            result = original_driver(driver, *arguments, **kwargs)
            if arguments and arguments[0] == "play":
                for key in ("repeated_visible_help_checked", "disabled_control_help_checked", "label_hidden_checked"):
                    assert result.get(key) is True
                    observed[key] = True
            if arguments and arguments[0] == "settings":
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
