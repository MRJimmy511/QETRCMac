import AppKit
let apps=NSRunningApplication.runningApplications(withBundleIdentifier:"org.qetrc.s6integration")
print("Remaining owned test applications: \(apps.map{["pid":String($0.processIdentifier),"executable":$0.executableURL?.path ?? ""]})")
guard apps.isEmpty else {exit(1)}
