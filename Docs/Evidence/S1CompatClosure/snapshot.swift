import Foundation
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let prefix = CommandLine.arguments[2]
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for window in windows where window[kCGWindowOwnerPID as String] as? Int == pid {
    let id = window[kCGWindowNumber as String] as! Int
    let output = "\(prefix)-\(id).png"
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-l\(id)", output]
    try capture.run(); capture.waitUntilExit()
    print(id, window[kCGWindowName as String] ?? "", output, capture.terminationStatus)
}
