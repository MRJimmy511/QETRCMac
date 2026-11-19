import AppKit
import SwiftUI

/// Explicitly opt-in test instrumentation, absent from ordinary application UI.
/// Its grants demonstrate native event routing; they are NOT document protection.
@MainActor final class E0LifecycleProbe {
    static let active: E0LifecycleProbe? = {
        let environment = ProcessInfo.processInfo.environment
        guard environment["QETRC_E0_PROBE"] == "1",
              let path = environment["QETRC_E0_EVENT_LOG"] else { return nil }
        return E0LifecycleProbe(logURL: URL(fileURLWithPath: path))
    }()

    private let logURL: URL
    private var permittedWindows = Set<Int>()
    private var terminationPermitted = false
    private var sequence = 0

    init(logURL: URL) { self.logURL = logURL }

    func record(_ event: String, window: NSWindow? = nil, detail: String = "") {
        sequence += 1
        let row: [String: Any] = ["sequence": sequence, "time": ISO8601DateFormatter().string(from: Date()),
                                  "event": event, "pid": ProcessInfo.processInfo.processIdentifier,
                                  "window": window?.windowNumber ?? -1, "title": window?.title ?? "",
                                  "delegate": window?.delegate.map { String(describing: type(of: $0)) } ?? "nil",
                                  "detail": detail]
        do {
            var data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
            data.append(0x0a)
            if !FileManager.default.fileExists(atPath: logURL.path) {
                try Data().write(to: logURL, options: .withoutOverwriting)
            }
            let handle = try FileHandle(forWritingTo: logURL)
            defer { try? handle.close() }
            try handle.seekToEnd(); try handle.write(contentsOf: data)
        } catch { NSLog("E0 event log error: %@", error.localizedDescription) }
    }

    func shouldClose(_ window: NSWindow) -> Bool { permittedWindows.remove(window.windowNumber) != nil }
    func permitNextClose(_ window: NSWindow) {
        permittedWindows.insert(window.windowNumber)
        record("close-authorized", window: window)
    }
    func permitNextTermination() { terminationPermitted = true; record("terminate-authorized") }
    func shouldTerminate() -> NSApplication.TerminateReply {
        defer { terminationPermitted = false }
        return terminationPermitted ? .terminateNow : .terminateCancel
    }
}

/// Commands only appear in a temporary app launched with QETRC_E0_PROBE=1.
struct E0LifecycleProbeCommands: Commands {
    var body: some Commands {
        if let probe = E0LifecycleProbe.active {
            CommandMenu("E0 验证") {
                Button("记录窗口状态") {
                    for window in NSApp.windows {
                        probe.record("window-snapshot", window: window,
                                     detail: "\(type(of: window)); visible=\(window.isVisible); mini=\(window.isMiniaturized); fullscreen=\(window.styleMask.contains(.fullScreen))")
                    }
                }
                Button("允许下次关闭当前窗口") {
                    if let window = NSApp.keyWindow { probe.permitNextClose(window) }
                }
                Button("允许下次退出") { probe.permitNextTermination() }
            }
        }
    }
}
