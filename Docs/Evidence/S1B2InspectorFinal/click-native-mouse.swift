// Public, already-authorized mouse event only. No AX selection/model mutation.
import AppKit
import ApplicationServices
import CoreGraphics

func stop(_ message: String) -> Never {
    print("REFUSED: \(message)")
    exit(1)
}
guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
    stop("Required existing permission unavailable; no permission request or event sent")
}
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "org.qetrc.s1inspector")
guard apps.count == 1, let app = apps.first, app.processIdentifier == 3038 else {
    stop("Unexpected test process")
}
guard app.activate(options: [.activateAllWindows]) else { stop("Activation refused") }
let deadline = Date().addingTimeInterval(2)
while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
}
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
    stop("Test process did not become frontmost")
}
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
guard let w = windows.first(where: {
    $0[kCGWindowOwnerPID as String] as? Int == 3038 && $0[kCGWindowNumber as String] as? Int == 14893
}), w[kCGWindowName as String] as? String == "达成单线",
let bounds = w[kCGWindowBounds as String] as? [String: Any],
bounds["X"] as? Int == 720, bounds["Y"] as? Int == 321,
bounds["Width"] as? Int == 1120, bounds["Height"] as? Int == 772 else {
    stop("Visible window identity or previously verified geometry changed")
}
let point = CGPoint(x: 800, y: 997.5) // Screenshot + AX agree this is inside 新车次, not an edit control.
guard let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
      let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
      let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
    stop("Could not create public mouse events")
}
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == 3038 else { stop("Focus changed before click") }
down.setIntegerValueField(.mouseEventClickState, value: 1)
up.setIntegerValueField(.mouseEventClickState, value: 1)
move.post(tap: .cghidEventTap)
down.post(tap: .cghidEventTap)
up.post(tap: .cghidEventTap)
print("posted exactly one ordinary mouse click: pid=3038 window=14893 target=新车次 x=800 y=997.5")
