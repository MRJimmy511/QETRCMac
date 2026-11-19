import AppKit
import ApplicationServices
import CoreGraphics

print("accessibilityTrusted=\(AXIsProcessTrusted())")
print("mouseEventPostingGranted=\(CGPreflightPostEventAccess())")
print("frontmostPID=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)")
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "org.qetrc.s1inspector") {
    print("testPID=\(app.processIdentifier) executable=\(app.executableURL?.path ?? "")")
}
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for w in windows where w[kCGWindowOwnerPID as String] as? Int == 3038 {
    print("windowID=\(w[kCGWindowNumber as String] ?? "") title=\(w[kCGWindowName as String] ?? "") bounds=\(w[kCGWindowBounds as String] ?? "")")
}
