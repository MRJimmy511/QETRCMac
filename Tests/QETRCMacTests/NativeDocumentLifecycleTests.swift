import AppKit
import Testing
@testable import QETRCMac

@MainActor private final class NativeTestUI: DocumentWindowLifecycleUI {
    var requests: [DocumentLifecycleRequest] = []
    var replies: [UUID: @MainActor (DocumentLifecycleDecision) -> Void] = [:]
    var destinations: [@MainActor (URL?) -> Void] = []
    var errors: [Error] = []
    func bind(window: NSWindow, id: UUID) {}
    func unbind(id: UUID) {}
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) {
        requests.append(request); replies[request.id] = completion
    }
    func dismiss(requestID: UUID) {}
    func chooseDestination(_ request: DocumentLifecycleRequest, name: String, completion: @escaping @MainActor (URL?) -> Void) { destinations.append(completion) }
    func showError(_ error: Error, windowID: UUID) { errors.append(error) }
    func answer(_ decision: DocumentLifecycleDecision) { if let id = requests.last?.id { replies[id]?(decision) } }
}
@MainActor private final class NativeSchedule {
    var jobs: [@MainActor () -> Void] = []
    func run() { while !jobs.isEmpty { jobs.removeFirst()() } }
}
@MainActor private final class NativeCloseCapture {
    var allowed: [Bool] = []
    var check: (@MainActor (NSWindow) -> Bool)?
}
@MainActor private final class NativeHarness {
    let windowID = UUID()
    let workspace: DiagramWorkspace
    let window: NSWindow
    let ui = NativeTestUI(), scheduler = NativeSchedule(), close = NativeCloseCapture()
    let controller: DocumentWindowLifecycleController
    init(workspace: DiagramWorkspace = DiagramWorkspace(document: .preview)) {
        self.workspace = workspace
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scheduler = scheduler, close = close
        controller = DocumentWindowLifecycleController(ui: ui, schedule: { scheduler.jobs.append($0) },
            performClose: { window in close.allowed.append(close.check?(window) ?? false) })
        close.check = { [weak controller] in controller?.shouldClose($0) ?? false }
        controller.register(windowID: windowID, window: window, workspace: workspace)
        workspace.session.fileRegistry.attachWindow(session: workspace.session, windowID: windowID, activate: {})
    }
    func edit(_ note: String = "edited") {
        workspace.session.performTransaction(.init("native test")) { $0.note = note; return .changed }
    }
    func request() { #expect(!controller.shouldClose(window)) }
}
@MainActor private func withNativeDirectory(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e4-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(dir)
}

@Test @MainActor func nativeLifecycleCleanCloseUsesOneShotRecheck() {
    let h = NativeHarness()
    h.request(); h.scheduler.run()
    #expect(h.close.allowed == [true] && h.ui.requests.isEmpty)
    h.request(); h.scheduler.run()
    #expect(h.close.allowed == [true, true])
}
@Test @MainActor func nativeLifecycleCancelAndRepeatKeepSessionAndRegistry() throws {
    try withNativeDirectory { dir in
        let h = NativeHarness(), url = dir.appendingPathComponent("current.pyetgr")
        try QETRCFileEncoder.encode(h.workspace.document).write(to: url)
        h.workspace.sourceURL = url; h.edit()
        let revision = h.workspace.session.revision, saved = h.workspace.session.savedStateID
        h.request(); h.request()
        #expect(h.ui.requests.count == 1)
        h.ui.answer(.cancel); h.scheduler.run()
        #expect(h.close.allowed.isEmpty && h.workspace.session.revision == revision && h.workspace.session.savedStateID == saved)
        #expect(try h.workspace.session.fileRegistry.existingOwner(of: url) == h.workspace.session.registryID)
        h.edit("after cancel"); h.request()
        #expect(h.ui.requests.count == 2)
        h.ui.answer(.cancel)
    }
}
@Test @MainActor func nativeLifecycleDiscardDoesNotAdvanceCheckpoint() {
    let h = NativeHarness(); h.edit()
    let saved = h.workspace.session.savedStateID, revision = h.workspace.session.revision
    h.request(); h.ui.answer(.discard); h.scheduler.run()
    #expect(h.close.allowed == [true] && h.workspace.isDirty)
    #expect(h.workspace.session.savedStateID == saved && h.workspace.session.revision == revision && h.workspace.session.canUndo)
}
@Test @MainActor func nativeLifecycleSaveAsCancelKeepsWindow() {
    let h = NativeHarness(); h.edit(); h.request(); h.ui.answer(.save)
    #expect(h.ui.destinations.count == 1)
    h.ui.destinations[0](nil); h.scheduler.run()
    #expect(h.close.allowed.isEmpty && h.workspace.isDirty && h.workspace.sourceURL == nil)
}
@Test @MainActor func nativeLifecycleRealSaveClosesOnlyAfterConfirmation() throws {
    try withNativeDirectory { (dir: URL) throws -> Void in
        let h = NativeHarness(), url = dir.appendingPathComponent("saved.pyetgr")
        h.edit(); h.request(); h.ui.answer(.save)
        h.ui.destinations[0](url); h.scheduler.run()
        #expect(h.close.allowed == [true] && !h.workspace.isDirty && h.workspace.sourceURL == url)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "saved").note == "edited")
    }
}
@Test @MainActor func nativeLifecycleMalformedReplacementRetainsDocumentBeforePrompt() throws {
    try withNativeDirectory { dir in
        let h = NativeHarness(), url = dir.appendingPathComponent("bad.pyetgr")
        try Data("bad".utf8).write(to: url); h.edit()
        let id = h.workspace.session.documentID, revision = h.workspace.session.revision
        h.workspace.requestOpen(url); h.scheduler.run()
        #expect(h.ui.requests.isEmpty && h.workspace.session.documentID == id && h.workspace.session.revision == revision)
        #expect(!h.ui.errors.isEmpty && h.workspace.session.canUndo && !h.workspace.isOpenConfirmationPresented)
    }
}

@Test(arguments: ["encode", "write"])
@MainActor func nativeLifecycleSaveFailureKeepsDirtyHistoryAndURL(_ kind: String) throws {
    try withNativeDirectory { dir in
        let url = dir.appendingPathComponent("failure.pyetgr"), sentinel = Data("original".utf8)
        try sentinel.write(to: url)
        let failure = NSError(domain: "E4", code: 1, userInfo: [NSLocalizedDescriptionKey: "controlled \(kind) failure"])
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(encode: { doc in
            if kind == "encode" { throw failure }; return try QETRCFileEncoder.encode(doc)
        }, writeAtomically: { _, _ in throw failure }))
        workspace.sourceURL = url
        let h = NativeHarness(workspace: workspace); h.edit()
        let saved = workspace.session.savedStateID, revision = workspace.session.revision
        h.request(); h.ui.answer(.save); h.scheduler.run()
        #expect(h.close.allowed.isEmpty && workspace.isDirty && workspace.session.canUndo)
        #expect(workspace.sourceURL == url && workspace.session.savedStateID == saved && workspace.session.revision == revision)
        #expect(h.ui.errors.count == 1 && h.ui.errors[0].localizedDescription.contains(kind))
        #expect(try Data(contentsOf: url) == sentinel)
        h.request(); h.ui.answer(.cancel)
        #expect(h.ui.requests.count == 2)
    }
}

@Test(arguments: ["edit", "undo", "redo", "same-state", "replace"])
@MainActor func nativeLifecycleDiscardAuthorizationExpiresBeforeReturnToNative(_ operation: String) {
    let h = NativeHarness(); h.edit("B")
    if operation == "redo" { h.edit("C"); h.workspace.session.undo() }
    let revision = h.workspace.session.revision
    h.request(); h.ui.answer(.discard)
    switch operation {
    case "edit": h.edit("C")
    case "undo": h.workspace.session.undo()
    case "redo": h.workspace.session.redo()
    case "same-state": h.workspace.session.undo(); h.workspace.session.redo()
    default: h.workspace.session.replaceDocument(.preview)
    }
    if operation == "same-state" { #expect(h.workspace.session.currentStateID == revision.stateID && h.workspace.session.generation != revision.generation) }
    h.scheduler.run()
    #expect(h.close.allowed.isEmpty)
    h.request()
    if !h.workspace.isDirty { h.scheduler.run(); #expect(h.close.allowed == [true]) }
    else { h.ui.answer(.cancel) }
}

@Test(arguments: ["edit", "undo", "redo", "same-state"])
@MainActor func nativeLifecycleActualSaveInterleavingDoesNotCloseCurrentRevision(_ operation: String) throws {
    try withNativeDirectory { (dir: URL) throws -> Void in
        let url = dir.appendingPathComponent("interleaved.pyetgr")
        var onWrite: (@MainActor () -> Void)?
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, target in
            onWrite?(); try data.write(to: target, options: .atomic)
        }))
        let h = NativeHarness(workspace: workspace); h.edit("B")
        if operation == "redo" { h.edit("C"); workspace.session.undo() }
        let revision = workspace.session.revision
        onWrite = { [weak workspace] in
            guard let session = workspace?.session else { return }
            switch operation {
            case "edit": session.document.note = "C"
            case "undo": session.undo()
            case "redo": session.redo()
            default: session.undo(); session.redo()
            }
        }
        h.request(); h.ui.answer(.save); h.ui.destinations[0](url); h.scheduler.run()
        #expect(h.close.allowed.isEmpty && workspace.session.lastConfirmedSave?.revision == revision)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "disk").note == "B")
        #expect(workspace.session.generation > revision.generation)
    }
}

@Test @MainActor func nativeLifecycleLateSaveDestinationCannotWriteReplacementOrCloseOtherWindow() throws {
    try withNativeDirectory { dir in
        let a = NativeHarness(), b = NativeHarness(); a.edit(); b.edit()
        a.request(); a.ui.answer(.save)
        let callback = a.ui.destinations[0]
        a.controller.windowDidClose(windowID: a.windowID)
        a.workspace.session.fileRegistry.windowClosed(sessionID: a.workspace.session.registryID, windowID: a.windowID)
        a.workspace.session.replaceDocument(.preview)
        callback(dir.appendingPathComponent("stale.pyetgr")); a.scheduler.run()
        #expect(a.close.allowed.isEmpty && b.close.allowed.isEmpty && b.workspace.isDirty)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("stale.pyetgr").path))
    }
}

@Test @MainActor func nativeLifecycleLatePromptAndDuplicateDuringSaveAreHarmless() {
    let h = NativeHarness(); h.edit(); h.request()
    let id = h.ui.requests[0].id, oldReply = h.ui.replies[id]!
    h.ui.answer(.cancel); h.request(); h.ui.answer(.save)
    oldReply(.discard); h.request(); h.request()
    #expect(h.ui.requests.count == 2 && h.ui.destinations.count == 1 && h.close.allowed.isEmpty)
    h.ui.destinations[0](nil); h.scheduler.run()
    h.request(); #expect(h.ui.requests.count == 3); h.ui.answer(.cancel)
}

@Test @MainActor func nativeLifecycleE2ProtectedSourceMustSaveAsAndCannotReselectOriginal() throws {
    try withNativeDirectory { dir in
        let source = dir.appendingPathComponent("lossy.pyetgr"), safe = dir.appendingPathComponent("safe.pyetgr")
        let bytes = Data(#"{"trains":[{"checi":[],"timetable":[]}]}"#.utf8)
        try bytes.write(to: source)
        let workspace = DiagramWorkspace(document: .preview); workspace.open(source)
        let h = NativeHarness(workspace: workspace); h.edit()
        h.request(); h.ui.answer(.save); h.ui.destinations[0](source); h.scheduler.run()
        #expect(h.close.allowed.isEmpty && h.ui.errors.first is ImportSafetyError && workspace.isDirty)
        #expect(try Data(contentsOf: source) == bytes)
        h.request(); h.ui.answer(.save); h.ui.destinations[1](safe); h.scheduler.run()
        #expect(h.close.allowed == [true] && workspace.sourceURL == safe)
        #expect(try workspace.session.isProtectedImportSource(source))
    }
}

@Test @MainActor func nativeLifecycleOtherWindowOwnershipBlocksCloseSave() throws {
    try withNativeDirectory { dir in
        let source = dir.appendingPathComponent("occupied.pyetgr")
        let owner = DiagramWorkspace(document: .preview)
        try QETRCFileEncoder.encode(owner.document).write(to: source); owner.open(source)
        let h = NativeHarness(); h.edit(); h.request(); h.ui.answer(.save); h.ui.destinations[0](source); h.scheduler.run()
        #expect(h.close.allowed.isEmpty && h.ui.errors.first is OpenDocumentRegistry.RegistryError && h.workspace.isDirty)
        #expect(try owner.session.fileRegistry.existingOwner(of: source) == owner.session.registryID)
    }
}

@Test(arguments: ["save", "discard", "cancel"])
@MainActor func nativeLifecycleReplacementUsesUnifiedDecisionAndKeepsOldStateUntilAuthorized(_ decision: String) throws {
    try withNativeDirectory { dir in
        let url = dir.appendingPathComponent("next.pyetgr"), savedURL = dir.appendingPathComponent("old-saved.pyetgr")
        var next = DiagramDocument.preview; next.note = "next"
        try QETRCFileEncoder.encode(next).write(to: url)
        let h = NativeHarness(); h.edit("old")
        h.workspace.searchText = "keep"
        let id = h.workspace.session.documentID, revision = h.workspace.session.revision
        h.workspace.requestOpen(url)
        h.scheduler.run()
        #expect(h.ui.requests.count == 1 && h.ui.requests[0].intent == .replaceDocument(url))
        #expect(h.workspace.session.documentID == id && h.workspace.session.revision == revision && h.workspace.session.canUndo)
        h.ui.answer(decision == "save" ? .save : decision == "discard" ? .discard : .cancel)
        if decision == "save" { h.ui.destinations[0](savedURL) }
        h.scheduler.run()
        if decision == "cancel" {
            #expect(h.workspace.session.documentID == id && h.workspace.session.revision == revision && h.workspace.document.note == "old")
            #expect(h.workspace.sourceURL == nil && h.workspace.session.canUndo && h.workspace.searchText == "keep")
        } else {
            #expect(h.workspace.session.documentID != id && h.workspace.document.note == "next" && h.workspace.sourceURL == url)
            #expect(!h.workspace.isDirty && !h.workspace.session.canUndo && h.close.allowed.isEmpty)
            if decision == "save" { #expect(try QETRCFileDecoder.decode(Data(contentsOf: savedURL), fallbackName: "old").note == "old") }
        }
        #expect(!h.workspace.session.fileRegistry.hasConflictingOperation(h.workspace.session))
    }
}

@Test @MainActor func nativeLifecycleTargetVersionChangeWhilePromptingPreservesCurrentDocument() throws {
    try withNativeDirectory { dir in
        let target = dir.appendingPathComponent("target.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: target)
        let h = NativeHarness(); h.edit()
        let revision = h.workspace.session.revision
        h.workspace.open(target)
        h.scheduler.run()
        try Data("external".utf8).write(to: target)
        h.ui.answer(.discard); h.scheduler.run()
        #expect(h.workspace.session.revision == revision && h.workspace.document.note == "edited" && h.workspace.sourceURL == nil)
        #expect(h.close.allowed.isEmpty && !h.workspace.session.fileRegistry.hasConflictingOperation(h.workspace.session))
    }
}

@Test @MainActor func nativeLifecyclePreparedTargetStaysReservedUntilCancel() throws {
    try withNativeDirectory { dir in
        let url = dir.appendingPathComponent("reserved.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: url)
        let a = NativeHarness(), b = DiagramWorkspace(document: .preview); a.edit()
        a.workspace.requestOpen(url); a.workspace.requestOpen(url); a.scheduler.run(); a.request()
        #expect(a.ui.requests.count == 1)
        var failed = false
        b.session.saveService.save(to: url) { if case .failure = $0 { failed = true } }
        #expect(failed)
        a.ui.answer(.cancel)
        b.open(url); #expect(b.sourceURL == url)
    }
}

@Test @MainActor func nativeLifecycleOpenExistingOtherWindowActivatesWithoutPrompt() throws {
    try withNativeDirectory { dir in
        let url = dir.appendingPathComponent("existing.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: url)
        let a = NativeHarness(), b = DiagramWorkspace(document: .preview); b.open(url); a.edit()
        var activated = 0
        b.session.fileRegistry.attachWindow(session: b.session, windowID: UUID()) { activated += 1 }
        let revision = a.workspace.session.revision
        a.workspace.requestOpen(url)
        a.scheduler.run()
        #expect(activated == 1 && a.ui.requests.isEmpty && a.workspace.session.revision == revision)
    }
}

@MainActor private final class NativeOriginalDelegate: NSObject, NSWindowDelegate {
    var checks = 0, allow = false
    var onClose: (@MainActor () -> Void)?
    func windowShouldClose(_ sender: NSWindow) -> Bool { checks += 1; onClose?(); return allow }
}
@Test @MainActor func nativeLifecycleOriginalDelegateVetoDoesNotReleaseRegistryOrLeaveReusableGate() throws {
    try withNativeDirectory { dir in
        let h = NativeHarness(), original = NativeOriginalDelegate(), url = dir.appendingPathComponent("keep.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: url); h.workspace.sourceURL = url
        h.window.delegate = original
        let bridge = WindowLifecycleBridge(shouldClose: { [weak controller = h.controller] in controller?.shouldClose($0) ?? false })
        bridge.attach(to: h.window)
        h.close.check = { [weak bridge] in bridge?.windowShouldClose($0) ?? false }
        h.edit(); h.request(); h.ui.answer(.discard); h.scheduler.run()
        #expect(h.close.allowed == [false] && original.checks == 1)
        #expect(try h.workspace.session.fileRegistry.existingOwner(of: url) == h.workspace.session.registryID)
        h.request(); #expect(h.ui.requests.count == 2); h.ui.answer(.cancel)
        bridge.detach()
    }
}

@Test @MainActor func nativeLifecycleBackgroundAttachmentStillGuardsBeforeFirstActivation() {
    let h = NativeHarness(); h.edit()
    let attachment = LifecycleAttachmentView(frame: .zero, shouldClose: { [weak controller = h.controller] in controller?.shouldClose($0) ?? false })
    h.window.contentView?.addSubview(attachment)
    let original = NativeOriginalDelegate(); h.window.delegate = original
    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: h.window)
    #expect(!h.window.isKeyWindow && attachment.bridge.isInstalled)
    #expect(!attachment.bridge.windowShouldClose(h.window) && original.checks == 0 && h.ui.requests.count == 1)
    h.ui.answer(.cancel); attachment.bridge.detach()
}

@Test @MainActor func nativeLifecycleOpenHandlerDefersPastFilePanelCompletion() throws {
    try withNativeDirectory { dir in
        let url = dir.appendingPathComponent("deferred.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: url)
        let h = NativeHarness(); h.edit()
        h.workspace.requestOpen(url)
        #expect(h.ui.requests.isEmpty) // don't present from the file-panel callback
        h.scheduler.run()
        #expect(h.ui.requests.count == 1)
        h.ui.answer(.cancel)
    }
}

@Test @MainActor func nativeLifecycleOriginalDelegateMutationMustInvalidateFinalClose() {
    let h = NativeHarness(), original = NativeOriginalDelegate()
    h.window.delegate = original; original.allow = true
    original.onClose = { [weak workspace = h.workspace] in workspace?.session.document.note = "delegate edit" }
    let bridge = WindowLifecycleBridge(shouldClose: { [weak controller = h.controller] in controller?.shouldClose($0) ?? false },
        confirmClose: { [weak controller = h.controller] in controller?.confirmCloseAfterOriginal($0) ?? false })
    bridge.attach(to: h.window)
    h.close.check = { [weak bridge] in bridge?.windowShouldClose($0) ?? false }
    h.request(); h.scheduler.run()
    #expect(h.close.allowed == [false] && h.workspace.isDirty)
    bridge.detach()
}
