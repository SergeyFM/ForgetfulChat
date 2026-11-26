// privacy-driver.swift — Accessibility and keyboard helper for isolated GUI privacy scenarios.
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Posts a key press and release directly to the selected app process.
private func postKey(_ keyCode: CGKeyCode, to processID: pid_t, flags: CGEventFlags = [], toActivePanel: Bool = false) {
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
        fputs("Could not create keyboard event.\n", stderr)
        exit(2)
    }
    down.flags = flags
    up.flags = flags
    if toActivePanel {
        // Native Save panels may be hosted by an AppKit service with a different PID.
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    } else {
        down.postToPid(processID)
        up.postToPid(processID)
    }
}

/// Posts Unicode text using keyboard events; it does not use mouse input or clipboard injection.
private func postText(_ text: String, to processID: pid_t, toActivePanel: Bool = false) {
    let units = Array(text.utf16)
    var offset = 0
    while offset < units.count {
        var end = min(offset + 16, units.count)
        // Keep each event small and never split a surrogate pair.
        if end < units.count && (0xD800...0xDBFF).contains(units[end - 1]) { end -= 1 }
        let chunk = Array(units[offset..<end])
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
            fputs("Could not create text event.\n", stderr)
            exit(2)
        }
        chunk.withUnsafeBufferPointer { buffer in
            down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            up.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
        }
        if toActivePanel {
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        } else {
            down.postToPid(processID)
            up.postToPid(processID)
        }
        offset = end
        Thread.sleep(forTimeInterval: 0.02)
    }
}

/// Activates the app and drives only the documented keyboard sequence for a selected scenario.
private func runScenario(processID: pid_t, scenario: String, canary: String) {
    guard let application = NSRunningApplication(processIdentifier: processID) else {
        fputs("Target app process is not running.\n", stderr)
        exit(2)
    }
    application.activate(options: [.activateAllWindows])
    Thread.sleep(forTimeInterval: 0.5)
    switch scenario {
    case "draft":
        postKey(45, to: processID, flags: .maskCommand) // Cmd+N
        Thread.sleep(forTimeInterval: 0.5)
        postText(canary, to: processID)
        postKey(53, to: processID) // Escape leaves the draft unsent.
    case "send":
        postKey(45, to: processID, flags: .maskCommand) // Cmd+N
        Thread.sleep(forTimeInterval: 0.5)
        postText(canary, to: processID)
        postKey(36, to: processID) // Return sends the draft.
        Thread.sleep(forTimeInterval: 1.0)
    case "quit":
        postKey(12, to: processID, flags: .maskCommand) // Cmd+Q
        Thread.sleep(forTimeInterval: 0.5)
        postKey(36, to: processID) // Return confirms the native quit dialog.
    default:
        fputs("Unknown driver scenario.\n", stderr)
        exit(2)
    }
}

/// Validates arguments and runs a keyboard-only scenario against the provided process ID.
private func main() {
    guard CommandLine.arguments.count == 4,
          let rawProcessID = Int32(CommandLine.arguments[1]),
          rawProcessID > 0 else {
        fputs("Usage: privacy-driver <pid> <draft|send|quit> <synthetic-text>\n", stderr)
        exit(2)
    }
    runScenario(processID: pid_t(rawProcessID), scenario: CommandLine.arguments[2], canary: CommandLine.arguments[3])
}


/// A failed smoke stage whose message contains only its named condition.
private struct SmokeFailure: Error {
    let stage: String
}

/// Returns one accessibility attribute, or nil when the app does not expose it.
private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// Distinguishes editable text controls from read-only transcript text areas.
private func canSetAttribute(_ element: AXUIElement, _ name: String) -> Bool {
    var settable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success && settable.boolValue
}

/// Searches the live tree with a fixed node budget for each observation.
private func find(_ root: AXUIElement, _ predicate: (AXUIElement) -> Bool) -> AXUIElement? {
    var pending = [root]
    var index = 0
    // Search siblings before long Finder column subtrees, keeping both work and memory bounded.
    while index < pending.count && index < 512 {
        let element = pending[index]
        index += 1
        if predicate(element) { return element }
        let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        pending.append(contentsOf: children.prefix(max(0, 512 - pending.count)))
    }
    return nil
}

/// Polls for an observable condition with a monotonic stage deadline.
private func observe(_ root: AXUIElement, _ stage: String, seconds: TimeInterval,
                     where predicate: (AXUIElement) -> Bool) throws -> AXUIElement {
    print("WAIT \(stage)")
    fflush(stdout)
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        if let element = find(root, predicate) { return element }
        Thread.sleep(forTimeInterval: 0.2)
    } while ProcessInfo.processInfo.systemUptime < deadline
    throw SmokeFailure(stage: stage)
}

/// Returns whether this element exposes the required visible text or label.
private func shows(_ text: String, in element: AXUIElement) -> Bool {
    [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].contains { name in
        (attribute(element, name) as? String)?.contains(text) == true
    }
}

/// Writes every window node's role and accessible text attributes for reply-failure diagnosis.
private func dumpAccessibilityTextTree(_ root: AXUIElement, to url: URL) throws -> Int {
    var pending: [(element: AXUIElement, depth: Int)] = [(root, 0)]
    var lines = ["# Accessibility text tree: role, title, value, description and help"]
    var index = 0

    while index < pending.count {
        let (element, depth) = pending[index]
        index += 1
        let role = attribute(element, kAXRoleAttribute) as? String ?? "<unavailable>"
        var line = String(repeating: "  ", count: depth) + "role=\(String(reflecting: role))"
        for (name, key) in [("title", kAXTitleAttribute), ("value", kAXValueAttribute),
                            ("description", kAXDescriptionAttribute), ("help", kAXHelpAttribute)] {
            if let text = attribute(element, key) as? String {
                line += " \(name)=\(String(reflecting: text))"
            }
        }
        lines.append(line)
        let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        pending.append(contentsOf: children.map { ($0, depth + 1) })
    }

    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
    return lines.count - 1
}

/// Waits for the enabled control and invokes its native accessibility action.
private func press(_ title: String, in app: AXUIElement) throws {
    let button = try observe(app, "enabled \(title)", seconds: 8) {
        attribute($0, kAXRoleAttribute) as? String == kAXButtonRole && shows(title, in: $0) &&
        attribute($0, kAXEnabledAttribute) as? Bool == true
    }
    guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
        throw SmokeFailure(stage: "press \(title)")
    }
}

/// Focuses the composer, types with keyboard events, and confirms the actual value.
private func fillComposer(_ text: String, in app: AXUIElement, pid: pid_t) throws {
    let editor = try observe(app, "composer", seconds: 10) {
        attribute($0, kAXRoleAttribute) as? String == kAXTextAreaRole && canSetAttribute($0, kAXValueAttribute)
    }
    guard AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else {
        throw SmokeFailure(stage: "focus composer")
    }
    if AXUIElementSetAttributeValue(editor, kAXValueAttribute as CFString, text as CFString) != .success {
        postText(text, to: pid)
    }
    _ = try observe(app, "composer readback", seconds: 5) {
        attribute($0, kAXRoleAttribute) as? String == kAXTextAreaRole &&
        canSetAttribute($0, kAXValueAttribute) &&
        attribute($0, kAXValueAttribute) as? String == text
    }
}

/// Verifies two end-user operations in the preconfigured app without changing the clipboard.
private func runSmoke(pid: pid_t, evidenceDirectory: String) throws {
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    var application = NSRunningApplication(processIdentifier: pid)
    while application?.bundleIdentifier == nil && ProcessInfo.processInfo.systemUptime < deadline {
        Thread.sleep(forTimeInterval: 0.2)
        application = NSRunningApplication(processIdentifier: pid)
    }
    guard let running = application,
          ["com.sergeyfm.ForgetfulChat", "fm.sergey.ForgetfulChat"].contains(running.bundleIdentifier ?? "") else {
        throw SmokeFailure(stage: "owned app identity")
    }
    let board = NSPasteboard.general
    let initialClipboard = board.changeCount
    running.activate(options: [.activateAllWindows])
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    let window = try observe(app, "app window", seconds: 12) { attribute($0, kAXRoleAttribute) as? String == kAXWindowRole }
    postKey(45, to: pid, flags: .maskCommand) // Cmd+N creates the chat with the seeded provider.
    try fillComposer("PRIVACY_CANARY_PRIV01_CHAT1", in: app, pid: pid)
    try press("Send", in: app)
    do {
        // Observe beyond the smoke fixture's 30-second total request deadline.
        _ = try observe(app, "chat reply", seconds: 35) { shows("PRIVACY_CANARY_ASSISTANT_003", in: $0) }
    } catch {
        let dumpPath = URL(fileURLWithPath: evidenceDirectory,
                           relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            .standardizedFileURL.appendingPathComponent("reply-failure-ax.txt")
        do {
            let count = try dumpAccessibilityTextTree(window, to: dumpPath)
            print("AX_DUMP path=\(evidenceDirectory)/reply-failure-ax.txt nodes=\(count)")
        } catch {
            print("AX_DUMP_FAILED path=\(evidenceDirectory)/reply-failure-ax.txt")
        }
        fflush(stdout)
        throw error
    }
    print("PASS chat reply visible")
    try fillComposer("PRIVSCN-IMG", in: app, pid: pid)
    try press("Generate image from this reply", in: app)
    do {
        print("WAIT generated image")
        fflush(stdout)
        let imageDeadline = ProcessInfo.processInfo.systemUptime + 20
        var imageVisible = false
        repeat {
            if find(app, {
                attribute($0, kAXRoleAttribute) as? String == kAXButtonRole && shows("Generated image", in: $0)
            }) != nil {
                imageVisible = true
                break
            }
            // SwiftUI exposes only visible transcript content through accessibility.
            if let jump = find(app, {
                attribute($0, kAXRoleAttribute) as? String == kAXButtonRole && shows("Jump to Latest", in: $0)
            }) {
                AXUIElementPerformAction(jump, kAXPressAction as CFString)
            }
            Thread.sleep(forTimeInterval: 0.2)
        } while ProcessInfo.processInfo.systemUptime < imageDeadline
        guard imageVisible else { throw SmokeFailure(stage: "generated image") }
    } catch {
        let output = URL(fileURLWithPath: evidenceDirectory,
                         relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            .appendingPathComponent("image-failure-ax.txt")
        _ = try? dumpAccessibilityTextTree(window, to: output)
        throw error
    }
    guard board.changeCount == initialClipboard else { throw SmokeFailure(stage: "clipboard changed") }
    print("PASS generated image visible; clipboard unchanged")
}

/// Returns the application's first window, or reports an accessibility failure.
private func appWindow(_ app: AXUIElement, seconds: TimeInterval) throws -> AXUIElement {
    try observe(app, "app window", seconds: seconds) {
        attribute($0, kAXRoleAttribute) as? String == kAXWindowRole
    }
}

/// Returns a Save panel window containing its enabled exact-title Save button.
private func savePanel(_ app: AXUIElement, seconds: TimeInterval) throws -> AXUIElement {
    try observe(app, "save panel", seconds: seconds) { window in
        attribute(window, kAXRoleAttribute) as? String == kAXWindowRole &&
        find(window) {
            attribute($0, kAXRoleAttribute) as? String == kAXButtonRole &&
            attribute($0, kAXTitleAttribute) as? String == "Save" &&
            attribute($0, kAXEnabledAttribute) as? Bool == true
        } != nil
    }
}

/// Prints the selected command's usage and exits with the established usage status.
private func usage(_ text: String) -> Never {
    fputs("\(text)\n", stderr)
    exit(2)
}

/// Parses a positive process identifier or prints the command's usage.
private func processID(_ value: String, usageText: String) -> pid_t {
    guard let parsed = Int32(value), parsed > 0 else { usage(usageText) }
    return pid_t(parsed)
}

/// Reports whether an element is an enabled button with the exact requested title.
private func exactEnabledButton(_ title: String, in element: AXUIElement) -> Bool {
    attribute(element, kAXRoleAttribute) as? String == kAXButtonRole &&
    attribute(element, kAXTitleAttribute) as? String == title &&
    attribute(element, kAXEnabledAttribute) as? Bool == true
}

/// Activates the owned app, creates a chat, and fills its composer through Accessibility.
private func runFill(pid: pid_t, text: String) {
    do {
        let identityDeadline = ProcessInfo.processInfo.systemUptime + 12
        var application = NSRunningApplication(processIdentifier: pid)
        while application?.bundleIdentifier == nil && ProcessInfo.processInfo.systemUptime < identityDeadline {
            Thread.sleep(forTimeInterval: 0.2)
            application = NSRunningApplication(processIdentifier: pid)
        }
        guard let running = application,
              ["com.sergeyfm.ForgetfulChat", "fm.sergey.ForgetfulChat"].contains(running.bundleIdentifier ?? "") else {
            throw SmokeFailure(stage: "owned app identity")
        }
        running.activate(options: [.activateAllWindows])
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        _ = try appWindow(app, seconds: 12)
        postKey(45, to: pid, flags: .maskCommand) // Cmd+N creates a fresh chat.
        try fillComposer(text, in: app, pid: pid)
        print("FILL_OK")
    } catch {
        print("FILL_FAIL stage=\((error as? SmokeFailure)?.stage ?? "AX operation")")
        exit(1)
    }
}

/// Executes the enabled-button press subcommand and reports its terminal result.
private func runPress(pid: pid_t, title: String) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let button = try observe(app, "enabled \(title)", seconds: 8) {
            attribute($0, kAXRoleAttribute) as? String == kAXButtonRole && shows(title, in: $0) &&
            attribute($0, kAXEnabledAttribute) as? Bool == true
        }
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
            throw SmokeFailure(stage: "press \(title)")
        }
        print("PRESS_OK title=\(title)")
    } catch {
        print("PRESS_FAIL title=\(title)")
        exit(1)
    }
}

/// Waits for any accessible node to show text, using the bounded requested timeout.
private func runWaitText(pid: pid_t, text: String, seconds: TimeInterval) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        _ = try observe(app, "text \(text)", seconds: seconds) { shows(text, in: $0) }
        print("WAIT_TEXT_OK text=\(text)")
    } catch {
        print("WAIT_TEXT_TIMEOUT text=\(text)")
        exit(3)
    }
}

/// Dumps the first observed app window's accessibility text tree to an existing parent path.
private func runDump(pid: pid_t, path: String) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let window = try appWindow(app, seconds: 12)
        let count = try dumpAccessibilityTextTree(window, to: URL(fileURLWithPath: path))
        print("AX_DUMP path=\(path) nodes=\(count)")
    } catch {
        print("AX_DUMP_FAIL")
        exit(1)
    }
}

/// Navigates a visible Save panel to a directory through its keyboard-only Go to Folder sheet.
private func runPanelGoto(pid: pid_t, directory: String) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let panel = try savePanel(app, seconds: 10)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        AXUIElementPerformAction(panel, kAXRaiseAction as CFString)
        postKey(5, to: pid, flags: [.maskCommand, .maskShift], toActivePanel: true) // Cmd+Shift+G.
        let sheet = try observe(app, "go-to-folder sheet", seconds: 5) {
            attribute($0, kAXIdentifierAttribute) as? String == "GoToWindow"
        }
        let field = try observe(sheet, "go-to-folder field", seconds: 5) {
            attribute($0, kAXIdentifierAttribute) as? String == "PathTextField"
        }
        guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                          directory as CFString) == .success else {
            throw SmokeFailure(stage: "set go-to-folder path")
        }
        let expectedDirectory = URL(fileURLWithPath: directory).resolvingSymlinksInPath().standardizedFileURL.path
        let readbackDeadline = ProcessInfo.processInfo.systemUptime + 5
        var selectedDirectory = ""
        repeat {
            selectedDirectory = attribute(field, kAXValueAttribute) as? String ?? ""
            if URL(fileURLWithPath: selectedDirectory).resolvingSymlinksInPath().standardizedFileURL.path == expectedDirectory { break }
            Thread.sleep(forTimeInterval: 0.2)
        } while ProcessInfo.processInfo.systemUptime < readbackDeadline
        guard URL(fileURLWithPath: selectedDirectory).resolvingSymlinksInPath().standardizedFileURL.path == expectedDirectory else {
            print("PANEL_DIRECTORY_READBACK value=\(selectedDirectory) expected=\(directory)")
            throw SmokeFailure(stage: "go-to-folder directory readback")
        }
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        AXUIElementPerformAction(sheet, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        Thread.sleep(forTimeInterval: 0.2)
        postKey(36, to: pid, toActivePanel: true)
        let currentPanel = try savePanel(app, seconds: 8)
        _ = try observe(currentPanel, "selected save directory", seconds: 8) {
            attribute($0, kAXIdentifierAttribute) as? String == "where popup" &&
            attribute($0, kAXValueAttribute) as? String == URL(fileURLWithPath: directory).lastPathComponent
        }
        print("PANEL_GOTO_OK directory=\(URL(fileURLWithPath: directory).lastPathComponent)")
        return
    } catch {
        print("PANEL_GOTO_FAIL stage=\((error as? SmokeFailure)?.stage ?? "AX operation")")
        exit(1)
    }
}

/// Sets and verifies the Save panel's filename using its focused text field and posted keys.
private func runPanelName(pid: pid_t, basename: String) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let panel = try savePanel(app, seconds: 10)
        let field = try observe(panel, "save name field", seconds: 10) {
            attribute($0, kAXIdentifierAttribute) as? String == "saveAsNameTextField"
        }
        guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                          basename as CFString) == .success else {
            throw SmokeFailure(stage: "set save name field")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while ProcessInfo.processInfo.systemUptime < deadline {
            if attribute(field, kAXValueAttribute) as? String == basename {
                print("PANEL_NAME_OK name=\(basename)")
                return
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        throw SmokeFailure(stage: "save name readback")
    } catch {
        print("PANEL_NAME_FAIL stage=\((error as? SmokeFailure)?.stage ?? "AX operation")")
        exit(1)
    }
}

/// Presses a Save-panel button selected by its exact title.
private func runPanelPress(pid: pid_t, title: String) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let panel = try savePanel(app, seconds: 8)
        let button = try observe(panel, "panel button \(title)", seconds: 8) {
            exactEnabledButton(title, in: $0)
        }
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
            throw SmokeFailure(stage: "panel press \(title)")
        }
        print("PANEL_PRESS_OK title=\(title)")
    } catch {
        print("PANEL_PRESS_FAIL title=\(title)")
        exit(1)
    }
}

/// Cancels the Save panel and verifies that its exact-title Save control disappears.
private func runPanelCancel(pid: pid_t) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    do {
        let panel = try savePanel(app, seconds: 10)
        postKey(53, to: pid) // Escape cancels the native panel.
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while ProcessInfo.processInfo.systemUptime < deadline {
            if find(panel, {
                attribute($0, kAXRoleAttribute) as? String == kAXButtonRole &&
                attribute($0, kAXTitleAttribute) as? String == "Save"
            }) == nil {
                print("PANEL_CANCEL_OK")
                return
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        throw SmokeFailure(stage: "panel cancel verification")
    } catch {
        print("PANEL_CANCEL_FAIL")
        exit(1)
    }
}

/// Exercises one mock chat and one explicit asset Save without running the legacy smoke.
private func runSaveSmoke(pid: pid_t, directory: String, basename: String, assetName: String) throws {
    guard ["img-NEXT.png", "file-NEXT.txt"].contains(assetName),
          !basename.isEmpty, !basename.contains("/"), !basename.contains(":"),
          FileManager.default.fileExists(atPath: directory) else {
        throw SmokeFailure(stage: "save scenario arguments")
    }
    let deadline = ProcessInfo.processInfo.systemUptime + 12
    var application = NSRunningApplication(processIdentifier: pid)
    while application?.bundleIdentifier == nil && ProcessInfo.processInfo.systemUptime < deadline {
        Thread.sleep(forTimeInterval: 0.2)
        application = NSRunningApplication(processIdentifier: pid)
    }
    guard let application,
          ["com.sergeyfm.ForgetfulChat", "fm.sergey.ForgetfulChat"].contains(application.bundleIdentifier ?? "") else {
        throw SmokeFailure(stage: "owned app identity")
    }
    application.activate(options: [.activateAllWindows])
    let initialClipboard = NSPasteboard.general.changeCount
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.3)
    _ = try appWindow(app, seconds: 12)
    postKey(45, to: pid, flags: .maskCommand)
    try fillComposer("PRIVACY_SAVE_PROBE", in: app, pid: pid)
    try press("Send", in: app)
    _ = try observe(app, "save probe reply", seconds: 35) {
        shows("PRIVACY_CANARY_ASSISTANT_003", in: $0)
    }
    try press("Save " + assetName, in: app)
    runPanelGoto(pid: pid, directory: directory)
    runPanelName(pid: pid, basename: basename)
    runPanelPress(pid: pid, title: "Save")
    _ = try observe(app, "saved confirmation", seconds: 15) { shows("Saved.", in: $0) }
    guard NSPasteboard.general.changeCount == initialClipboard else {
        throw SmokeFailure(stage: "clipboard changed")
    }
    print("PASS single asset save; clipboard unchanged")
}

/// Dispatches smoke and AX/keyboard operations while retaining legacy commands.
private func dispatch() {
    let args = CommandLine.arguments
    if args.count >= 2 && args[1] == "save-smoke" {
        let usageText = "Usage: privacy-driver save-smoke <pid> <directory> <basename> <img-NEXT.png|file-NEXT.txt>"
        guard args.count == 6 else { usage(usageText) }
        do {
            try runSaveSmoke(pid: processID(args[2], usageText: usageText),
                             directory: args[3], basename: args[4], assetName: args[5])
        } catch {
            fputs("FAIL \((error as? SmokeFailure)?.stage ?? "save smoke")\n", stderr)
            exit(1)
        }
    } else if args.count >= 2 && args[1] == "fill" {
        let usageText = "Usage: privacy-driver fill <pid> <text>"
        guard args.count == 4 else { usage(usageText) }
        runFill(pid: processID(args[2], usageText: usageText), text: args[3])
    } else if args.count >= 2 && args[1] == "press" {
        let usageText = "Usage: privacy-driver press <pid> <title>"
        guard args.count == 4 else { usage(usageText) }
        let pid = processID(args[2], usageText: usageText)
        runPress(pid: pid, title: args[3])
    } else if args.count >= 2 && args[1] == "wait-text" {
        let usageText = "Usage: privacy-driver wait-text <pid> <text> [seconds 0...60]"
        guard args.count == 4 || args.count == 5 else { usage(usageText) }
        let pid = processID(args[2], usageText: usageText)
        let seconds: Int
        if args.count == 5 {
            guard let parsed = Int(args[4]), (0...60).contains(parsed) else { usage(usageText) }
            seconds = parsed
        } else {
            seconds = 20
        }
        runWaitText(pid: pid, text: args[3], seconds: TimeInterval(seconds))
    } else if args.count >= 2 && args[1] == "dump" {
        let usageText = "Usage: privacy-driver dump <pid> <output-path>"
        guard args.count == 4 else { usage(usageText) }
        runDump(pid: processID(args[2], usageText: usageText), path: args[3])
    } else if args.count >= 2 && args[1] == "panel-goto" {
        let usageText = "Usage: privacy-driver panel-goto <pid> <directory>"
        guard args.count == 4 else { usage(usageText) }
        runPanelGoto(pid: processID(args[2], usageText: usageText), directory: args[3])
    } else if args.count >= 2 && args[1] == "panel-name" {
        let usageText = "Usage: privacy-driver panel-name <pid> <basename>"
        guard args.count == 4 else { usage(usageText) }
        runPanelName(pid: processID(args[2], usageText: usageText), basename: args[3])
    } else if args.count >= 2 && args[1] == "panel-press" {
        let usageText = "Usage: privacy-driver panel-press <pid> <title>"
        guard args.count == 4 else { usage(usageText) }
        runPanelPress(pid: processID(args[2], usageText: usageText), title: args[3])
    } else if args.count >= 2 && args[1] == "panel-cancel" {
        let usageText = "Usage: privacy-driver panel-cancel <pid>"
        guard args.count == 3 else { usage(usageText) }
        runPanelCancel(pid: processID(args[2], usageText: usageText))
    } else if args.count == 2 && args[1] == "preflight" {
        let accessibility = AXIsProcessTrusted()
        let keyboardEventPosting = CGPreflightPostEventAccess()
        guard accessibility && keyboardEventPosting else {
            // The smoke runner forwards this record before reserving an attempt.
            print("FORGETFULCHAT_GUI_PREFLIGHT {\"status\":\"blocked\",\"accessibility\":\(accessibility),\"keyboard_event_posting\":\(keyboardEventPosting)}")
            exit(2)
        }
        print("PASS GUI input permissions")
    } else if args.count == 2 && args[1] == "support-path" {
        // The harness verifies the same Foundation lookup used by FileConfigRepository.
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            exit(2)
        }
        print(support.path)
    } else if args.count == 4, args[1] == "smoke", let pid = Int32(args[2]), pid > 0 {
        do { try runSmoke(pid: pid, evidenceDirectory: args[3]) }
        catch {
            fputs("FAIL \((error as? SmokeFailure)?.stage ?? "GUI smoke")\n", stderr)
            exit(1)
        }
    } else {
        main()
    }
}

dispatch()
