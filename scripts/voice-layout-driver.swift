// voice-layout-driver.swift — bounded external Accessibility check of the production chat hosted with synthetic capture.
// It inspects only the supplied test process, never records a microphone or changes the clipboard.
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Proves rendered Voice Mode button count/order without adding a test-control endpoint to the release app.
@main
struct VoiceLayoutDriver {
    /// Inspects one test-owned window and optionally captures only that window after all layout assertions pass.
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 1 || arguments.count == 2, let pid = Int32(arguments[0]), pid > 0, AXIsProcessTrusted() else { exit(1) }
        let app = AXUIElementCreateApplication(pid)
        let expected = ["audio-voice-mode-button", "audio-mute-button", "audio-finish-utterance-button", "audio-pause-button", "audio-chat-voice-picker"]
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        var controls: [String: AXUIElement] = [:]
        repeat {
            controls = elements(in: app)
            if expected.allSatisfy({ controls[$0] != nil }) { break }
            Thread.sleep(forTimeInterval: 0.05)
        } while ProcessInfo.processInfo.systemUptime < deadline
        guard expected.allSatisfy({ controls[$0] != nil }), controls["audio-stop-button"] == nil else { emit(["passed": false, "stage": "controls", "observed_ids": controls.keys.sorted()]); exit(1) }
        let frames = expected.compactMap { controls[$0].flatMap(frame) }
        guard frames.count == expected.count else { emit(["passed": false, "stage": "frames"]); exit(1) }
        let adjacent = (1..<frames.count).allSatisfy { frames[$0 - 1].maxX <= frames[$0].minX + 1 && abs(frames[$0 - 1].midY - frames[$0].midY) < 5 }
        guard adjacent else { emit(["passed": false, "stage": "order"]); exit(1) }
        var screenshot = false
        if arguments.count == 2 {
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            guard let owned = windows.first(where: { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }),
                  let number = owned[kCGWindowNumber as String] as? NSNumber else { exit(1) }
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-l", number.stringValue, arguments[1]]
            capture.standardError = FileHandle.nullDevice
            do { try capture.run(); capture.waitUntilExit(); screenshot = capture.terminationStatus == 0 }
            catch { exit(1) }
            guard screenshot else { exit(1) }
        }
        emit(["passed": true, "one_voice_mode_stop": true, "controls_adjacent_before_voice_picker": true,
              "control_order": expected, "owned_screenshot_written": screenshot])
    }

    /// Reads a single native attribute without logging any text content from the tested chat.
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// Collects stable app-control identifiers with a bounded traversal of this process's actual native tree.
    private static func elements(in root: AXUIElement) -> [String: AXUIElement] {
        var pending = [root]
        var visited = Set<CFHashCode>()
        var result: [String: AXUIElement] = [:]
        while let element = pending.popLast(), visited.count < 10_000 {
            guard visited.insert(CFHash(element)).inserted else { continue }
            if let id = attribute(element, kAXIdentifierAttribute) as? String, id.hasPrefix("audio-") { result[id] = element }
            for name in [kAXChildrenAttribute, kAXWindowsAttribute] {
                if let children = attribute(element, name) as? [AXUIElement] { pending.append(contentsOf: children) }
            }
        }
        return result
    }

    /// Combines the real on-screen position and size used for user pointer interaction.
    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    /// Writes only layout metadata and boolean outcomes as a single bounded JSON object.
    private static func emit(_ value: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) { print(text) }
    }
}
