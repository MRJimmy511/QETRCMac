import AppKit

/// Native event adapter only; E5 schedules decisions and owns the sole reply.
@MainActor final class ApplicationLifecycleBridge: NSObject, NSApplicationDelegate {
    private let shouldTerminate: () -> NSApplication.TerminateReply

    override convenience init() {
        self.init(requestTermination: { completion in
            if let probe = E0LifecycleProbe.active, probe.shouldTerminate() == .terminateCancel { return .cancel }
            return DocumentWindowLifecycleController.shared.requestTermination(reply: completion)
        }, reply: { NSApplication.shared.reply(toApplicationShouldTerminate: $0) })
    }

    convenience init(requestTermination: @escaping (@escaping @MainActor (Bool) -> Void) -> ApplicationTerminationCoordinator.Disposition,
                     reply: @escaping @MainActor (Bool) -> Void) {
        self.init(shouldTerminate: {
            let disposition = requestTermination(reply)
            switch disposition {
            case .now: return .terminateNow
            case .later: return .terminateLater
            case .cancel: return .terminateCancel
            }
        })
    }

    init(shouldTerminate: @escaping () -> NSApplication.TerminateReply) {
        self.shouldTerminate = shouldTerminate
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        E0LifecycleProbe.active?.record("application-launched", detail: "NSApplicationDelegateAdaptor")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = shouldTerminate()
        NativeLifecycleEvents.record("application-terminate-request", window: nil, windowID: UUID(), detail: String(describing: reply.rawValue))
        E0LifecycleProbe.active?.record(reply == .terminateNow ? "terminate-allowed" : reply == .terminateLater ? "terminate-later" : "terminate-denied",
                                       detail: "applicationShouldTerminate")
        return reply
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeLifecycleEvents.record("application-will-terminate", window: nil, windowID: UUID())
        E0LifecycleProbe.active?.record("will-terminate", detail: "applicationWillTerminate")
    }
}
