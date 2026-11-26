// smoke-bundle.swift — launch an extracted app through LaunchServices and verify clean normal termination.
// It creates its own app instance, never sends requests, and never touches another running instance.
import AppKit
import Foundation
import Darwin

/// Runs the main loop until a deadline so native launch/termination callbacks can be delivered.
func waitUntil(_ deadline: Date, condition: () -> Bool) -> Bool {
    while !condition(), Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return condition()
}

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: swift smoke-bundle.swift /path/to/ForgetfulChat.app /path/to/temporary-home\n", stderr)
    exit(2)
}
let bundle = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let temporaryHome = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL
guard bundle.pathExtension == "app", FileManager.default.fileExists(atPath: bundle.path) else {
    fputs("App bundle is missing.\n", stderr)
    exit(2)
}
let configuration = NSWorkspace.OpenConfiguration()
configuration.createsNewApplicationInstance = true
configuration.activates = false
var homeIsDirectory = ObjCBool(false)
guard FileManager.default.fileExists(atPath: temporaryHome.path, isDirectory: &homeIsDirectory), homeIsDirectory.boolValue else {
    fputs("Temporary home must be an existing directory.\n", stderr)
    exit(2)
}
configuration.environment = ["HOME": temporaryHome.path, "CFFIXED_USER_HOME": temporaryHome.path]
var launchedApplication: NSRunningApplication?
var completed = false
var launchError: Error?
NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { app, error in
    DispatchQueue.main.async {
        launchedApplication = app
        launchError = error
        completed = true
    }
}
guard waitUntil(Date().addingTimeInterval(15), condition: { completed }),
      launchError == nil, let application = launchedApplication else {
    let detail = launchError.map { ": \($0.localizedDescription)" } ?? ""
    fputs("LaunchServices did not launch the extracted app\(detail).\n", stderr)
    exit(1)
}
let expectedBundleID = "fm.sergey.ForgetfulChat"
let extractedBundle = Bundle(url: bundle)
let buildLabel = extractedBundle?.object(forInfoDictionaryKey: "FCBuildLabel") as? String ?? "unknown"
guard application.bundleIdentifier == expectedBundleID,
      application.bundleURL?.standardizedFileURL == bundle else {
    _ = application.terminate()
    fputs("LaunchServices started an unexpected app instance.\n", stderr)
    exit(1)
}
let prematurelyTerminated = waitUntil(Date().addingTimeInterval(5), condition: { application.isTerminated })
guard !prematurelyTerminated else {
    fputs("Extracted app exited during the five-second liveness check.\n", stderr)
    exit(1)
}
guard application.terminate(), waitUntil(Date().addingTimeInterval(10), condition: { application.isTerminated }) else {
    // Cleanup targets only the instance this helper created; forced cleanup never counts as a pass.
    _ = application.forceTerminate()
    fputs("Extracted app did not terminate normally.\n", stderr)
    exit(1)
}
print("PASS: bundle=\(application.bundleIdentifier ?? "unknown") build=\(buildLabel) pid=\(application.processIdentifier) path=extracted-bundle")
print("PASS: extracted app launched through LaunchServices, stayed alive five seconds, and terminated normally.")
