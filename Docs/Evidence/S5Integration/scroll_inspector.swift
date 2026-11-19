import AppKit
import ApplicationServices
func stop(_ message:String)->Never {print("REFUSED: \(message)");exit(1)}
func attr(_ e:AXUIElement,_ n:String)->CFTypeRef? {var v:CFTypeRef?;return AXUIElementCopyAttributeValue(e,n as CFString,&v) == .success ? v:nil}
func nodes(_ e:AXUIElement)->[AXUIElement] {var q=[e],r:[AXUIElement]=[];while !q.isEmpty && r.count<5000 {let n=q.removeFirst();r.append(n);q += attr(n,"AXChildren") as? [AXUIElement] ?? []};return r}
guard AXIsProcessTrusted(),CommandLine.arguments.count==4,let fraction=Double(CommandLine.arguments[3]),(0...1).contains(fraction) else {stop("Authorized read/scroll arguments required")}
let apps=NSRunningApplication.runningApplications(withBundleIdentifier:"org.qetrc.s5integration")
guard apps.count==1,let app=apps.first,app.executableURL?.path==CommandLine.arguments[1] else {stop("Wrong test process")}
let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
guard let window=windows.first(where:{attr($0,"AXTitle") as? String=="S5-R1"}) else {stop("No test window")}
let label=CommandLine.arguments[2]
let areas=nodes(window).filter { area in
    attr(area,"AXRole") as? String=="AXScrollArea" && nodes(area).contains { e in
        (attr(e,"AXRole") as? String=="AXTextField" && attr(e,"AXValue") as? String==label) ||
        (attr(e,"AXRole") as? String=="AXHeading" && attr(e,"AXDescription") as? String=="区间运行统计")
    }
}
guard areas.count==1 else {stop("Inspector not uniquely identified from live controls")}
let bars=nodes(areas[0]).filter {attr($0,"AXRole") as? String=="AXScrollBar" && attr($0,"AXOrientation") as? String=="AXVerticalOrientation"}
guard bars.count==1 else {stop("Inspector vertical scrollbar not unique")}
var settable=DarwinBoolean(false)
guard AXUIElementIsAttributeSettable(bars[0],"AXValue" as CFString,&settable) == .success && settable.boolValue else {stop("Native scrolling unavailable")}
let old=attr(bars[0],"AXValue"),result=AXUIElementSetAttributeValue(bars[0],"AXValue" as CFString,NSNumber(value:fraction))
print("pid=\(app.processIdentifier) selected=\(label) native Inspector scroll old=\(String(describing:old)) new=\(String(describing:attr(bars[0],"AXValue"))) status=\(result.rawValue)")
guard result == .success else {stop("Native scroll refused")}
