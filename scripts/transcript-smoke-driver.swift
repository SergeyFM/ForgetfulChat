// transcript-smoke-driver.swift — metadata-only native driver for slow transcript scrolling checks.
import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

/// Executes bounded Accessibility and real wheel-event actions for transcript-smoke.py.
@main
struct TranscriptSmokeDriver {
    /// Dispatches one driver action without returning prompts, message text or absolute screen coordinates.
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        do {
            guard let action = arguments.first else { throw DriverFailure("usage") }
            switch action {
            case "preflight":
                guard arguments.count == 1 else { throw DriverFailure("usage") }
                emit(["event": "PREFLIGHT", "accessibility": AXIsProcessTrusted(),
                      "wheel_event_posting": CGPreflightPostEventAccess()])
            case "support-path":
                guard arguments.count == 1,
                      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                    throw DriverFailure("support-path")
                }
                print(support.path)
            case "launch":
                guard arguments.count == 3 else { throw DriverFailure("usage") }
                try await launch(bundlePath: arguments[1], homePath: arguments[2])
            case "submit-new", "submit-queued":
                guard arguments.count == 2, let pid = Int32(arguments[1]), pid > 0 else { throw DriverFailure("usage") }
                let promptData = FileHandle.standardInput.readDataToEndOfFile()
                guard let prompt = String(data: promptData, encoding: .utf8),
                      !prompt.isEmpty, prompt.utf8.count <= 512 else { throw DriverFailure("prompt-input") }
                try submit(prompt: prompt, pid: pid, createChat: action == "submit-new")
            case "wheel":
                guard arguments.count == 4, let pid = Int32(arguments[1]), pid > 0,
                      let count = Int(arguments[3]), (1...40).contains(count) else { throw DriverFailure("usage") }
                try postWheel(pid: pid, direction: arguments[2], count: count)
            case "inspect":
                guard arguments.count == 2, let pid = Int32(arguments[1]), pid > 0 else { throw DriverFailure("usage") }
                emit(inspect(pid: pid))
            case "jump":
                guard arguments.count == 2, let pid = Int32(arguments[1]), pid > 0 else { throw DriverFailure("usage") }
                try jumpToLatest(pid: pid)
            case "screenshot":
                guard arguments.count == 3, let pid = Int32(arguments[1]), pid > 0 else { throw DriverFailure("usage") }
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
                let owned = windows.first { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }
                var saved = false
                if let number = owned?[kCGWindowNumber as String] as? NSNumber {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    process.arguments = ["-x", "-l", number.stringValue, arguments[2]]
                    process.standardError = FileHandle.nullDevice
                    try process.run()
                    process.waitUntilExit()
                    saved = process.terminationStatus == 0 && FileManager.default.fileExists(atPath: arguments[2])
                }
                emit(["event": "SCREENSHOT", "owned_window_only": true, "written": saved])
            case "quit":
                guard arguments.count == 2, let pid = Int32(arguments[1]), pid > 0 else { throw DriverFailure("usage") }
                try quit(pid: pid)
            default:
                throw DriverFailure("usage")
            }
        } catch let failure as DriverFailure {
            emit(["event": "FAIL", "stage": failure.stage])
            exit(1)
        } catch {
            emit(["event": "FAIL", "stage": "unexpected"])
            exit(1)
        }
    }

    /// Opens the exact bundle with a private HOME, reports its PID, then observes process exit.
    private static func launch(bundlePath: String, homePath: String) async throws {
        let bundleURL = URL(fileURLWithPath: bundlePath, isDirectory: true).standardizedFileURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        configuration.promptsUserIfNeeded = false
        configuration.environment = ["HOME": homePath, "CFFIXED_USER_HOME": homePath]
        let app: NSRunningApplication
        do { app = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) }
        catch { throw DriverFailure("launch") }
        guard app.bundleIdentifier == "fm.sergey.ForgetfulChat",
              app.bundleURL?.standardizedFileURL == bundleURL else { throw DriverFailure("bundle-match") }
        emit(["event": "LAUNCH", "pid": Int(app.processIdentifier), "bundle_id_matches": true,
              "bundle_path_matches": true])
        fflush(stdout)
        let started = ProcessInfo.processInfo.systemUptime
        while Darwin.kill(app.processIdentifier, 0) == 0,
              ProcessInfo.processInfo.systemUptime - started < 180 {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard Darwin.kill(app.processIdentifier, 0) != 0, errno == ESRCH else {
            throw DriverFailure("termination-timeout")
        }
        emit(["event": "TERMINATED", "pid": Int(app.processIdentifier),
              "elapsed_seconds": ProcessInfo.processInfo.systemUptime - started])
    }

    /// Creates the first chat when requested, then sends synthetic text through the owning composer.
    private static func submit(prompt: String, pid: Int32, createChat: Bool) throws {
        let app = AXUIElementCreateApplication(pid)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        if createChat {
            guard let newChat = waitForElement(in: app, seconds: 12, predicate: {
                identifier($0) == "sidebar-new-chat"
            }) else { throw DriverFailure("new-chat") }
            try press(newChat, stage: "new-chat")
        }
        guard let composerContainer = waitForElement(in: app, seconds: 10, predicate: {
            identifier($0) == "chat-composer"
        }),
        let composer = findElement(in: composerContainer, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextAreaRole
        }) ?? (stringAttribute(composerContainer, kAXRoleAttribute) == kAXTextAreaRole ? composerContainer : nil) else {
            throw DriverFailure("composer")
        }
        guard AXUIElementSetAttributeValue(composer, kAXValueAttribute as CFString, prompt as CFString) == .success else {
            throw DriverFailure("composer-input")
        }
        guard let send = waitForElement(in: app, seconds: 5, predicate: { element in
            identifier(element) == "chat-send-button" ||
                (stringAttribute(element, kAXRoleAttribute) == kAXButtonRole && title(element) == "Send")
        }) else { throw DriverFailure("send-button") }
        try press(send, stage: "send")
        emit(["event": createChat ? "SUBMIT_NEW" : "SUBMIT_QUEUED", "composer_set": true, "send_pressed": true])
    }

    /// Posts genuine CoreGraphics wheel events at the transcript viewport, including momentum-only events.
    private static func postWheel(pid: Int32, direction: String, count: Int) throws {
        let app = AXUIElementCreateApplication(pid)
        guard let transcript = waitForElement(in: app, seconds: 5, predicate: {
            identifier($0) == "chat-transcript-scroll"
        }), let frame = frame(of: transcript), frame.width > 100, frame.height > 100 else {
            throw DriverFailure("transcript-scroll-area")
        }
        let delta: Int32
        switch direction {
        case "up": delta = 4
        case "down": delta = -4
        case "momentum-down": delta = -4
        default: throw DriverFailure("wheel-direction")
        }
        for _ in 0..<count {
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                      wheel1: delta, wheel2: 0, wheel3: 0) else {
                throw DriverFailure("wheel-event")
            }
            event.location = CGPoint(x: frame.midX, y: frame.midY)
            if direction == "momentum-down" {
                event.setIntegerValueField(.scrollWheelEventMomentumPhase,
                                           value: 2 /* CGMomentumScrollPhase.continue */)
            }
            event.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.04)
        }
        emit(["event": "WHEEL", "direction": direction, "count": count,
              "posted_at_transcript": true, "input_kind": "CoreGraphicsScrollWheel"])
    }

    /// Returns scroll/row positions and button visibility without reading text into output.
    private static func inspect(pid: Int32) -> [String: Any] {
        let app = AXUIElementCreateApplication(pid)
        guard let transcript = findElement(in: app, identifier: "chat-transcript-scroll"),
              let viewport = frame(of: transcript), viewport.width > 0, viewport.height > 0 else {
            return ["event": "INSPECT", "transcript_found": false]
        }
        let jumpVisible = findElement(in: app, identifier: "chat-jump-to-latest") != nil
        let scrollbar = (elementAttribute(transcript, "AXVerticalScrollBar")) ??
            findElement(in: transcript, predicate: { stringAttribute($0, kAXRoleAttribute) == kAXScrollBarRole })
        let ratio = scrollbar.flatMap(scrollValueRatio)
        let marker = findElement(in: transcript, predicate: { element in
            guard let value = stringAttribute(element, kAXValueAttribute) else { return false }
            return value.contains("TRANSCRIPT_SCROLL_MARKER_ALPHA")
        })
        let markerFrame = marker.flatMap(frame(of:))
        return [
            "event": "INSPECT",
            "transcript_found": true,
            "transcript_width": Double(viewport.width),
            "transcript_height": Double(viewport.height),
            "jump_button_visible": jumpVisible,
            "vertical_scroll_ratio": ratio as Any? ?? NSNull(),
            "marker_found": marker != nil,
            "marker_visible": markerFrame.map { viewport.intersects($0) } ?? false,
            "marker_delta_y": markerFrame.map { Double($0.minY - viewport.minY) } as Any? ?? NSNull()
        ]
    }

    /// Presses Jump to Latest and waits for the button to disappear after native scrolling settles.
    private static func jumpToLatest(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        guard let jump = waitForElement(in: app, seconds: 5, predicate: {
            identifier($0) == "chat-jump-to-latest"
        }) else { throw DriverFailure("jump-button") }
        try press(jump, stage: "jump-to-latest")
        guard waitForPredicate(seconds: 5, predicate: {
            findElement(in: app, identifier: "chat-jump-to-latest") == nil
        }) else { throw DriverFailure("jump-not-resumed") }
        emit(["event": "JUMP_TO_LATEST", "button_pressed": true, "follow_resumed": true])
    }

    /// Quits through the app menu so the launcher can observe ordinary process termination.
    private static func quit(pid: Int32) throws {
        let app = AXUIElementCreateApplication(pid)
        guard let menuBar = elementAttribute(app, kAXMenuBarAttribute),
              let appMenu = waitForElement(in: menuBar, seconds: 5, predicate: {
                  stringAttribute($0, kAXRoleAttribute) == kAXMenuBarItemRole && title($0) == "ForgetfulChat"
              }) else { throw DriverFailure("app-menu") }
        try press(appMenu, stage: "open-app-menu")
        guard let quit = waitForElement(in: menuBar, seconds: 3, predicate: { title($0) == "Quit ForgetfulChat" }) else {
            throw DriverFailure("quit-menu-item")
        }
        try press(quit, stage: "quit")
        emit(["event": "QUIT_ACTION", "menu_item_pressed": true])
    }

    /// Waits for one accessibility element under a bounded tree traversal and monotonic deadline.
    private static func waitForElement(in root: AXUIElement, seconds: TimeInterval,
                                       predicate: (AXUIElement) -> Bool) -> AXUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let found = findElement(in: root, predicate: predicate) { return found }
            Thread.sleep(forTimeInterval: 0.12)
        }
        return nil
    }

    /// Waits for a metadata-only Accessibility condition without retaining app text.
    private static func waitForPredicate(seconds: TimeInterval, predicate: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            if predicate() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return predicate()
    }

    /// Finds a matching node under a fixed Accessibility tree budget.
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

    /// Finds a node with one stable project-defined identifier.
    private static func findElement(in root: AXUIElement, identifier target: String) -> AXUIElement? {
        findElement(in: root) { identifier($0) == target }
    }

    /// Invokes AXPress and returns only the requested stage on failure.
    private static func press(_ element: AXUIElement, stage: String) throws {
        guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
            throw DriverFailure(stage)
        }
    }

    /// Copies one optional Accessibility attribute without serializing its value.
    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    /// Reads the project-defined Accessibility identifier for matching only.
    private static func identifier(_ element: AXUIElement) -> String? {
        stringAttribute(element, "AXIdentifier")
    }

    /// Reads one native string attribute for matching without returning it in driver output.
    private static func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        copyAttribute(element, name) as? String
    }

    /// Reads a stable native title used only for button matching.
    private static func title(_ element: AXUIElement) -> String? {
        stringAttribute(element, kAXTitleAttribute) ?? stringAttribute(element, kAXDescriptionAttribute)
    }

    /// Bridges a system-provided element only after checking its Core Foundation type.
    private static func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = copyAttribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// Converts the Accessibility frame into geometry used only for synthetic wheel placement and relative measurements.
    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = copyAttribute(element, kAXPositionAttribute),
              let size = copyAttribute(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: origin, size: dimensions)
    }

    /// Normalizes the native scroll-bar value to the range available on that control.
    private static func scrollValueRatio(_ element: AXUIElement) -> Double? {
        guard let value = copyAttribute(element, kAXValueAttribute) as? NSNumber else { return nil }
        let minimum = (copyAttribute(element, kAXMinValueAttribute) as? NSNumber)?.doubleValue ?? 0
        let maximum = (copyAttribute(element, kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 1
        guard maximum > minimum else { return 0 }
        return min(1, max(0, (value.doubleValue - minimum) / (maximum - minimum)))
    }

    /// Writes one JSON record containing booleans, counts, and relative geometry only.
    private static func emit(_ record: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(record),
              let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        print(String(decoding: data, as: UTF8.self))
    }
}

/// Identifies a driver stage without reflecting supplied prompts or app settings.
private struct DriverFailure: Error {
    let stage: String
    init(_ stage: String) { self.stage = stage }
}
