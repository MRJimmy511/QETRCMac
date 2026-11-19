import AppKit
import Foundation
let expected="/private/tmp/qetrc-s6-gui-p9tak6o1/QETRCS6Integration.app/Contents/MacOS/QETRCS6Integration"
let apps=NSRunningApplication.runningApplications(withBundleIdentifier:"org.qetrc.s6integration").filter{$0.executableURL?.path==expected}
guard apps.count==1,let app=apps.first else {print("Owned process not unique: \(apps.count)");exit(2)}
print("ownedPID=\(app.processIdentifier) publicTerminateAccepted=\(app.terminate())")
let end=Date().addingTimeInterval(3)
while !app.isTerminated && Date()<end {RunLoop.current.run(until:Date().addingTimeInterval(0.1))}
print("terminated=\(app.isTerminated)")
exit(app.isTerminated ? 0 : 1)
