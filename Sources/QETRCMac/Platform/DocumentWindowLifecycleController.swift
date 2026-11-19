import AppKit

@MainActor protocol DocumentWindowLifecycleUI: DocumentLifecyclePrompting {
    func bind(window: NSWindow, id: UUID)
    func unbind(id: UUID)
    func chooseDestination(_ request: DocumentLifecycleRequest, name: String,
                           completion: @escaping @MainActor (URL?) -> Void)
    func showError(_ error: Error, windowID: UUID)
}

/// Native adapter for the ONE application-level E1 coordinator. Holds weak
/// windows/workspaces, presentation correlation and immutable replacement input;
/// never owns a second current document, undo history or dirty flag.
@MainActor final class DocumentWindowLifecycleController: NSObject {
    static let shared = DocumentWindowLifecycleController()
    typealias Scheduler = @MainActor (@escaping @MainActor () -> Void) -> Void
    private final class PreparedReplacement {
        let loaded: DocumentLoadService.LoadedDocument
        let url: URL
        let permit: OpenDocumentRegistry.Permit
        let registry: OpenDocumentRegistry
        init(loaded: DocumentLoadService.LoadedDocument, url: URL, permit: OpenDocumentRegistry.Permit, registry: OpenDocumentRegistry) {
            self.loaded = loaded; self.url = url; self.permit = permit; self.registry = registry
        }
    }
    private final class Target {
        weak var window: NSWindow?
        weak var workspace: DiagramWorkspace?
        var operation: UUID?
        var replacement: PreparedReplacement?
        var pendingOpen: PendingOpen?
        init(window: NSWindow, workspace: DiagramWorkspace) { self.window = window; self.workspace = workspace }
    }
    @MainActor private final class PendingOpen {
        let url: URL
        let documentID: UUID
        let revision: DocumentRevision
        var scheduled = false
        init(url: URL, session: DocumentSession) { self.url = url; documentID = session.documentID; revision = session.revision }
    }
    private final class Executor: DocumentLifecycleExecuting {
        weak var controller: DocumentWindowLifecycleController?
        func session(for windowID: UUID) -> DocumentSession? { controller?.targets[windowID]?.workspace?.session }
        func performLeave(_ request: DocumentLifecycleRequest) { controller?.performLeave(request) }
    }
    private let ui: any DocumentWindowLifecycleUI
    private let schedule: Scheduler
    private let closeWindow: @MainActor (NSWindow) -> Void
    private let executor = Executor()
    private let fileRegistry: OpenDocumentRegistry
    private var targets: [UUID: Target] = [:]
    private var windowIDs: [ObjectIdentifier: UUID] = [:]
    private var consuming: [UUID: DocumentLeaveAuthorization] = [:]
    private var closeGates: [UUID: DocumentLeaveAuthorization] = [:]
    private var delegateChecks: [UUID: DocumentLeaveAuthorization] = [:]
    private lazy var saver = DocumentLifecycleSaveAdapter { [weak self] request, name, completion in
        guard let self else { completion(nil); return }
        self.ui.chooseDestination(request, name: name, completion: completion)
    }
    private lazy var coordinator = DocumentLifecycleCoordinator(prompt: ui, saver: saver, executor: executor,
        hasConflictingOperation: { [weak self] session in self?.hasConflict(session) ?? true })
    private lazy var termination = ApplicationTerminationCoordinator(lifecycle: coordinator,
        targets: { [weak self] in self?.terminationTargets() ?? [] },
        hasConflict: { [weak self] in self?.fileRegistry.hasPendingFileOperations ?? true },
        prepare: { [weak self] in self?.prepareTermination() ?? false },
        activate: { [weak self] id in
            guard let self, let target = self.targets[id], let session = target.workspace?.session else { return }
            session.fileRegistry.activate(session.registryID)
        }, schedule: schedule,
        reportError: { [weak self] id, error in
            guard let self, let target = self.targets[id] else { return }
            self.report(error, target: target, windowID: id)
        }, event: { event, id in NativeLifecycleEvents.record(event, window: nil, windowID: id) })

    init(ui: (any DocumentWindowLifecycleUI)? = nil,
         fileRegistry: OpenDocumentRegistry = .shared,
         schedule: @escaping Scheduler = { action in DispatchQueue.main.async { action() } },
         performClose: @escaping @MainActor (NSWindow) -> Void = { $0.performClose(nil) }) {
        self.ui = ui ?? NativeDocumentLifecycleUI()
        self.fileRegistry = fileRegistry
        self.schedule = schedule; closeWindow = performClose
        super.init()
        executor.controller = self
        for name in [NSWindow.didEndSheetNotification, NSWindow.didUpdateNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowUpdated(_:)), name: name, object: nil)
        }
    }
    deinit { NotificationCenter.default.removeObserver(self) }

    func requestTermination(reply: @escaping @MainActor (Bool) -> Void) -> ApplicationTerminationCoordinator.Disposition {
        for item in terminationTargets() {
            NativeLifecycleEvents.record("quit-document-snapshot", window: targets[item.windowID]?.window, windowID: item.windowID,
                detail: "session=\(item.session.registryID);document=\(item.session.documentID);revision=\(item.session.revision);dirty=\(item.session.isDirty)")
        }
        return termination.requestTermination(reply: reply)
    }
    private func terminationTargets() -> [ApplicationTerminationCoordinator.Target] {
        let current = fileRegistry.activeWindows.map { ApplicationTerminationCoordinator.Target(windowID: $0.windowID, session: $0.session) }
        let keyID = NSApp.keyWindow.flatMap { windowIDs[ObjectIdentifier($0)] }
        return current.sorted {
            if $0.windowID == keyID { return $1.windowID != keyID }
            if $1.windowID == keyID { return false }
            return $0.windowID.uuidString < $1.windowID.uuidString
        }
    }
    private func prepareTermination() -> Bool {
        // Do not steal an E4 prompt or an in-flight replacement. Quit is refused
        // without a second prompt; the original operation remains usable.
        let current = terminationTargets()
        for item in current {
            guard let target = targets[item.windowID], let window = target.window,
                  target.workspace?.session === item.session, target.operation == nil,
                  target.pendingOpen == nil, window.attachedSheet == nil,
                  window.makeFirstResponder(nil) else { return false }
        }
        return true
    }

    func register(windowID: UUID, window: NSWindow, workspace: DiagramWorkspace) {
        if let old = targets[windowID], old.window === window, old.workspace === workspace { return }
        if targets[windowID] != nil { windowDidClose(windowID: windowID) }
        targets[windowID] = Target(window: window, workspace: workspace)
        windowIDs[ObjectIdentifier(window)] = windowID
        ui.bind(window: window, id: windowID)
        workspace.nativeLifecycleWindowID = windowID
        workspace.nativeOpenHandler = { [weak self] url in self?.enqueueOpen(url, windowID: windowID) }
    }

    private func enqueueOpen(_ url: URL, windowID: UUID) {
        guard !termination.isRunning, let target = targets[windowID], let session = target.workspace?.session,
              target.operation == nil, target.pendingOpen == nil else { return }
        target.pendingOpen = PendingOpen(url: url, session: session)
        scheduleOpenIfNeeded(windowID: windowID)
    }
    @objc private func windowUpdated(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = windowIDs[ObjectIdentifier(window)],
              window.attachedSheet == nil else { return }
        scheduleOpenIfNeeded(windowID: id)
    }
    private func scheduleOpenIfNeeded(windowID: UUID) {
        guard let target = targets[windowID], let pending = target.pendingOpen, !pending.scheduled else { return }
        pending.scheduled = true
        schedule { [weak self, weak target, weak pending] in
            guard let self, let target, let pending, self.targets[windowID] === target,
                  target.pendingOpen === pending, let window = target.window, let session = target.workspace?.session else { return }
            pending.scheduled = false
            if let sheet = window.attachedSheet {
                // NSOpenPanel's callback may precede actual sheet removal. Wait
                // for a public didEndSheet/didUpdate event, not a timer or sleep.
                if sheet is NSOpenPanel { return }
                target.pendingOpen = nil; return
            }
            target.pendingOpen = nil
            guard session.documentID == pending.documentID, session.revision == pending.revision else { return }
            self.requestReplacement(pending.url, windowID: windowID)
        }
    }

    func windowDidClose(windowID: UUID) {
        guard let target = targets.removeValue(forKey: windowID) else { return }
        if let window = target.window, windowIDs[ObjectIdentifier(window)] == windowID { windowIDs.removeValue(forKey: ObjectIdentifier(window)) }
        coordinator.cancel(windowID: windowID)
        releaseReplacement(target)
        closeGates.removeValue(forKey: windowID); consuming.removeValue(forKey: windowID)
        delegateChecks.removeValue(forKey: windowID)
        if let workspace = target.workspace, workspace.nativeLifecycleWindowID == windowID {
            workspace.nativeOpenHandler = nil; workspace.nativeLifecycleWindowID = nil
        }
        ui.unbind(id: windowID)
        NativeLifecycleEvents.record("window-closed", window: target.window, windowID: windowID)
    }

    /// First native attempt is denied. Only the synchronous, single-use return
    /// trip from consume -> performClose may pass the bridge/original delegate.
    func shouldClose(_ window: NSWindow) -> Bool {
        guard let id = windowIDs[ObjectIdentifier(window)], let target = targets[id], target.window === window,
              let workspace = target.workspace else { return false }
        NativeLifecycleEvents.record("close-request", window: window, windowID: id)
        guard !termination.isRunning else { return false }
        if let gate = closeGates.removeValue(forKey: id) {
            let request = gate.request
            let valid = validClose(gate, session: workspace.session)
            if valid { delegateChecks[id] = gate }
            NativeLifecycleEvents.record(valid ? "close-gate-allowed" : "close-gate-stale", window: window, windowID: id, request: request)
            return valid
        }
        guard target.operation == nil, target.pendingOpen == nil, window.attachedSheet == nil else { return false }
        guard window.makeFirstResponder(nil) else { return false }
        let operation = UUID(); target.operation = operation
        requestLeave(windowID: id, intent: .closeWindow, operation: operation)
        return false
    }

    func confirmCloseAfterOriginal(_ window: NSWindow) -> Bool {
        guard let id = windowIDs[ObjectIdentifier(window)], let target = targets[id], target.window === window,
              let session = target.workspace?.session, let gate = delegateChecks.removeValue(forKey: id) else { return false }
        let allowed = validClose(gate, session: session)
        NativeLifecycleEvents.record(allowed ? "close-confirmed" : "delegate-revision-changed", window: window, windowID: id, request: gate.request)
        return allowed
    }
    private func validClose(_ gate: DocumentLeaveAuthorization, session: DocumentSession) -> Bool {
        let request = gate.request
        return ObjectIdentifier(session) == request.sessionID && session.documentID == request.documentID &&
            session.revision == request.revision && !session.saveService.hasPendingRequests &&
            !session.fileRegistry.hasConflictingOperation(session) && (gate.reason == .discarded || !session.isDirty)
    }

    func requestReplacement(_ url: URL, windowID: UUID) {
        guard !termination.isRunning, let target = targets[windowID], let workspace = target.workspace, let window = target.window,
              target.operation == nil, window.attachedSheet == nil else { return }
        let session = workspace.session
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let operation = UUID(), revision = session.revision, documentID = session.documentID
        var permit: OpenDocumentRegistry.Permit?
        do {
            switch try session.fileRegistry.beginOpen(url, session: session) {
            case .existing: return
            case .reserved(let reservation): permit = reservation
            }
            target.operation = operation
            let loaded = try DocumentLoadService.load(from: url)
            try session.fileRegistry.validate(permit!, session: session)
            guard targets[windowID] === target, session.documentID == documentID, session.revision == revision else {
                throw OpenDocumentRegistry.RegistryError.stale
            }
            target.replacement = PreparedReplacement(loaded: loaded, url: url, permit: permit!, registry: session.fileRegistry)
            NativeLifecycleEvents.record("replacement-prepared", window: window, windowID: windowID)
            requestLeave(windowID: windowID, intent: .replaceDocument(url), operation: operation)
        } catch {
            if let permit { session.fileRegistry.release(permit) }
            if target.operation == operation { target.operation = nil; releaseReplacement(target) }
            report(error, target: target, windowID: windowID)
        }
    }

    private func requestLeave(windowID: UUID, intent: DocumentLifecycleIntent, operation: UUID) {
        coordinator.requestLeave(windowID: windowID, intent: intent) { [weak self] result in
            self?.completed(result, windowID: windowID, operation: operation)
        }
    }
    private func completed(_ result: DocumentLifecycleResult, windowID: UUID, operation: UUID) {
        guard let target = targets[windowID], target.operation == operation else { return }
        switch result {
        case .authorized(let authorization):
            NativeLifecycleEvents.record("leave-authorized", window: target.window, windowID: windowID, request: authorization.request)
            schedule { [weak self, weak target] in
                guard let self, let target, self.targets[windowID] === target, target.operation == operation else { return }
                self.consuming[windowID] = authorization
                defer { self.consuming.removeValue(forKey: windowID) }
                if !self.coordinator.consume(authorization) {
                    target.operation = nil; self.releaseReplacement(target)
                    target.workspace?.status = "文档或文件状态已变化，已取消离开，请重试。"
                }
            }
        case .cancelled:
            target.operation = nil; releaseReplacement(target)
            NativeLifecycleEvents.record("leave-cancelled", window: target.window, windowID: windowID)
        case .saveFailed(let error):
            target.operation = nil; releaseReplacement(target); report(error, target: target, windowID: windowID)
        case .invalidatedDuringSave(_, let outcome):
            target.operation = nil; releaseReplacement(target)
            if case .failed(let error) = outcome { report(error, target: target, windowID: windowID) }
            else { target.workspace?.status = "保存期间文档已变化，窗口保留。" }
        case .invalidated, .denied:
            target.operation = nil; releaseReplacement(target)
            target.workspace?.status = "文档或文件操作状态已变化，已取消离开，请重试。"
        }
    }
    private func performLeave(_ request: DocumentLifecycleRequest) {
        guard let target = targets[request.windowID], let workspace = target.workspace, let window = target.window,
              let authorization = consuming[request.windowID], authorization.request == request else { return }
        let session = workspace.session
        guard ObjectIdentifier(session) == request.sessionID, session.documentID == request.documentID,
              session.revision == request.revision else { target.operation = nil; releaseReplacement(target); return }
        switch request.intent {
        case .closeWindow:
            closeGates[request.windowID] = authorization
            closeWindow(window)
            closeGates.removeValue(forKey: request.windowID)
            delegateChecks.removeValue(forKey: request.windowID)
            target.operation = nil
        case .replaceDocument(let url):
            defer { target.operation = nil; releaseReplacement(target) }
            guard let prepared = target.replacement, prepared.url == url else { return }
            do {
                try prepared.registry.validate(prepared.permit, session: session)
                workspace.acceptLoadedDocument(prepared.loaded, from: url)
                NativeLifecycleEvents.record("replacement-committed", window: window, windowID: request.windowID, request: request)
            } catch { report(error, target: target, windowID: request.windowID) }
        case .applicationExit: break // E5 explicitly not connected here.
        }
    }
    private func hasConflict(_ session: DocumentSession) -> Bool {
        for (id, target) in targets where target.workspace?.session === session {
            if let prepared = target.replacement,
               case .replaceDocument(let url) = coordinator.activeRequest(for: id)?.intent, prepared.url == url {
                do {
                    try prepared.registry.validate(prepared.permit, session: session)
                    return session.fileRegistry.hasConflictingOperation(session, excluding: prepared.permit)
                } catch { return true }
            }
        }
        return session.fileRegistry.hasConflictingOperation(session)
    }
    private func releaseReplacement(_ target: Target) {
        if let prepared = target.replacement { prepared.registry.release(prepared.permit) }
        target.replacement = nil
    }
    private func report(_ error: Error, target: Target, windowID: UUID) {
        target.workspace?.status = "操作未完成：\(error.localizedDescription)"
        NativeLifecycleEvents.record("leave-error", window: target.window, windowID: windowID, detail: error.localizedDescription)
        ui.showError(error, windowID: windowID)
    }
}
