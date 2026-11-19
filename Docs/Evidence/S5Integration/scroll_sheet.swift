import AppKit
import ApplicationServices
func stop(_ reason: String) -> Never { print("REFUSED: \(reason)"); exit(1) }
func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e,name as CFString,&v) == .success ? v : nil }
func descendants(_ e: AXUIElement) -> [AXUIElement] { var queue=[e], result:[AXUIElement]=[]; while !queue.isEmpty && result.count < 5000 { let n=queue.removeFirst();result.append(n);queue += attr(n,"AXChildren") as? [AXUIElement] ?? [] };return result }
guard AXIsProcessTrusted(), CommandLine.arguments.count == 2 else { stop("Authorized AX and expected executable required") }
let apps=NSRunningApplication.runningApplications(withBundleIdentifier:"org.qetrc.s5integration")
guard apps.count == 1, let app=apps.first, app.executableURL?.path == CommandLine.arguments[1] else { stop("Unexpected application identity") }
let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
guard let window=windows.first(where:{attr($0,"AXTitle") as? String == "S5-R1"}) else { stop("Expected test window") }
let sheets=descendants(window).filter { attr($0,"AXRole") as? String == "AXSheet" }
guard sheets.count == 1 else { stop("Expected exactly one actual Sheet") }
let bars=descendants(sheets[0]).filter { attr($0,"AXRole") as? String == "AXScrollBar" && attr($0,"AXOrientation") as? String == "AXVerticalOrientation" }
guard bars.count == 1 else { stop("Vertical Sheet scrollbar not unique") }
let bar=bars[0];var settable=DarwinBoolean(false)
guard AXUIElementIsAttributeSettable(bar,"AXValue" as CFString,&settable) == .success && settable.boolValue else { stop("Native scrollbar not settable") }
let old=attr(bar,"AXValue")
let result=AXUIElementSetAttributeValue(bar,"AXValue" as CFString,NSNumber(value:1.0))
print("pid=\(app.processIdentifier) executable=\(app.executableURL!.path) public AXVerticalScrollBar before=\(String(describing:old)) after=\(String(describing:attr(bar,"AXValue"))) status=\(result.rawValue)")
guard result == .success else { stop("Native scroll refused") }
