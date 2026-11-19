import AppKit
import ApplicationServices
import CoreGraphics

func refuse(_ message: String) -> Never { print("REFUSED: \(message)"); exit(1) }
func attribute(_ element: AXUIElement, _ key: CFString) -> CFTypeRef? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, key, &value)
    return result == .success ? value : nil
}
func string(_ element: AXUIElement, _ key: CFString) -> String { attribute(element, key) as? String ?? "" }
func elements(_ root: AXUIElement) -> [AXUIElement] {
    var queue = [root], result: [AXUIElement] = []
    while !queue.isEmpty && result.count < 2_000 {
        let element = queue.removeFirst(); result.append(element)
        queue += attribute(element, kAXChildrenAttribute as CFString) as? [AXUIElement] ?? []
    }
    return result
}
guard AXIsProcessTrusted() else { refuse("Accessibility not already granted") }
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "org.qetrc.s3integration")
guard apps.count == 1, let app = apps.first,
      app.executableURL?.path == ProcessInfo.processInfo.environment["QETRC_S3_GUI_EXECUTABLE"] else { refuse("Unexpected test executable") }
guard app.activate(options: [.activateAllWindows]) else { refuse("Native activation refused") }
let deadline = Date().addingTimeInterval(2)
while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
}
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { refuse("Wrong frontmost app") }
let axApp = AXUIElementCreateApplication(app.processIdentifier)
let windows = attribute(axApp, kAXWindowsAttribute as CFString) as? [AXUIElement] ?? []
let matches = windows.filter { string($0, kAXTitleAttribute as CFString) == "S3Integration-Seconds" }
guard matches.count == 1, let window = matches.first else { refuse("Expected unique test document") }
let operation = CommandLine.arguments.dropFirst().first ?? "read"
if operation == "capture" {
    guard CommandLine.arguments.count == 3 else { refuse("Expected unique evidence image path") }
    let destination = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL.path
    guard destination.hasPrefix("/Users/jim/QETRCMac/Docs/Evidence/S3Integration/"),
          !FileManager.default.fileExists(atPath: destination) else { refuse("Unsafe or existing evidence path") }
    let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    guard let own = visible.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowName as String] as? String == "S3Integration-Seconds" }),
          let number = own[kCGWindowNumber as String] as? Int else { refuse("No visible owned document window") }
    let capture = Process(); capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-l", String(number), destination]
    try capture.run(); capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { refuse("Native screenshot failed") }
    print("captured pid=\(app.processIdentifier) window=\(number) to \(destination)")
}
if operation == "select" {
    guard CGPreflightPostEventAccess() else { refuse("Mouse posting permission unavailable; no events sent") }
    let targets = elements(window).filter {
        string($0, kAXRoleAttribute as CFString) == "AXStaticText" && string($0, kAXValueAttribute as CFString) == "S3-A"
    }
    guard targets.count == 1, let target = targets.first,
          let rawPosition = attribute(target, kAXPositionAttribute as CFString),
          let rawSize = attribute(target, kAXSizeAttribute as CFString),
          CFGetTypeID(rawPosition) == AXValueGetTypeID(), CFGetTypeID(rawSize) == AXValueGetTypeID() else { refuse("No unique live train row") }
    var position = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position), AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { refuse("No row geometry") }
    let point = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
    let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    guard let cgWindow = visible.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowName as String] as? String == "S3Integration-Seconds" }),
          let dictionary = cgWindow[kCGWindowBounds as String] as? NSDictionary,
          let bounds = CGRect(dictionaryRepresentation: dictionary), bounds.contains(point) else { refuse("Live row is not inside test window") }
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
          let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else { refuse("Could not create native mouse events") }
    down.setIntegerValueField(.mouseEventClickState, value: 1); up.setIntegerValueField(.mouseEventClickState, value: 1)
    down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    print("native mouse select: pid=\(app.processIdentifier) point=\(point) computed from live S3-A static text")
}
let fields = elements(window).filter { string($0, kAXRoleAttribute as CFString) == "AXTextField" }
if operation == "edit" || operation == "edit-departure" {
    guard CommandLine.arguments.count == 4 else { refuse("Expected old and new text") }
    // SwiftUI exposes the number's label as AXTitleUIElement, not AXTitle.
    // The isolated fixture has exactly one text field whose value is S3-A.
    let selected = fields.filter { string($0, kAXValueAttribute as CFString) == "S3-A" }
    guard selected.count == 1 else { refuse("Inspector is not uniquely S3-A") }
    let arrivals = fields.filter { string($0, kAXDescriptionAttribute as CFString) == "到达时刻" || string($0, kAXTitleAttribute as CFString).hasPrefix("到达") }
    let departures = fields.filter { string($0, kAXDescriptionAttribute as CFString) == "出发时刻" || string($0, kAXTitleAttribute as CFString).hasPrefix("出发") }
    let targets = operation == "edit-departure" ? departures : arrivals
    let nextTargets = operation == "edit-departure" ? arrivals : departures
    guard let target = targets.first, let next = nextTargets.first,
          string(target, kAXValueAttribute as CFString) == CommandLine.arguments[2] else { refuse("Unexpected real clock control") }
    guard AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { refuse("Clock focus refused") }
    guard AXUIElementSetAttributeValue(target, kAXValueAttribute as CFString, CommandLine.arguments[3] as CFString) == .success else { refuse("UI clock draft write refused") }
    guard AXUIElementSetAttributeValue(next, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { refuse("UI blur refused") }
    print("edited actual AX clock draft and left focus; no model API used")
}
for field in fields {
    print("field title=\(string(field, kAXTitleAttribute as CFString)) description=\(string(field, kAXDescriptionAttribute as CFString)) value=\(string(field, kAXValueAttribute as CFString))")
}
