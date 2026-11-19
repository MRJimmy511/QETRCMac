import AppKit
import SwiftUI

/// An event adapter only. The default policy preserves existing close behavior.
/// SwiftUI's original delegate continues receiving callbacks through Cocoa's
/// ordinary delegate message forwarding; no method replacement is used.
@MainActor final class WindowLifecycleBridge: NSObject, NSWindowDelegate {
    let id = UUID()
    private weak var window: NSWindow?
    // NSObject's selector-discovery/forwarding overrides are nonisolated. AppKit
    // invokes window delegates on the main thread; they never mutate this link.
    nonisolated(unsafe) private weak var originalDelegate: (any NSWindowDelegate)?
    private let shouldClose: (NSWindow) -> Bool
    private let confirmClose: (NSWindow) -> Bool
    private let event: (String, NSWindow, String) -> Void

    init(shouldClose: @escaping (NSWindow) -> Bool = { _ in true },
         confirmClose: @escaping (NSWindow) -> Bool = { _ in true },
         event: @escaping (String, NSWindow, String) -> Void = { _, _, _ in }) {
        self.shouldClose = shouldClose
        self.confirmClose = confirmClose
        self.event = event
        super.init()
    }

    var isInstalled: Bool { window?.delegate === self }

    func attach(to window: NSWindow) {
        if self.window === window {
            if !isInstalled { event("delegate-conflict", window, "delegate changed after attachment") }
            return
        }
        detach()
        self.window = window
        originalDelegate = window.delegate
        let original = originalDelegate.map { String(describing: type(of: $0)) } ?? "nil"
        window.delegate = self
        event("attached", window, original)
    }

    func detach() {
        if let window {
            if isInstalled { window.delegate = originalDelegate }
            event("detached", window, isInstalled ? "still installed" : "released")
        }
        window = nil
        originalDelegate = nil
    }

    override nonisolated func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (originalDelegate?.responds(to: selector) ?? false)
    }

    override nonisolated func forwardingTarget(for selector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: selector) { return originalDelegate }
        return super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window, isInstalled else {
            event("close-denied", sender, "bridge identity mismatch")
            return false
        }
        event("close-request", sender, "windowShouldClose")
        guard shouldClose(sender) else {
            event("close-denied", sender, "probe/policy")
            return false
        }
        let originalAllowed = originalDelegate?.windowShouldClose?(sender) ?? true
        let allowed = originalAllowed && confirmClose(sender)
        event(allowed ? "close-allowed" : "close-denied", sender, "original delegate consulted")
        return allowed
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow { event("will-close", window, "windowWillClose") }
        originalDelegate?.windowWillClose?(notification)
    }
}

/// Capture the specific hosting window without choosing NSApp.keyWindow or
/// replacing the SwiftUI view/window owner. The view retains its delegate bridge.
struct WindowLifecycleAttachment: NSViewRepresentable {
    var shouldClose: (@MainActor (NSWindow) -> Bool)? = nil
    var confirmClose: (@MainActor (NSWindow) -> Bool)? = nil
    func makeNSView(context: Context) -> LifecycleAttachmentView { LifecycleAttachmentView(frame: .zero, shouldClose: shouldClose, confirmClose: confirmClose) }
    func updateNSView(_ view: LifecycleAttachmentView, context: Context) { view.verifyAttachment() }
    static func dismantleNSView(_ view: LifecycleAttachmentView, coordinator: ()) { view.bridge.detach() }
}

@MainActor final class LifecycleAttachmentView: NSView {
    let bridge: WindowLifecycleBridge

    override convenience init(frame frameRect: NSRect) { self.init(frame: frameRect, shouldClose: nil) }

    init(frame frameRect: NSRect, shouldClose: (@MainActor (NSWindow) -> Bool)?, confirmClose: (@MainActor (NSWindow) -> Bool)? = nil) {
        let probe = E0LifecycleProbe.active
        bridge = WindowLifecycleBridge(shouldClose: { shouldClose?($0) ?? probe?.shouldClose($0) ?? true },
                                       confirmClose: { confirmClose?($0) ?? true },
                                       event: { probe?.record($0, window: $1, detail: $2) })
        super.init(frame: frameRect)
        NotificationCenter.default.addObserver(self, selector: #selector(hostingWindowBecameKey(_:)),
                                               name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hostingWindowBecameKey(_:)),
                                               name: NSWindow.didUpdateNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { bridge.detach() }
        else { verifyAttachment() }
    }

    @objc private func hostingWindowBecameKey(_ notification: Notification) {
        guard let activated = notification.object as? NSWindow, activated === window else { return }
        verifyAttachment()
    }

    func verifyAttachment() {
        // viewDidMoveToWindow may precede SwiftUI's delegate assignment. Wait for
        // the original delegate, then attach on a public update/key notification;
        // background windows must not have to become key to gain interception.
        guard let window, window.delegate != nil else { return }
        bridge.attach(to: window)
    }
}
