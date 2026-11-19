import AppKit
for identifier in ["org.qetrc.s1inspector", "org.qetrc.s1finalgui", "org.qetrc.s1gui01.official"] {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
    print("bundle=\(identifier) count=\(apps.count)")
    for app in apps { print("pid=\(app.processIdentifier) executable=\(app.executableURL?.path ?? "")") }
}
