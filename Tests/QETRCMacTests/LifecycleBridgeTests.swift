import AppKit
import Testing
@testable import QETRCMac

@MainActor private final class OriginalWindowDelegate: NSObject, NSWindowDelegate {
    var allow = true
    var closeChecks = 0
    var closeNotifications = 0
    var resizeNotifications = 0
    func windowShouldClose(_ sender: NSWindow) -> Bool { closeChecks += 1; return allow }
    func windowWillClose(_ notification: Notification) { closeNotifications += 1 }
    func windowDidResize(_ notification: Notification) { resizeNotifications += 1 }
}

@MainActor private func bridgeTestWindow() -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    return window
}

@Test @MainActor func lifecycleBridgeDenialAndAuthorizationKeepOriginalDelegate() {
    let window = bridgeTestWindow()
    let original = OriginalWindowDelegate()
    window.delegate = original
    var allowed = false
    let bridge = WindowLifecycleBridge(shouldClose: { _ in allowed })
    bridge.attach(to: window)
    #expect(window.delegate === bridge)
    #expect(!bridge.windowShouldClose(window))
    #expect(original.closeChecks == 0)
    allowed = true
    #expect(bridge.windowShouldClose(window))
    #expect(original.closeChecks == 1)
    original.allow = false
    #expect(!bridge.windowShouldClose(window))
    #expect(original.closeChecks == 2)
    bridge.detach()
    #expect(window.delegate === original)
}

@Test @MainActor func lifecycleBridgeForwardsOptionalCallbacksAndCloseNotification() {
    let window = bridgeTestWindow()
    let original = OriginalWindowDelegate()
    window.delegate = original
    let bridge = WindowLifecycleBridge()
    bridge.attach(to: window)
    window.delegate?.windowDidResize?(Notification(name: NSWindow.didResizeNotification, object: window))
    #expect(original.resizeNotifications == 1)
    window.delegate?.windowWillClose?(Notification(name: NSWindow.willCloseNotification, object: window))
    #expect(original.closeNotifications == 1)
    bridge.detach()
}

@Test @MainActor func lifecycleBridgeDoesNotClobberDelegateReplacementOnDetach() {
    let window = bridgeTestWindow()
    let original = OriginalWindowDelegate()
    let replacement = OriginalWindowDelegate()
    window.delegate = original
    let bridge = WindowLifecycleBridge()
    bridge.attach(to: window)
    window.delegate = replacement
    #expect(!bridge.isInstalled)
    bridge.detach()
    #expect(window.delegate === replacement)
}

@Test @MainActor func lifecycleBridgeWindowIsolationAndReattachment() {
    let first = bridgeTestWindow(), second = bridgeTestWindow()
    let firstOriginal = OriginalWindowDelegate(), secondOriginal = OriginalWindowDelegate()
    first.delegate = firstOriginal; second.delegate = secondOriginal
    let deny = WindowLifecycleBridge(shouldClose: { _ in false })
    let allow = WindowLifecycleBridge()
    deny.attach(to: first); allow.attach(to: second)
    #expect(!deny.windowShouldClose(first))
    #expect(allow.windowShouldClose(second))
    #expect(firstOriginal.closeChecks == 0 && secondOriginal.closeChecks == 1)
    deny.attach(to: first)
    #expect(first.delegate === deny)
    deny.detach(); allow.detach()
    #expect(first.delegate === firstOriginal && second.delegate === secondOriginal)
}

@Test @MainActor func lifecycleApplicationBridgeControlledTerminationDoesNotTouchDocuments() {
    let app = NSApplication.shared
    let workspace = DiagramWorkspace(document: .preview)
    let revision = workspace.session.revision
    let owner = workspace.session
    var allowed = false
    let delegate = ApplicationLifecycleBridge(shouldTerminate: { allowed ? .terminateNow : .terminateCancel })
    #expect(delegate.applicationShouldTerminate(app) == .terminateCancel)
    #expect(delegate.applicationShouldTerminate(app) == .terminateCancel)
    allowed = true
    #expect(delegate.applicationShouldTerminate(app) == .terminateNow)
    #expect(workspace.session === owner && owner.revision == revision && !owner.isDirty)
}

@Test @MainActor func lifecycleBridgeDefaultModePreservesExistingPermission() {
    let window = bridgeTestWindow()
    let bridge = WindowLifecycleBridge()
    bridge.attach(to: window)
    #expect(bridge.windowShouldClose(window))
    #expect(ApplicationLifecycleBridge().applicationShouldTerminate(NSApplication.shared) == .terminateNow)
    bridge.detach()
    #expect(window.delegate == nil)
}

@Test @MainActor func lifecycleAttachmentWaitsForActivationAndCapturesLaterDelegate() {
    let window = bridgeTestWindow()
    let attachment = LifecycleAttachmentView(frame: .zero)
    window.contentView?.addSubview(attachment)
    // SwiftUI installs its delegate after the hosting view joins the window.
    #expect(window.delegate == nil)
    let original = OriginalWindowDelegate()
    window.delegate = original
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    #expect(window.delegate === attachment.bridge)
    #expect(attachment.bridge.windowShouldClose(window))
    #expect(original.closeChecks == 1)
    attachment.bridge.detach()
    #expect(window.delegate === original)
}

@Test @MainActor func lifecycleAttachmentCanInstallBeforeFirstActivationAfterDelegateIsReady() {
    let window = bridgeTestWindow()
    let attachment = LifecycleAttachmentView(frame: .zero)
    window.contentView?.addSubview(attachment)
    #expect(!window.isKeyWindow && window.delegate == nil)
    let original = OriginalWindowDelegate()
    window.delegate = original
    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
    #expect(attachment.bridge.isInstalled)
    #expect(attachment.bridge.windowShouldClose(window))
    #expect(original.closeChecks == 1)
    attachment.bridge.detach()
}
