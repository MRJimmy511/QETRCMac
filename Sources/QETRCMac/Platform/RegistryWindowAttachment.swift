import AppKit
import SwiftUI

/// Observes window identity/closure only; never replaces a delegate or decides
/// whether closing is allowed. E0 remains the native event bridge.
struct RegistryWindowAttachment: NSViewRepresentable {
    let workspace: DiagramWorkspace
    func makeNSView(context: Context) -> RegistryAttachmentView { RegistryAttachmentView(session: workspace.session, workspace: workspace) }
    func updateNSView(_ view: RegistryAttachmentView, context: Context) { view.attach() }
}

@MainActor final class RegistryAttachmentView: NSView {
    private weak var session: DocumentSession?
    private weak var workspace: DiagramWorkspace?
    private weak var attachedWindow: NSWindow?
    private let windowID = UUID()
    init(session: DocumentSession, workspace: DiagramWorkspace? = nil) {
        self.session = session
        self.workspace = workspace
        super.init(frame: .zero)
        NotificationCenter.default.addObserver(self, selector: #selector(willClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach() }
    func attach() {
        guard let window, let session, attachedWindow !== window else { return }
        attachedWindow = window
        session.fileRegistry.attachWindow(session: session, windowID: windowID) { [weak window] in
            guard let window else { return }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        if let workspace { DocumentWindowLifecycleController.shared.register(windowID: windowID, window: window, workspace: workspace) }
        if let workspace { ApplicationFileOpenRouter.shared.windowReady(workspace) }
    }
    @objc private func willClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === attachedWindow, let session else { return }
        if workspace != nil { DocumentWindowLifecycleController.shared.windowDidClose(windowID: windowID) }
        session.fileRegistry.windowClosed(sessionID: session.registryID, windowID: windowID)
    }
}
