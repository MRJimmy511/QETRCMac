import AppKit
import CoreGraphics
import Foundation

// Read-only window identity + real screenshot evidence. No model/test hooks.
let identifier = CommandLine.arguments[1]
let expectedFile = CommandLine.arguments[2]
let prefix = CommandLine.arguments[3]
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var found = false
for app in apps {
    for window in windows where window[kCGWindowOwnerPID as String] as? Int == Int(app.processIdentifier) {
        let name = window[kCGWindowName as String] as? String ?? ""
        guard name.contains(expectedFile) else { continue }
        found = true
        let id = window[kCGWindowNumber as String] as! Int
        let path = "\(prefix)-\(id).png"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-l\(id)", path]
        try process.run(); process.waitUntilExit()
        print("pid=\(app.processIdentifier) window=\(id) title=\(name) screenshot=\(path) captureExit=\(process.terminationStatus)")
    }
}
if !found { fputs("Expected reference file window not found\n", stderr); exit(2) }
