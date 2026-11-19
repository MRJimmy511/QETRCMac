import AppKit
import ApplicationServices
import CoreGraphics

func stop(_ message: String) -> Never { print("REFUSED: \(message)"); exit(1) }
func attr(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?; let r = AXUIElementCopyAttributeValue(e, key as CFString, &v)
    return r == .success ? v : nil
}
func text(_ e: AXUIElement, _ key: String) -> String { attr(e, key) as? String ?? "" }
func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
func nodes(_ e: AXUIElement, _ path: String = "0") -> [(String, AXUIElement)] {
    var queue = [(path, e)], result: [(String, AXUIElement)] = []
    while !queue.isEmpty && result.count < 5000 {
        let n = queue.removeFirst(); result.append(n)
        queue += children(n.1).enumerated().map { (n.0 + "/" + String($0.offset), $0.element) }
    }
    return result
}
guard AXIsProcessTrusted() else { stop("Accessibility not already authorized; no events sent") }
let env = ProcessInfo.processInfo.environment
let applications = NSRunningApplication.runningApplications(withBundleIdentifier: "org.qetrc.s6integration")
guard applications.count == 1, let app = applications.first,
      app.executableURL?.path == env["QETRC_S6_GUI_EXECUTABLE"] else { stop("Unexpected or duplicate test executable") }
let operation = CommandLine.arguments.dropFirst().first ?? "read"
if operation == "press-dialog-owned" {
    guard CommandLine.arguments.count == 5 else { stop("Expected exact dialog title, role and label") }
    let ax=AXUIElementCreateApplication(app.processIdentifier)
    let windows=attr(ax,"AXWindows") as? [AXUIElement] ?? []
    let matches=windows.filter { text($0,"AXTitle") == CommandLine.arguments[2] }
    guard matches.count == 1,let dialog=matches.first else { stop("Owned native dialog not unique") }
    let controls=nodes(dialog).map(\.1).filter { text($0,"AXRole") == CommandLine.arguments[3] && [text($0,"AXTitle"),text($0,"AXDescription")].contains(CommandLine.arguments[4]) }
    guard controls.count == 1,let control=controls.first,(attr(control,"AXEnabled") as? Bool) != false else { stop("Inspected native dialog control not uniquely enabled") }
    let result=AXUIElementPerformAction(control,"AXPress" as CFString)
    print("Actual owned native dialog=\(CommandLine.arguments[2]) control=\(CommandLine.arguments[4]) AXPress=\(result.rawValue)")
    guard result == .success else { stop("Native dialog control refused") }
    exit(0)
}
if operation == "press-app-path-owned" {
    guard CommandLine.arguments.count == 5 else { stop("Expected inspected app path/title/ancestor") }
    if !app.isActive { _=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3)) }
    guard app.isActive else { stop("Owned application did not activate") }
    let tree=nodes(AXUIElementCreateApplication(app.processIdentifier)),path=CommandLine.arguments[2]
    guard let e=tree.first(where:{$0.0==path})?.1,text(e,"AXRole")=="AXMenuItem",text(e,"AXTitle")==CommandLine.arguments[3],(attr(e,"AXEnabled") as? Bool) != false,
          tree.contains(where:{ path.hasPrefix($0.0+"/") && text($0.1,"AXTitle")==CommandLine.arguments[4] }) else { stop("Live menu identity or ancestor changed") }
    let result=AXUIElementPerformAction(e,"AXPress" as CFString)
    print("Actual app menu path=\(path) title=\(CommandLine.arguments[3]) ancestor=\(CommandLine.arguments[4]) result=\(result.rawValue)")
    exit(result == .success ? 0 : 1)
}
if operation == "owned-key" {
    guard CommandLine.arguments.count==3 else { stop("Expected controlled key") }
    if !app.isActive { _=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3)) }
    guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier,CGPreflightPostEventAccess() else { stop("Owned foreground event permission unavailable") }
    let key:CGKeyCode,flags:CGEventFlags
    switch CommandLine.arguments[2] {
    case "folder":key=5;flags=[.maskCommand,.maskShift]
    case "return":key=36;flags=[]
    case "escape":key=53;flags=[]
    case "tab":key=48;flags=[]
    default:stop("Unsupported key")
    }
    for down in [true,false] {
        guard let e=CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:down) else {stop("Event unavailable")}
        e.flags=flags;e.post(tap:.cghidEventTap)
    }
    print("Normal foreground key=\(CommandLine.arguments[2]) pid=\(app.processIdentifier)");exit(0)
}
if operation == "set-owned-slider" {
    guard CommandLine.arguments.count==4,let value=Double(CommandLine.arguments[3]) else {stop("Expected inspected slider path and value")}
    let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    guard let window=windows.first(where:{text($0,"AXTitle")=="S5-R1"}),let slider=nodes(window).first(where:{$0.0==CommandLine.arguments[2]})?.1,text(slider,"AXRole")=="AXSlider",
          let low=attr(slider,"AXMinValue") as? NSNumber,let high=attr(slider,"AXMaxValue") as? NSNumber,value>=low.doubleValue,value<=high.doubleValue else {stop("Slider identity/range unavailable")}
    let before=attr(slider,"AXValue") as? NSNumber
    let result=AXUIElementSetAttributeValue(slider,"AXValue" as CFString,NSNumber(value:value))
    RunLoop.current.run(until:Date().addingTimeInterval(0.2))
    print("Native slider before=\(String(describing:before)) request=\(value) after=\(String(describing:attr(slider,"AXValue"))) status=\(result.rawValue)")
    exit(result == .success ? 0 : 1)
}
if operation == "inspect-element-owned" {
    guard CommandLine.arguments.count==4 else {stop("Expected exact window and live path")}
    let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    guard let w=windows.first(where:{text($0,"AXTitle")==CommandLine.arguments[2]}),let e=nodes(w).first(where:{$0.0==CommandLine.arguments[3]})?.1 else {stop("Owned live element not found")}
    var names:CFArray?,actions:CFArray?
    print("attributes status=\(AXUIElementCopyAttributeNames(e,&names).rawValue) actions status=\(AXUIElementCopyActionNames(e,&actions).rawValue)")
    for name in names as? [String] ?? [] {print("\(name)=\(String(describing:attr(e,name)))")}
    print("actions=\(String(describing:actions))")
    exit(0)
}
if operation == "save-png-in-evidence" {
    if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3))}
    guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else {stop("Owned Save application not active")}
    guard CommandLine.arguments.count==4 else {stop("Expected observed original filename and new evidence basename")}
    let originalName=CommandLine.arguments[2],newName=CommandLine.arguments[3]
    guard ["默认运行图.png","默认运行图.pdf","默认运行图-view.png","默认运行图-view.pdf","默认运行图-分页.pdf"].contains(originalName),
          newName.hasPrefix("round07-native-"),!newName.contains("/"),!newName.contains("..") else {stop("Unexpected evidence filename")}
    let destination="/Users/jim/QETRCMac/AA-QETRC-S6-OnlyTest-0rjl5dn2/"+newName
    guard !FileManager.default.fileExists(atPath:destination) else {stop("Evidence output already exists")}
    func dialog()->AXUIElement {
        let ws=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
        let found=ws.filter{text($0,"AXTitle")=="Save"}
        guard found.count==1,let w=found.first else {stop("Native Save dialog not unique")};return w
    }
    func whereName()->String {
        nodes(dialog()).map(\.1).filter{text($0,"AXRole")=="AXPopUpButton" && text($0,"AXTitle")=="Where:"}.map{text($0,"AXValue")}.first ?? ""
    }
    func click(_ element:AXUIElement,count:Int) {
        if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.2))}
        guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier,CGPreflightPostEventAccess(),
              let rp=attr(element,"AXPosition"),let rs=attr(element,"AXSize"),CFGetTypeID(rp)==AXValueGetTypeID(),CFGetTypeID(rs)==AXValueGetTypeID() else {stop("Owned live directory geometry/focus unavailable")}
        var p=CGPoint.zero,size=CGSize.zero
        guard AXValueGetValue(rp as! AXValue,.cgPoint,&p),AXValueGetValue(rs as! AXValue,.cgSize,&size),size.width>0,size.height>0 else {stop("Directory geometry unavailable")}
        p.x+=size.width/2;p.y+=size.height/2
        let visible=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let hit=visible.first {row in guard (row[kCGWindowLayer as String] as? Int)==0,let d=row[kCGWindowBounds as String] as? NSDictionary,let rect=CGRect(dictionaryRepresentation:d) else{return false};return rect.contains(p)}
        guard let hit,hit[kCGWindowOwnerPID as String] as? pid_t==app.processIdentifier,hit[kCGWindowName as String] as? String=="Save" else {stop("Directory row obscured; no click sent")}
        for n in 1...count {
            for kind in [CGEventType.leftMouseDown,.leftMouseUp] {
                guard let ev=CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:p,mouseButton:.left) else {stop("Mouse event unavailable")}
                ev.setIntegerValueField(.mouseEventClickState,value:Int64(n));ev.post(tap:.cghidEventTap)
                RunLoop.current.run(until:Date().addingTimeInterval(0.05))
            }
        }
    }
    for (index,name) in ["jim","QETRCMac","AA-QETRC-S6-OnlyTest-0rjl5dn2"].enumerated() {
        let candidates=nodes(dialog()).map(\.1).filter{["AXStaticText","AXTextField"].contains(text($0,"AXRole")) && text($0,"AXValue")==name}
        guard candidates.count==1,let e=candidates.first else {stop("Live directory \(name) not uniquely visible")}
        click(e,count:index==0 ? 1 : 2)
        let end=Date().addingTimeInterval(2)
        while whereName() != name && Date()<end {RunLoop.current.run(until:Date().addingTimeInterval(0.05))}
        print("Native directory requested=\(name) actual=\(whereName())")
        guard whereName()==name else {stop("Directory navigation did not complete")}
    }
    let fields=nodes(dialog()).map(\.1).filter{text($0,"AXRole")=="AXTextField" && text($0,"AXValue")==originalName}
    guard fields.count==1,let field=fields.first,AXUIElementSetAttributeValue(field,"AXValue" as CFString,newName as CFString) == .success else {stop("Native filename field not editable")}
    print("Actual directory=\(whereName()), filename=\(text(field,"AXValue"))")
    let save=nodes(dialog()).map(\.1).filter{text($0,"AXRole")=="AXButton" && text($0,"AXTitle")=="Save"}
    guard save.count==1,let button=save.first,whereName()=="AA-QETRC-S6-OnlyTest-0rjl5dn2",text(field,"AXValue")==newName else {stop("Save target not confirmed")}
    let result=AXUIElementPerformAction(button,"AXPress" as CFString)
    print("Actual native Save press=\(result.rawValue)");exit(result == .success ? 0 : 1)
}
if operation == "inspect-save-target" {
    if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3))}
    let ws=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    guard let w=ws.first(where:{text($0,"AXTitle")=="Save"}) else {stop("No owned Save dialog")}
    let items=nodes(w).map(\.1).filter{["AXStaticText","AXTextField"].contains(text($0,"AXRole")) && text($0,"AXValue")=="jim"}
    print("matching home rows=\(items.count)")
    for e in items {
        guard let rp=attr(e,"AXPosition"),let rs=attr(e,"AXSize") else {continue}
        var p=CGPoint.zero,size=CGSize.zero
        guard AXValueGetValue(rp as! AXValue,.cgPoint,&p),AXValueGetValue(rs as! AXValue,.cgSize,&size) else {continue}
        print("AX position=\(p) size=\(size)")
        p.x+=size.width/2;p.y+=size.height/2
        let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        for row in windows {
            guard (row[kCGWindowLayer as String] as? Int)==0,let d=row[kCGWindowBounds as String] as? NSDictionary,let rect=CGRect(dictionaryRepresentation:d),rect.contains(p) else {continue}
            let owned=(row[kCGWindowOwnerPID as String] as? pid_t)==app.processIdentifier
            print("point=\(p) first ownerPID=\(row[kCGWindowOwnerPID as String] ?? -1) owned=\(owned) ownedTitle=\(owned ? row[kCGWindowName as String] as? String ?? "nil" : "not-recorded") bounds=\(rect)");break
        }
    }
    exit(0)
}
if operation == "raise-dialog-owned" {
    guard CommandLine.arguments.count==3 else {stop("Expected exact native dialog title")}
    if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3))}
    let ws=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    let matches=ws.filter{text($0,"AXTitle")==CommandLine.arguments[2]}
    guard matches.count==1,let w=matches.first else {stop("Owned native dialog not unique")}
    let status=AXUIElementPerformAction(w,"AXRaise" as CFString)
    print("Public native dialog AXRaise title=\(CommandLine.arguments[2]) status=\(status.rawValue)")
    exit(status == .success ? 0 : 1)
}
if operation == "place-save-unobscured" {
    if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3))}
    let ws=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    let found=ws.filter{text($0,"AXTitle")=="Save"}
    guard found.count==1,let w=found.first else {stop("Owned Save panel not unique")}
    var small=CGSize(width:820,height:560)
    if let value=AXValueCreate(.cgSize,&small) {print("Native panel resize status=\(AXUIElementSetAttributeValue(w,"AXSize" as CFString,value).rawValue)")}
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    guard let rs=attr(w,"AXSize") else {stop("Panel size unavailable")}
    var size=CGSize.zero
    guard AXValueGetValue(rs as! AXValue,.cgSize,&size),size.width>0,size.height>0 else {stop("Invalid panel size")}
    let screen=CGDisplayBounds(CGMainDisplayID())
    let visible=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    guard let index=visible.firstIndex(where:{$0[kCGWindowOwnerPID as String] as? pid_t==app.processIdentifier && $0[kCGWindowName as String] as? String=="Save"}) else {stop("Native panel not independently visible in CG list")}
    let obstacles=visible.enumerated().compactMap {entry->CGRect? in
        let row=entry.element
        guard entry.offset<index || row[kCGWindowOwnerPID as String] as? pid_t == 89394 else {return nil}
        guard (row[kCGWindowLayer as String] as? Int)==0,row[kCGWindowOwnerPID as String] as? pid_t != app.processIdentifier,
              let d=row[kCGWindowBounds as String] as? NSDictionary else {return nil}
        return CGRect(dictionaryRepresentation:d)
    }
    print("Display=\(screen), native panel size=\(size), observed/persistent obstacle count=\(obstacles.count)")
    guard screen.width>=size.width+20,screen.height>=size.height+20 else {stop("Native panel cannot fit visible display")}
    var position:CGPoint?
    for yi in stride(from:10,through:0,by:-1) {for xi in 0...10 where position == nil {
        let point=CGPoint(x:screen.minX+10+(screen.width-size.width-20)*CGFloat(xi)/10,y:screen.minY+10+(screen.height-size.height-20)*CGFloat(yi)/10)
        let rect=CGRect(origin:point,size:size).insetBy(dx:-2,dy:-2)
        if obstacles.allSatisfy({!$0.intersects(rect)}) {position=point}
    }}
    guard var point=position,let value=AXValueCreate(.cgPoint,&point) else {stop("No fully unobscured panel placement; other apps untouched")}
    let status=AXUIElementSetAttributeValue(w,"AXPosition" as CFString,value)
    print("Public native panel move=\(point) status=\(status.rawValue)")
    guard status == .success else {stop("Native panel move refused")};exit(0)
}
if operation == "type-search-owned" {
    guard CommandLine.arguments.count==3,CGPreflightPostEventAccess() else {stop("Expected query and public event authorization")}
    if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.3))}
    guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else {stop("Owned foreground unavailable")}
    let ax=AXUIElementCreateApplication(app.processIdentifier)
    let windows=attr(ax,"AXWindows") as? [AXUIElement] ?? []
    guard let w=windows.first(where:{text($0,"AXRole")=="AXWindow" && text($0,"AXTitle")=="S5-R1"}) else {stop("Owned typed window unavailable")}
    let fields=nodes(w).map(\.1).filter{text($0,"AXRole")=="AXTextField" && (text($0,"AXSubrole")=="AXSearchField" || text($0,"AXPlaceholderValue")=="搜索车次或类型")}
    guard fields.count==1,let field=fields.first else {stop("Search not unique")}
    let focus=AXUIElementSetAttributeValue(field,"AXFocused" as CFString,kCFBooleanTrue)
    RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    guard focus == .success,let focused=attr(ax,"AXFocusedUIElement"),CFEqual(focused,field) else {stop("Search focus not confirmed")}
    func send(_ code:CGKeyCode,_ flags:CGEventFlags=[],_ value:String?=nil) {
        guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else {stop("Focus changed before input")}
        for down in [true,false] {
            guard let event=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down) else {stop("No key event")}
            event.flags=flags
            if let value=value {let units=Array(value.utf16);units.withUnsafeBufferPointer{event.keyboardSetUnicodeString(stringLength:units.count,unicodeString:$0.baseAddress!)}}
            event.post(tap:.cghidEventTap)
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    }
    send(0,[.maskCommand]);send(51)
    if !CommandLine.arguments[2].isEmpty {send(0,[],CommandLine.arguments[2])}
    send(36)
    print("Actual focused search keyboard input=\(text(field,"AXValue"))")
    guard text(field,"AXValue")==CommandLine.arguments[2] else {stop("Search input readback differs")}
    exit(0)
}
if operation == "scroll-owned" {
 guard CommandLine.arguments.count==5,let value=Double(CommandLine.arguments[4]),value>=0,value<=1 else {stop("Expected inspected path orientation and bounded value")}
 guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else {stop("Owned foreground unavailable")}
 let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
 guard let w=windows.first(where:{text($0,"AXRole")=="AXWindow" && text($0,"AXTitle")=="S5-R1"}),let bar=nodes(w).first(where:{$0.0==CommandLine.arguments[2]})?.1,text(bar,"AXRole")=="AXScrollBar",text(bar,"AXOrientation")==CommandLine.arguments[3] else {stop("Live scrollbar identity changed")}
 var settable=DarwinBoolean(false)
 guard AXUIElementIsAttributeSettable(bar,"AXValue" as CFString,&settable) == .success,settable.boolValue else {stop("Scroll value not settable")}
 let before=attr(bar,"AXValue")
 let result=AXUIElementSetAttributeValue(bar,"AXValue" as CFString,NSNumber(value:value))
 RunLoop.current.run(until:Date().addingTimeInterval(0.2))
 print("Actual scrollbar orientation=\(CommandLine.arguments[3]) before=\(String(describing:before)) requested=\(value) after=\(String(describing:attr(bar,"AXValue"))) status=\(result.rawValue)")
 guard result == .success else {stop("Native scroll refused")};exit(0)
}
if operation == "inspect-named-window" {
 guard CommandLine.arguments.count==3,["S5-R1","S6-R2"].contains(CommandLine.arguments[2]) else {stop("Unapproved test title")}
 if !app.isActive {_=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.2))}
 let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
 print("Actual window titles=\(windows.map{text($0,"AXTitle")})")
 let found=windows.filter{text($0,"AXRole")=="AXWindow" && text($0,"AXTitle")==CommandLine.arguments[2]}
 guard found.count==1,let w=found.first else {stop("Owned test window not unique")}
 for (path,e) in nodes(w) {print("\(path) role=\(text(e,"AXRole")) title=\(text(e,"AXTitle")) description=\(text(e,"AXDescription")) value=\(text(e,"AXValue"))")};exit(0)
}
if operation == "resize-owned" {
    guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else {stop("Owned foreground unavailable")}
    let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    guard let w=windows.first(where:{text($0,"AXRole")=="AXWindow" && text($0,"AXTitle")=="S5-R1"}),let raw=attr(w,"AXSize"),let pos=attr(w,"AXPosition") else {stop("Owned geometry unavailable")}
    var size=CGSize.zero,point=CGPoint.zero
    guard AXValueGetValue(raw as! AXValue,.cgSize,&size),AXValueGetValue(pos as! AXValue,.cgPoint,&point) else {stop("Geometry types unavailable")}
    let before=size;size.width+=100;size.height-=80
    let screen=CGDisplayBounds(CGMainDisplayID())
    guard size.width>=900,size.height>=650,screen.contains(CGRect(origin:point,size:size)),let value=AXValueCreate(.cgSize,&size) else {stop("Bounded resize cannot fit")}
    let status=AXUIElementSetAttributeValue(w,"AXSize" as CFString,value)
    print("Actual owned resize before=\(before) requested=\(size) status=\(status.rawValue)")
    guard status == .success else {stop("Public resize refused")};exit(0)
}
if operation == "set-search-owned" {
    guard CommandLine.arguments.count==3 else {stop("Expected search query")}
    let ws=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
    guard let w=ws.first(where:{text($0,"AXTitle")=="S5-R1"}) else {stop("Owned window unavailable")}
    let fields=nodes(w).map(\.1).filter{text($0,"AXRole")=="AXTextField" && (text($0,"AXSubrole")=="AXSearchField" || text($0,"AXPlaceholderValue")=="搜索车次或类型")}
    guard fields.count==1,let field=fields.first else {stop("Native search field not unique")}
    var settable=DarwinBoolean(false)
    guard AXUIElementIsAttributeSettable(field,"AXValue" as CFString,&settable) == .success,settable.boolValue else {stop("Native search value not settable")}
    let result=AXUIElementSetAttributeValue(field,"AXValue" as CFString,CommandLine.arguments[2] as CFString)
    print("Actual native search value=\(text(field,"AXValue")) status=\(result.rawValue)")
    exit(result == .success ? 0 : 1)
}
if operation == "inspect-controls-active" {
    if !app.isActive {_=app.activate(options:[.activateAllWindows])}
    let end=Date().addingTimeInterval(2)
    var found:[AXUIElement]=[]
    repeat {
        let windows=attr(AXUIElementCreateApplication(app.processIdentifier),"AXWindows") as? [AXUIElement] ?? []
        found=windows.filter{text($0,"AXRole")=="AXWindow" && text($0,"AXTitle")=="S5-R1"}
        if app.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier && found.count==1 {break}
        RunLoop.current.run(until:Date().addingTimeInterval(0.05))
    } while Date()<end
    guard app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier,found.count==1,let window=found.first else {stop("Owned foreground typed window unavailable")}
    print("trusted=\(AXIsProcessTrusted()) pid=\(app.processIdentifier) active=\(app.isActive) title=\(text(window,"AXTitle"))")
    for (path,e) in nodes(window) {print("\(path) role=\(text(e,"AXRole")) title=\(text(e,"AXTitle")) description=\(text(e,"AXDescription")) value=\(text(e,"AXValue"))")}
    exit(0)
}
if operation == "capture-dialog-owned" {
    guard CommandLine.arguments.count==4 else {stop("Expected inspected dialog title and new screenshot path")}
    let title=CommandLine.arguments[2],destination=CommandLine.arguments[3]
    guard destination.hasPrefix("/Users/jim/QETRCMac/Docs/Evidence/S6Integration/GUI/"),!FileManager.default.fileExists(atPath:destination) else {stop("Unsafe screenshot path")}
    let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    let matches=list.filter{$0[kCGWindowOwnerPID as String] as? pid_t==app.processIdentifier && $0[kCGWindowName as String] as? String==title}
    guard matches.count==1,let number=matches.first?[kCGWindowNumber as String] as? Int else {stop("Owned dialog not uniquely visible")}
    let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture");process.arguments=["-x","-l",String(number),destination]
    try process.run();process.waitUntilExit();print("Native dialog capture=\(title) window=\(number) status=\(process.terminationStatus)")
    exit(process.terminationStatus)
}
if operation == "activate-owned" {
    let result=app.activate(options:[.activateAllWindows])
    print("public NSRunningApplication.activate result=\(result)")
    RunLoop.current.run(until:Date().addingTimeInterval(0.3))
    print("active=\(app.isActive) frontmost=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)")
    exit(app.isActive ? 0 : 1)
}

if ["inspect","inspect-controls","inspect-app","raise","press-owned","press-owned-path","press-command","set-owned","quit-owned","capture-owned","click-row-owned","choose-owned-menu","select-owned-row","drag-scene-point"].contains(operation) {
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    var raw: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(ax, "AXWindows" as CFString, &raw)
    let windows = raw as? [AXUIElement] ?? []
    print("trusted=\(AXIsProcessTrusted()) eventAccess=\(CGPreflightPostEventAccess()) pid=\(app.processIdentifier) active=\(app.isActive) terminated=\(app.isTerminated) policy=\(app.activationPolicy.rawValue) frontmostPID=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1) AXWindowsStatus=\(status.rawValue)")
    for window in windows {
        print("title=\(text(window,"AXTitle")) document=\(text(window,"AXDocument"))")
        if operation == "inspect-controls" {
            for (path,e) in nodes(window) { print("\(path) role=\(text(e,"AXRole")) title=\(text(e,"AXTitle")) description=\(text(e,"AXDescription")) value=\(text(e,"AXValue"))") }
        }
    }
    if operation == "inspect-app" {
        for (path,e) in nodes(ax) { print("\(path) role=\(text(e,"AXRole")) title=\(text(e,"AXTitle")) description=\(text(e,"AXDescription")) value=\(text(e,"AXValue")) enabled=\(attr(e,"AXEnabled") as? Bool ?? true)") }
    }
    if operation == "choose-owned-menu" {
        guard CommandLine.arguments.count == 4, let window = windows.first(where: { text($0,"AXTitle") == "S5-R1" }) else { stop("Owned window/menu arguments unavailable") }
        let menuName = CommandLine.arguments[2], itemName = CommandLine.arguments[3]
        let menus = nodes(window).map(\.1).filter { text($0,"AXRole") == "AXMenuButton" && text($0,"AXTitle") == menuName }
        guard menus.count == 1, let menu = menus.first, (attr(menu,"AXEnabled") as? Bool) != false else { stop("Live owned menu not unique/enabled") }
        let opened = AXUIElementPerformAction(menu,"AXPress" as CFString)
        print("public owned menu open=\(menuName) status=\(opened.rawValue)")
        guard opened == .success else { stop("Menu opening refused") }
        let deadline = Date().addingTimeInterval(0.8)
        var found: [AXUIElement] = []
        repeat {
            found = nodes(menu).map(\.1).filter { text($0,"AXRole") == "AXMenuItem" && text($0,"AXTitle") == itemName }
            if !found.isEmpty { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        guard found.count == 1, let item = found.first, (attr(item,"AXEnabled") as? Bool) != false else { stop("Actual child item not unique/enabled") }
        let result = AXUIElementPerformAction(item,"AXPress" as CFString)
        print("public owned child menu item=\(itemName) status=\(result.rawValue)")
        guard result == .success else { stop("Actual menu choice refused") }
    }
    if operation == "select-owned-row" {
        guard CommandLine.arguments.count == 3, let window = windows.first(where: { text($0,"AXTitle") == "S5-R1" }) else { stop("Owned row selection unavailable") }
        let label = CommandLine.arguments[2]
        let matches = nodes(window).map(\.1).filter { row in
            text(row,"AXRole") == "AXRow" && nodes(row).contains { text($0.1,"AXRole") == "AXStaticText" && text($0.1,"AXValue") == label }
        }
        guard matches.count == 1, let row = matches.first else { stop("Live row identity not unique") }
        var settable = DarwinBoolean(false)
        let capability = AXUIElementIsAttributeSettable(row,"AXSelected" as CFString,&settable)
        guard capability == .success && settable.boolValue else { stop("Native row selection is not settable") }
        let result = AXUIElementSetAttributeValue(row,"AXSelected" as CFString,kCFBooleanTrue)
        print("public AX row selection label=\(label) result=\(result.rawValue)")
        guard result == .success else { stop("Native row selection refused") }
    }
    if operation == "raise" {
        let matches = windows.filter { text($0,"AXTitle") == "S5-R1" }
        guard matches.count == 1,let window = matches.first else { stop("Unexpected test window") }
        let result = AXUIElementPerformAction(window,"AXRaise" as CFString)
        print("public AXRaise status=\(result.rawValue)")
        guard result == .success else { stop("Window raise refused") }
    }
    if operation == "press-owned" {
        guard CommandLine.arguments.count == 3 else { stop("Expected inspected control label") }
        let matches = windows.filter { text($0,"AXTitle") == "S5-R1" }
        guard matches.count == 1,let window = matches.first else { stop("Unexpected test window") }
        let name = CommandLine.arguments[2]
        let controls = nodes(window).map(\.1).filter {
            text($0,"AXRole") == "AXButton" && [text($0,"AXTitle"),text($0,"AXDescription")].contains(name)
        }
        guard controls.count == 1,let control = controls.first,(attr(control,"AXEnabled") as? Bool) != false else { stop("Inspected button not unique/enabled") }
        let result = AXUIElementPerformAction(control,"AXPress" as CFString)
        print("public AXPress exact owned button=\(name) status=\(result.rawValue)")
        guard result == .success else { stop("Public button action refused") }
    }
    if operation == "press-owned-path" {
        guard CommandLine.arguments.count == 4 else { stop("Expected inspected path and label") }
        guard let window=windows.first(where:{text($0,"AXTitle")=="S5-R1"}),
              let control=nodes(window).first(where:{$0.0==CommandLine.arguments[2]})?.1,
              [text(control,"AXTitle"),text(control,"AXDescription"),text(control,"AXValue")].contains(CommandLine.arguments[3]),
              ["AXButton","AXMenuButton","AXMenuItem"].contains(text(control,"AXRole")),
              (attr(control,"AXEnabled") as? Bool) != false else { stop("Inspected path/label/role/enabled check failed") }
        let result=AXUIElementPerformAction(control,"AXPress" as CFString)
        print("public AXPress path=\(CommandLine.arguments[2]) label=\(CommandLine.arguments[3]) result=\(result.rawValue)")
        guard result == .success else { stop("Owned control refused") }
    }
    if operation == "press-command" {
        if !app.isActive { _=app.activate(options:[.activateAllWindows]);RunLoop.current.run(until:Date().addingTimeInterval(0.25)) }
        guard app.isActive else { stop("Owned menu app did not activate") }
        guard CommandLine.arguments.count == 3 else { stop("Expected exact menu item title") }
        let name=CommandLine.arguments[2]
        let matches=nodes(ax).map(\.1).filter { text($0,"AXRole")=="AXMenuItem" && text($0,"AXTitle")==name }
        guard matches.count==1,let control=matches.first,(attr(control,"AXEnabled") as? Bool) != false else { stop("Menu command not uniquely enabled") }
        let result=AXUIElementPerformAction(control,"AXPress" as CFString)
        print("public AXPress real application menu=\(name) result=\(result.rawValue)")
        guard result == .success else { stop("Menu command refused") }
    }
    if operation == "set-owned" {
        guard CommandLine.arguments.count==4,let window=windows.first(where:{text($0,"AXTitle")=="S5-R1"}) else { stop("Expected field edit and owned window") }
        let matches=nodes(window).map(\.1).filter { text($0,"AXRole")=="AXTextField" && text($0,"AXValue")==CommandLine.arguments[2] }
        guard matches.count==1,let control=matches.first else { stop("Field not uniquely identified") }
        var settable=DarwinBoolean(false)
        let capability=AXUIElementIsAttributeSettable(control,"AXValue" as CFString,&settable)
        guard capability == .success && settable.boolValue else { stop("Native field not editable") }
        let result=AXUIElementSetAttributeValue(control,"AXValue" as CFString,CommandLine.arguments[3] as CFString)
        print("public field value setter result=\(result.rawValue)")
        guard result == .success else { stop("Field setter refused") }
    }
    if operation == "drag-scene-point" {
        guard [5,6].contains(CommandLine.arguments.count) else {stop("Expected scene point, delta and optional modifier mode")}
        let mode=CommandLine.arguments.count==6 ? CommandLine.arguments[5] : "none"
        let mouseFlags:CGEventFlags
        switch mode {
        case "none":mouseFlags=[]
        case "commandShift":mouseFlags=[.maskCommand,.maskShift]
        case "command":mouseFlags=[.maskCommand]
        case "option":mouseFlags=[.maskAlternate]
        case "shift":mouseFlags=[.maskShift]
        default:stop("Unsupported native modifier mode")
        }
        print("Actual native mouse modifier mode=\(mode)")
        if !app.isActive {
            let activated=app.activate(options:[.activateAllWindows])
            print("public activation before guarded drag=\(activated)")
            RunLoop.current.run(until:Date().addingTimeInterval(0.3))
        }
        guard [5,6].contains(CommandLine.arguments.count), app.isActive,CGPreflightPostEventAccess(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              let window=windows.first(where:{text($0,"AXTitle")=="S5-R1"}),
              let sx=Double(CommandLine.arguments[2]),let sy=Double(CommandLine.arguments[3]),let dx=Double(CommandLine.arguments[4]),
              let canvas=nodes(window).map(\.1).first(where:{text($0,"AXRole")=="AXScrollArea" && text($0,"AXDescription")=="运行图画布"}),
              let rawPosition=attr(canvas,"AXPosition"),let rawSize=attr(canvas,"AXSize"),
              CFGetTypeID(rawPosition)==AXValueGetTypeID(),CFGetTypeID(rawSize)==AXValueGetTypeID() else { stop("Actual owned foreground canvas unavailable") }
        var origin=CGPoint.zero,size=CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue,.cgPoint,&origin),AXValueGetValue(rawSize as! AXValue,.cgSize,&size) else { stop("No actual canvas bounds") }
        let start=CGPoint(x:origin.x+sx,y:origin.y+sy)
        let end=CGPoint(x:start.x+dx,y:start.y)
        let extent=CGRect(origin:origin,size:size)
        func check(_ point:CGPoint) {
            guard extent.contains(point),app.isActive,NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier else { stop("Target moved or focus changed") }
            let visible=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
            let hit=visible.first { item in
                guard (item[kCGWindowLayer as String] as? Int)==0,let dictionary=item[kCGWindowBounds as String] as? NSDictionary,let bounds=CGRect(dictionaryRepresentation:dictionary) else { return false };return bounds.contains(point)
            }
            guard let hit,hit[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                  hit[kCGWindowName as String] as? String == "S5-R1" else { stop("Another window covers the target") }
        }
        func event(_ kind:CGEventType,_ point:CGPoint) {
            check(point)
            guard let event=CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:point,mouseButton:.left) else { stop("Cannot create public mouse event") }
            event.flags=mouseFlags;event.post(tap:.cghidEventTap);RunLoop.current.run(until:Date().addingTimeInterval(0.15))
        }
        print("Actual AX canvas origin=\(origin) size=\(size); scene start=(\(sx),\(sy)) screen=\(start); final delta=\(dx)")
        event(.leftMouseDown,start)
        // Establish the real drag gesture, then refine to an integer-second
        // fractional-point endpoint. This is not a model/selection injection.
        event(.leftMouseDragged,.init(x:start.x+6,y:start.y))
        event(.leftMouseDragged,end);event(.leftMouseUp,end)
        print("Real native drag completed; foregroundPID=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)")
    }
    if operation == "quit-owned" { print("normal NSRunningApplication terminate accepted=\(app.terminate())") }
    if operation == "click-row-owned" {
        guard CommandLine.arguments.count==3,CGPreflightPostEventAccess(),let window=windows.first(where:{text($0,"AXTitle")=="S5-R1"}) else { stop("Mouse permission/owned window unavailable") }
        let matches=nodes(window).map(\.1).filter { text($0,"AXRole")=="AXStaticText" && text($0,"AXValue")==CommandLine.arguments[2] }
        guard matches.count==1,let row=matches.first,let p=attr(row,"AXPosition"),let s=attr(row,"AXSize"),CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else { stop("Live row not uniquely located") }
        var point=CGPoint.zero,size=CGSize.zero
        guard AXValueGetValue(p as! AXValue,.cgPoint,&point),AXValueGetValue(s as! AXValue,.cgSize,&size) else { stop("No live row geometry") }
        point.x += size.width/2;point.y += size.height/2
        let visible=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let hit=visible.first { item in
            guard (item[kCGWindowLayer as String] as? Int)==0,
                  let dictionary=item[kCGWindowBounds as String] as? NSDictionary,
                  let bounds=CGRect(dictionaryRepresentation:dictionary) else { return false }
            return bounds.contains(point)
        }
        guard let hit,(hit[kCGWindowOwnerPID as String] as? pid_t)==app.processIdentifier else { stop("Another window covers live target; no mouse event sent") }
        guard let down=CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:point,mouseButton:.left),let up=CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:point,mouseButton:.left) else { stop("No native mouse event") }
        down.post(tap:.cghidEventTap);up.post(tap:.cghidEventTap)
        print("native click live train row=\(CommandLine.arguments[2]) point=\(point) owned window=\(hit[kCGWindowNumber as String] ?? "unknown")")
        RunLoop.current.run(until:Date().addingTimeInterval(0.3))
        print("frontmost after native click=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)")
    }
    if operation == "capture-owned" {
        guard CommandLine.arguments.count==3 else { stop("Expected new evidence path") }
        let destination=URL(fileURLWithPath:CommandLine.arguments[2]).standardizedFileURL.path
        guard destination.hasPrefix("/Users/jim/QETRCMac/Docs/Evidence/S6Integration/GUI/"),!FileManager.default.fileExists(atPath:destination) else { stop("Unsafe screenshot destination") }
        let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        guard let own=list.first(where:{$0[kCGWindowOwnerPID as String] as? pid_t==app.processIdentifier && $0[kCGWindowName as String] as? String=="S5-R1"}),let number=own[kCGWindowNumber as String] as? Int else { stop("No visible owned window") }
        let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture");process.arguments=["-x","-l",String(number),destination]
        try process.run();process.waitUntilExit();guard process.terminationStatus==0 else { stop("Owned capture failed") }
        print("captured owned window=\(number)")
    }
    exit(0)
}
if NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
    guard app.activate(options: [.activateAllWindows]) else { stop("Native activation refused") }
}
let deadline = Date().addingTimeInterval(2)
while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
}
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { stop("Test application not frontmost") }
let application = AXUIElementCreateApplication(app.processIdentifier)
let windows = attr(application, "AXWindows") as? [AXUIElement] ?? []
let matching = windows.filter { text($0, "AXTitle") == "S5-R1" }
guard matching.count == 1, let window = matching.first else { stop("Expected unique named test document, found \(windows.map { text($0, "AXTitle") })") }
let elements = nodes(window)
print("time=\(ISO8601DateFormatter().string(from: Date())) pid=\(app.processIdentifier) executable=\(app.executableURL!.path) title=\(text(window, "AXTitle")) document=\(text(window, "AXDocument")) operation=\(operation)")
func label(_ e: AXUIElement) -> [String] { [text(e,"AXTitle"),text(e,"AXDescription"),text(e,"AXValue")] }
func press(_ e: AXUIElement) {
    guard (attr(e,"AXEnabled") as? Bool) != false else { stop("Control disabled") }
    let result = AXUIElementPerformAction(e, "AXPress" as CFString)
    guard result == .success else { stop("AXPress refused \(result.rawValue)") }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    guard CGPreflightPostEventAccess() else { stop("Native event posting not authorized") }
    guard let down = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:true),let up = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:false) else { stop("No keyboard event") }
    down.flags = flags; up.flags = flags; down.post(tap:.cghidEventTap);up.post(tap:.cghidEventTap)
}
switch operation {
case "read":
    for (path,e) in elements {
        let row:[String:Any] = ["path":path,"role":text(e,"AXRole"),"title":text(e,"AXTitle"),"description":text(e,"AXDescription"),"value":text(e,"AXValue"),"enabled":attr(e,"AXEnabled") as? Bool ?? true]
        print(String(decoding:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),as:UTF8.self))
    }
case "select":
    guard CommandLine.arguments.count == 3 else { stop("Expected train name") }
    let name = CommandLine.arguments[2]
    let candidates = elements.map(\.1).filter { text($0,"AXRole") == "AXStaticText" && text($0,"AXValue") == name }
    guard candidates.count == 1,let e = candidates.first,
          let p = attr(e,"AXPosition"),let s = attr(e,"AXSize"),CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else { stop("Train row not uniquely located") }
    var point=CGPoint.zero,size=CGSize.zero
    guard AXValueGetValue(p as! AXValue,.cgPoint,&point),AXValueGetValue(s as! AXValue,.cgSize,&size),CGPreflightPostEventAccess() else { stop("Mouse posting or geometry unavailable") }
    point.x += size.width/2;point.y += size.height/2
    guard let down=CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:point,mouseButton:.left),let up=CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:point,mouseButton:.left) else { stop("No mouse event") }
    down.post(tap:.cghidEventTap);up.post(tap:.cghidEventTap)
    print("native mouse selected \(name), live point=\(point)")
case "press":
    guard CommandLine.arguments.count == 3 else { stop("Expected exact control title") }
    let name=CommandLine.arguments[2]
    let matches=elements.map(\.1).filter { ["AXButton","AXMenuButton","AXPopUpButton","AXMenuItem"].contains(text($0,"AXRole")) && label($0).contains(name) }
    guard matches.count == 1,let e=matches.first else { stop("Control \(name) matches=\(matches.count); inspect live hierarchy") }
    press(e)
case "press-path":
    guard CommandLine.arguments.count == 4 else { stop("Expected inspected element path + exact label") }
    guard let e=elements.first(where:{$0.0==CommandLine.arguments[2]})?.1,label(e).contains(CommandLine.arguments[3]) else { stop("Live path/label mismatch") }
    press(e)
case "set":
    guard CommandLine.arguments.count == 4 else { stop("Expected old/new field value") }
    let matches=elements.map(\.1).filter { text($0,"AXRole")=="AXTextField" && text($0,"AXValue")==CommandLine.arguments[2] }
    guard matches.count==1,let e=matches.first else { stop("Field not unique") }
    guard AXUIElementSetAttributeValue(e,"AXFocused" as CFString,kCFBooleanTrue) == .success,
          AXUIElementSetAttributeValue(e,"AXValue" as CFString,CommandLine.arguments[3] as CFString) == .success else { stop("Field editing refused") }
    key(48) // Normal Tab commits/leaves the native editor.
case "save": key(1,.maskCommand)
case "undo": key(6,.maskCommand)
case "redo": key(6,[.maskCommand,.maskShift])
case "close": key(13,.maskCommand)
case "quit": key(12,.maskCommand)
case "capture":
    guard CommandLine.arguments.count==3 else { stop("Expected new screenshot path") }
    let destination=URL(fileURLWithPath:CommandLine.arguments[2]).standardizedFileURL.path
    guard destination.hasPrefix("/Users/jim/QETRCMac/Docs/Evidence/S6Integration/GUI/"),!FileManager.default.fileExists(atPath:destination) else { stop("Unsafe screenshot path") }
    let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    guard let own=list.first(where:{$0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowName as String] as? String == "S5-R1"}),let number=own[kCGWindowNumber as String] as? Int else { stop("No visible test window") }
    let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture");process.arguments=["-x","-l",String(number),destination]
    try process.run();process.waitUntilExit();guard process.terminationStatus==0 else { stop("Screenshot refused") }
    print("captured owned window \(number)")
default: stop("Unknown operation")
}
RunLoop.current.run(until:Date().addingTimeInterval(0.15))
