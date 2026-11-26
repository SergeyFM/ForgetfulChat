// audio-smoke-driver.swift — native Accessibility and keyboard driver for the synthetic audio smoke.
// It never reads or writes the user's clipboard and never requests microphone access.
import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Darwin
import Foundation

/// Runs bounded LaunchServices, Accessibility and keyboard steps for audio-smoke.py.
@main
struct AudioSmokeDriver {
    /// Dispatches one documented harness action and returns metadata-only output.
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        do {
            guard let action = args.first else { throw DriverFailure.usage }
            switch action {
            case "preflight":
                guard args.count == 1 else { throw DriverFailure.usage }
                emit(preflightRecord())
            case "support-path":
                guard args.count == 1 else { throw DriverFailure.usage }
                guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                    throw DriverFailure.supportPath
                }
                print(support.path)
            case "launch":
                guard args.count == 3 else { throw DriverFailure.usage }
                try await launch(bundlePath: args[1], homePath: args[2])
            case "send":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                let promptData = FileHandle.standardInput.readDataToEndOfFile()
                guard let prompt = String(data: promptData, encoding: .utf8), !prompt.isEmpty, prompt.utf8.count <= 4096 else {
                    throw DriverFailure.promptInput
                }
                try sendPrompt(pid: pid, prompt: prompt)
            case "diagnose":
                guard args.count == 2, let pid = Int32(args[1]) else { throw DriverFailure.usage }
                let app = AXUIElementCreateApplication(pid)
                var controls: [[String: String]] = []
                _ = findElement(in: app) { element in
                    let role = stringAttribute(element, kAXRoleAttribute) ?? ""
                    if role == kAXButtonRole || role == kAXCheckBoxRole {
                        controls.append(["role": role, "title": title(element) ?? "", "id": identifier(element) ?? ""])
                    }
                    return false
                }
                emit(["event": "DIAGNOSE", "controls": controls])
            case "play":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try playAnswerAndStop(pid: pid)
            case "selection":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try checkSelectionMenus(pid: pid)
            case "settings":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try addCopyAndCancelAudioDraft(pid: pid)
            case "held":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try startHeldSpeechAndStop(pid: pid)
            case "watch":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try watchForLatePlayback(pid: pid)
            case "quit":
                guard args.count == 2, let pid = Int32(args[1]), pid > 0 else { throw DriverFailure.usage }
                try quitApplication(pid: pid)
            default:
                throw DriverFailure.usage
            }
        } catch let failure as DriverFailure {
            emit(["event": "FAIL", "stage": failure.stage])
            exit(1)
        } catch {
            emit(["event": "FAIL", "stage": "unexpected"])
            exit(1)
        }
    }

    /// Returns current automation and microphone authorization without requesting permission.
    private static func preflightRecord() -> [String: Any] {
        let microphoneAuthorized: Bool
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: microphoneAuthorized = true
        case .denied, .restricted, .notDetermined: microphoneAuthorized = false
        @unknown default: microphoneAuthorized = false
        }
        return [
            "event": "PREFLIGHT",
            "accessibility": AXIsProcessTrusted(),
            "keyboard_event_posting": CGPreflightPostEventAccess(),
            "microphone_authorized": microphoneAuthorized,
            "microphone_permission_requested": false
        ]
    }

    /// Opens the exact supplied app bundle with the synthetic HOME environment and observes termination.
    private static func launch(bundlePath: String, homePath: String) async throws {
        let bundleURL = URL(fileURLWithPath: bundlePath, isDirectory: true).standardizedFileURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        configuration.promptsUserIfNeeded = false
        configuration.environment = ["HOME": homePath, "CFFIXED_USER_HOME": homePath]
        let app: NSRunningApplication
        do {
            app = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration)
        } catch {
            throw DriverFailure.launch
        }
        let actualBundle = app.bundleURL?.standardizedFileURL
        emit([
            "event": "LAUNCH",
            "pid": Int(app.processIdentifier),
            "bundle_id": app.bundleIdentifier ?? "",
            "bundle_path_matches": actualBundle == bundleURL
        ])
        fflush(stdout)
        let openedAt = ProcessInfo.processInfo.systemUptime
        // NSRunningApplication termination state can remain stale in this headless launcher.
        // Query the OS PID instead; the separate driver invokes the app's ordinary Quit command.
        while Darwin.kill(app.processIdentifier, 0) == 0 && ProcessInfo.processInfo.systemUptime - openedAt < 300 {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard Darwin.kill(app.processIdentifier, 0) != 0, errno == ESRCH else {
            throw DriverFailure.terminationTimeout
        }
        emit([
            "event": "TERMINATED",
            "pid": Int(app.processIdentifier),
            "elapsed_seconds": ProcessInfo.processInfo.systemUptime - openedAt
        ])
    }

    /// Opens a new chat, enters one synthetic prompt through Accessibility and sends it.
    private static func sendPrompt(pid: Int32, prompt: String) throws {
        let app = AXUIElementCreateApplication(pid)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        // LaunchServices returns before SwiftUI has attached its first accessibility tree.
        guard let newChat = waitForElement(in: app, seconds: 10, predicate: {
            identifier($0) == "sidebar-new-chat" || title($0) == "New Chat"
        }) else { throw DriverFailure.action("new-chat-ready") }
        try press(newChat, stage: "new-chat")
        guard let composer = waitForElement(in: app, seconds: 10, predicate: { element in
            stringAttribute(element, kAXRoleAttribute) == kAXTextAreaRole
        }) else { throw DriverFailure.composer }
        guard AXUIElementSetAttributeValue(composer, kAXValueAttribute as CFString, prompt as CFString) == .success,
              stringAttribute(composer, kAXValueAttribute) == prompt else {
            throw DriverFailure.composerInput
        }
        guard let sendButton = waitForElement(in: app, seconds: 5, predicate: { element in
            identifier(element) == "chat-send-button" ||
                (stringAttribute(element, kAXRoleAttribute) == kAXButtonRole && title(element) == "Send")
        }) else { throw DriverFailure.sendButton }
        try press(sendButton, stage: "send")
        emit(["event": "SEND", "composer_set": true, "button_pressed": true])
    }

    /// Confirms controls are visible, plays the answer-level speaker, then stops an intentionally long synthetic WAV.
    private static func playAnswerAndStop(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        let dictateObserved = findElement(in: app, identifier: "audio-dictate-button") != nil
        let voiceObserved = findElement(in: app, identifier: "audio-voice-mode-button") != nil
        let ttsPickerObserved = findElement(in: app, identifier: "audio-tts-provider-picker") != nil
        let sttPickerObserved = findElement(in: app, identifier: "audio-stt-provider-picker") != nil
        guard waitForPredicate(in: app, seconds: 10, predicate: {
            Set(matchingIdentifiers(in: app, prefix: "audio-speak-answer-")).count == 1
        }) else { throw DriverFailure.action("one-answer-speaker") }
        let speakerCount = Set(matchingIdentifiers(in: app, prefix: "audio-speak-answer-")).count
        guard let speaker = waitForElement(in: app, seconds: 35, predicate: { element in
            identifier(element)?.hasPrefix("audio-speak-answer-") == true
        }) else { throw DriverFailure.speakerButton }
        let deleteCount = Set(matchingIdentifiers(in: app, prefix: "delete-message-")).count
        guard deleteCount == 2 else { throw DriverFailure.action("request-answer-delete-controls") }
        guard let thoughts = findElement(in: app, identifier: "audio-voice-thoughts-toggle"),
              (copyAttribute(thoughts, kAXValueAttribute) as? NSNumber)?.intValue == 0 else {
            throw DriverFailure.action("thoughts-default-off")
        }
        try press(thoughts, stage: "enable-thoughts")
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            guard let updated = findElement(in: app, identifier: "audio-voice-thoughts-toggle") else { return false }
            return (copyAttribute(updated, kAXValueAttribute) as? NSNumber)?.intValue == 1
        }), let updatedThoughts = findElement(in: app, identifier: "audio-voice-thoughts-toggle") else {
            throw DriverFailure.action("thoughts-enable")
        }
        try press(updatedThoughts, stage: "disable-thoughts")
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            guard let updated = findElement(in: app, identifier: "audio-voice-thoughts-toggle") else { return false }
            return (copyAttribute(updated, kAXValueAttribute) as? NSNumber)?.intValue == 0
        }) else { throw DriverFailure.action("thoughts-disable") }
        try press(speaker, stage: "speak")
        guard waitForStatus(app, seconds: 20, matching: "speaking") else { throw DriverFailure.playbackStart }
        guard let stop = findElement(in: app, identifier: "audio-stop-button") else { throw DriverFailure.stopButton }
        try press(stop, stage: "stop-playback")
        let stopped = waitForStatus(app, seconds: 3, notMatching: "speaking")
        // The synthetic mock WAV lasts eight seconds, so this interval catches stale completion/restart callbacks.
        let deadline = ProcessInfo.processInfo.systemUptime + 8.5
        var playbackResumed = false
        while ProcessInfo.processInfo.systemUptime < deadline {
            if currentStatus(app).localizedCaseInsensitiveContains("speaking") { playbackResumed = true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let noLatePlayback = !playbackResumed
        emit([
            "event": "AUDIO_UI",
            "dictate_control_observed": dictateObserved,
            "voice_mode_control_observed": voiceObserved,
            "tts_picker_observed": ttsPickerObserved,
            "stt_picker_observed": sttPickerObserved,
            "speaker_pressed": true,
            "speaker_answer_count": speakerCount,
            "message_delete_count": deleteCount,
            "thoughts_toggle_checked": true,
            "stop_pressed": true,
            "playback_stopped": stopped,
            "no_late_playback": noLatePlayback,
            "dictate_or_voice_capture_started": false
        ])
        guard stopped && noLatePlayback else { throw DriverFailure.playbackStop }
    }

    /// Checks whole-answer and selected-text menus and native outside-click deselection without using the clipboard.
    private static func checkSelectionMenus(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        let (output, point) = try answerContextTarget(pid: pid)
        click(at: point, button: .right, count: 1)
        let wholeMenu = try checkedContextMenu(app)
        try dismissMenu(pid: pid)
        click(at: point, button: .left, count: 1)
        click(at: point, button: .left, count: 2)
        guard waitForPredicate(in: app, seconds: 3, predicate: { selectedLength(output) > 0 }) else {
            throw DriverFailure.action("native-selection")
        }
        click(at: point, button: .right, count: 1)
        let selectedMenu = try checkedContextMenu(app)
        try dismissMenu(pid: pid)
        guard let composer = findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextAreaRole &&
                stringAttribute($0, kAXValueAttribute) == ""
        }) else { throw DriverFailure.composer }
        let composerViewport = findElement(in: app, identifier: "chat-composer") ?? composer
        guard let position = copyAttribute(composerViewport, kAXPositionAttribute),
              CFGetTypeID(position) == AXValueGetTypeID() else { throw DriverFailure.composer }
        var composerPoint = CGPoint.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &composerPoint) else { throw DriverFailure.composer }
        click(at: CGPoint(x: composerPoint.x + 10, y: composerPoint.y + 10), button: .left, count: 1)
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            guard let current = findElement(in: app, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXTextAreaRole &&
                    stringAttribute($0, kAXValueAttribute)?.hasPrefix("Synthetic audio smoke marker paragraph.") == true
            }) else { return false }
            return selectedLength(current) == 0
        }) else { throw DriverFailure.action("outside-click-deselect") }
        emit(["event": "SELECTION_UI", "whole_answer_menu_complete": wholeMenu,
              "selected_text_menu_complete": selectedMenu, "outside_click_deselected": true,
              "clipboard_changed": false])
    }

    /// Finds the synthetic answer and a native screen point in its first word without exposing content.
    private static func answerContextTarget(pid: Int32) throws -> (AXUIElement, CGPoint) {
        let app = AXUIElementCreateApplication(pid)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }), let output = findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextAreaRole &&
                stringAttribute($0, kAXValueAttribute)?.hasPrefix("Synthetic audio smoke marker paragraph.") == true
        }) else { throw DriverFailure.action("selection-output") }
        var range = CFRange(location: 0, length: 9)
        guard let parameter = AXValueCreate(.cfRange, &range) else { throw DriverFailure.action("selection-range") }
        var rawBounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(output, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         parameter, &rawBounds) == .success,
              let rawBounds, CFGetTypeID(rawBounds) == AXValueGetTypeID() else {
            throw DriverFailure.action("selection-bounds")
        }
        var bounds = CGRect.zero
        guard AXValueGetValue(rawBounds as! AXValue, .cgRect, &bounds), bounds.width > 0 else {
            throw DriverFailure.action("selection-bounds-value")
        }
        let point = CGPoint(x: bounds.minX + 4, y: bounds.midY)
        return (output, point)
    }

    /// Requires each contracted output-menu command to be enabled without invoking external actions.
    private static func checkedContextMenu(_ app: AXUIElement) throws -> Bool {
        let expected = ["Copy", "Speak", "Share", "Save as Text File", "Generate Image", "Search with Google", "Delete"]
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            expected.allSatisfy { name in
                findElement(in: app, predicate: {
                    stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == name &&
                        (copyAttribute($0, kAXEnabledAttribute) as? Bool) == true
                }) != nil
            }
        }) else { throw DriverFailure.action("context-menu-commands") }
        return true
    }

    /// Posts a bounded click at a verified app coordinate, preserving native click-count semantics.
    private static func click(at point: CGPoint, button: CGMouseButton, count: Int64) {
        let down: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
        let up: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
        for type in [down, up] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
            event?.setIntegerValueField(.mouseEventClickState, value: count)
            event?.post(tap: .cghidEventTap)
        }
        Thread.sleep(forTimeInterval: 0.15)
    }

    /// Dismisses the owned app's context menu without issuing a global shortcut.
    private static func dismissMenu(pid: Int32) throws {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw DriverFailure.action("context-menu-focus")
        }
        let app = AXUIElementCreateApplication(pid)
        if let menu = findElement(in: app, predicate: { element in
            guard stringAttribute(element, kAXRoleAttribute) == kAXMenuRole,
                  let children = copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return false }
            return children.contains { title($0) == "Speak" }
        }) { _ = AXUIElementPerformAction(menu, kAXCancelAction as CFString) }
        // Menu tracking receives HID Escape; posting only to the process can leave its tracking loop open.
        CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            findElement(in: app, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == "Speak"
            }) == nil
        }) else { throw DriverFailure.action("context-menu-not-dismissed") }
    }

    /// Reads only the selected UTF-16 length from the native output view.
    private static func selectedLength(_ element: AXUIElement) -> Int {
        guard let value = copyAttribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return -1 }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range.length : -1
    }

    /// Adds and copies a synthetic TTS draft in Settings, then cancels the draft without saving it.
    private static func addCopyAndCancelAudioDraft(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        guard let settings = findElement(in: app, identifier: "sidebar-settings") else {
            throw DriverFailure.settingsList
        }
        try press(settings, stage: "open-settings")
        guard waitForElement(in: app, seconds: 10, predicate: { identifier($0) == "settings-provider-list" }) != nil else {
            throw DriverFailure.settingsList
        }
        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in
            stringAttribute(element, kAXRoleAttribute) == kAXButtonRole && title(element) == "Add TTS Provider"
        }) else { throw DriverFailure.addAudioProvider }
        try press(addTTS, stage: "add-audio-provider")
        guard waitForElement(in: app, seconds: 5, predicate: { identifier($0)?.hasPrefix("settings-audio-provider-") == true }) != nil else {
            throw DriverFailure.audioProviderRow
        }
        guard let copy = waitForElement(in: app, seconds: 5, predicate: { element in
            stringAttribute(element, kAXRoleAttribute) == kAXButtonRole && title(element) == "Make a Copy"
        }) else { throw DriverFailure.copyAudioProvider }
        let originalIDs = Set(matchingIdentifiers(in: app, prefix: "settings-audio-provider-"))
        try press(copy, stage: "copy-audio-provider")
        let distinctDraftRows = waitForPredicate(in: app, seconds: 5) {
            !Set(matchingIdentifiers(in: app, prefix: "settings-audio-provider-")).subtracting(originalIDs).isEmpty
        }
        guard distinctDraftRows else { throw DriverFailure.audioProviderCopy }
        guard let cancel = waitForElement(in: app, seconds: 5, predicate: { element in
            stringAttribute(element, kAXRoleAttribute) == kAXButtonRole && title(element) == "Cancel"
        }) else { throw DriverFailure.settingsCancel }
        try press(cancel, stage: "cancel-audio-settings")
        let settingsClosed = waitForPredicate(in: app, seconds: 5) {
            findElement(in: app, identifier: "settings-provider-list") == nil
        }
        emit([
            "event": "AUDIO_SETTINGS_UI",
            "settings_provider_list_observed": true,
            "tts_draft_added": true,
            "fresh_id_copy_observed": true,
            "cancel_pressed": true,
            "settings_closed": settingsClosed,
            "settings_saved": false
        ])
        guard settingsClosed else { throw DriverFailure.settingsClose }
    }

    /// Starts a second synthesis against the held mock response and stops it while it is preparing speech.
    private static func startHeldSpeechAndStop(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        let (output, point) = try answerContextTarget(pid: pid)
        guard selectedLength(output) == 0 else { throw DriverFailure.action("held-no-selection") }
        click(at: point, button: .right, count: 1)
        _ = try checkedContextMenu(app)
        guard let speak = findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == "Speak"
        }) else { throw DriverFailure.speakerButton }
        try press(speak, stage: "held-whole-answer-context-speak")
        guard waitForStatus(app, seconds: 15, matching: "preparing speech") else {
            throw DriverFailure.heldGeneratingSpeech
        }
        guard let stop = waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "audio-stop-button" }) else {
            throw DriverFailure.stopButton
        }
        try press(stop, stage: "stop-held-synthesis")
        let stopped = waitForPredicate(in: app, seconds: 5) {
            let status = currentStatus(app).localizedLowercase
            return !status.contains("preparing speech") && !status.contains("speaking")
        }
        emit([
            "event": "HELD_TTS_STOPPED",
            "speaker_pressed": true,
            "generating_speech_observed": true,
            "whole_answer_context_speech_requested": true,
            "stop_pressed": true,
            "status_idle_before_release": stopped
        ])
        guard stopped else { throw DriverFailure.heldStop }
    }

    /// Samples audio status continuously after the delayed mock response is released.
    private static func watchForLatePlayback(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        let deadline = ProcessInfo.processInfo.systemUptime + 8.5
        var lateActivityObserved = false
        while ProcessInfo.processInfo.systemUptime < deadline {
            let status = currentStatus(app).localizedLowercase
            if status.contains("preparing speech") || status.contains("speaking") {
                lateActivityObserved = true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        emit([
            "event": "HELD_TTS_WATCH",
            "released_response_caused_audio_activity": lateActivityObserved,
            "no_late_playback": !lateActivityObserved,
            "sampled_seconds": 8.5
        ])
        guard !lateActivityObserved else { throw DriverFailure.latePlayback }
    }

    /// Invokes the owned app's Quit menu command without sending global keyboard events.
    private static func quitApplication(pid: Int32) throws {
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        let focusDeadline = ProcessInfo.processInfo.systemUptime + 3
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != pid &&
                ProcessInfo.processInfo.systemUptime < focusDeadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw DriverFailure.action("quit-focus")
        }
        let app = AXUIElementCreateApplication(pid)
        guard let value = copyAttribute(app, kAXMenuBarAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw DriverFailure.action("quit-menu-bar")
        }
        // The Core Foundation type check above validates this system-provided element bridge.
        let menuBar = value as! AXUIElement
        if let appMenu = findElement(in: menuBar, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXMenuBarItemRole && title($0) == "ForgetfulChat"
        }) { try press(appMenu, stage: "open-application-menu") }
        guard let quit = waitForElement(in: menuBar, seconds: 3, predicate: {
            title($0) == "Quit ForgetfulChat"
        }) else { throw DriverFailure.action("quit-menu-item") }
        try press(quit, stage: "quit-menu")
        emit(["event": "QUIT_ACTION", "quit_menu_pressed": true])
    }

    /// Waits for one Accessibility element while keeping each tree traversal inside a fixed node budget.
    private static func waitForElement(
        in root: AXUIElement,
        seconds: TimeInterval,
        predicate: (AXUIElement) -> Bool
    ) -> AXUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let element = findElement(in: root, predicate: predicate) { return element }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return nil
    }

    /// Waits for a metadata-only app-tree condition under a fixed wall-time limit.
    private static func waitForPredicate(in root: AXUIElement, seconds: TimeInterval, predicate: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if predicate() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return predicate()
    }

    /// Finds the first matching node in the app tree, bounded to 4096 inspected elements.
    private static func findElement(in root: AXUIElement, predicate: (AXUIElement) -> Bool) -> AXUIElement? {
        var pending = [root]
        var index = 0
        while index < pending.count && index < 4096 {
            let element = pending[index]
            index += 1
            if predicate(element) { return element }
            if let children = copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement], pending.count < 4096 {
                pending.append(contentsOf: children.prefix(4096 - pending.count))
            }
        }
        return nil
    }

    /// Collects matching identifiers while bounding the app-tree traversal to 4096 nodes.
    private static func matchingIdentifiers(in root: AXUIElement, prefix: String) -> [String] {
        var matches: [String] = []
        _ = findElement(in: root) { element in
            if let value = identifier(element), value.hasPrefix(prefix) { matches.append(value) }
            return false
        }
        return matches
    }

    /// Finds one element with an exact project-defined Accessibility identifier.
    private static func findElement(in root: AXUIElement, identifier target: String) -> AXUIElement? {
        findElement(in: root) { identifier($0) == target }
    }

    /// Finds status text in the bounded app tree and waits for its requested state transition.
    private static func waitForStatus(_ root: AXUIElement, seconds: TimeInterval, matching text: String) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if currentStatus(root).localizedCaseInsensitiveContains(text) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    /// Waits until the audio status no longer reports the named activity.
    private static func waitForStatus(_ root: AXUIElement, seconds: TimeInterval, notMatching text: String) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if !currentStatus(root).localizedCaseInsensitiveContains(text) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    /// Reads only the audio status element's brief state label, never transcript or request text.
    private static func currentStatus(_ root: AXUIElement) -> String {
        guard let status = findElement(in: root, identifier: "audio-status-label") else { return "" }
        return stringAttribute(status, kAXValueAttribute) ?? title(status) ?? ""
    }

    /// Invokes the native AXPress action and reports only the requested action stage on failure.
    private static func press(_ element: AXUIElement, stage: String) throws {
        guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
            throw DriverFailure.action(stage)
        }
    }

    /// Reads one optional Accessibility attribute without exposing it to output.
    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    /// Converts a requested native string attribute without serializing any app content.
    private static func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        copyAttribute(element, name) as? String
    }

    /// Returns the project-defined Accessibility identifier for one node.
    private static func identifier(_ element: AXUIElement) -> String? {
        stringAttribute(element, "AXIdentifier")
    }

    /// Returns a short control title used only for stable button matching.
    private static func title(_ element: AXUIElement) -> String? {
        stringAttribute(element, kAXTitleAttribute) ?? stringAttribute(element, kAXDescriptionAttribute)
    }

    /// Writes one JSON metadata record to stdout without transcript or audio content.
    private static func emit(_ record: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(record),
              let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        print(String(decoding: data, as: UTF8.self))
    }
}

/// Identifies a driver stage without reflecting user input, settings or provider errors.
private struct DriverFailure: Error {
    let stage: String

    /// Creates a generic command-usage failure.
    static let usage = DriverFailure(stage: "usage")
    /// Creates a temporary support-directory lookup failure.
    static let supportPath = DriverFailure(stage: "support-path")
    /// Creates a LaunchServices failure.
    static let launch = DriverFailure(stage: "launch")
    /// Creates a bounded app-termination timeout.
    static let terminationTimeout = DriverFailure(stage: "termination-timeout")
    /// Creates a synthetic prompt-input failure.
    static let promptInput = DriverFailure(stage: "prompt-input")
    /// Creates a composer discovery failure.
    static let composer = DriverFailure(stage: "composer")
    /// Creates a composer Accessibility write failure.
    static let composerInput = DriverFailure(stage: "composer-input")
    /// Creates a Send button discovery failure.
    static let sendButton = DriverFailure(stage: "send-button")
    /// Creates an answer-level Speak button discovery failure.
    static let speakerButton = DriverFailure(stage: "speaker-button")
    /// Creates a TTS playback-start timeout.
    static let playbackStart = DriverFailure(stage: "playback-start")
    /// Creates a playback Stop button discovery failure.
    static let stopButton = DriverFailure(stage: "stop-button")
    /// Creates a failure to observe stopped playback.
    static let playbackStop = DriverFailure(stage: "playback-stop")
    /// Creates a keyboard-event posting failure.
    static let keyboardEvent = DriverFailure(stage: "keyboard-event")
    /// Creates a Settings provider-list discovery failure.
    static let settingsList = DriverFailure(stage: "settings-list")
    /// Creates a TTS profile addition discovery failure.
    static let addAudioProvider = DriverFailure(stage: "add-audio-provider")
    /// Creates an audio provider row discovery failure.
    static let audioProviderRow = DriverFailure(stage: "audio-provider-row")
    /// Creates a draft copy button discovery failure.
    static let copyAudioProvider = DriverFailure(stage: "copy-audio-provider")
    /// Creates a fresh-identity copy observation failure.
    static let audioProviderCopy = DriverFailure(stage: "audio-provider-copy")
    /// Creates a Settings Cancel button discovery failure.
    static let settingsCancel = DriverFailure(stage: "settings-cancel")
    /// Creates a Settings close observation failure after Cancel.
    static let settingsClose = DriverFailure(stage: "settings-close")
    /// Creates a timeout waiting for the delayed request to enter synthesis.
    static let heldGeneratingSpeech = DriverFailure(stage: "held-generating-speech")
    /// Creates a failure to observe the stopped state before response release.
    static let heldStop = DriverFailure(stage: "held-stop")
    /// Creates an observation that delayed synthesis started playback after Stop.
    static let latePlayback = DriverFailure(stage: "late-playback")

    /// Creates a stage-only button/action failure.
    static func action(_ stage: String) -> DriverFailure { DriverFailure(stage: stage) }
}
