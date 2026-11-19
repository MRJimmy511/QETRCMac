import AppKit
import Testing
@testable import QETRCMac

@MainActor private final class QuitPrompt: DocumentLifecyclePrompting {
    var requests: [DocumentLifecycleRequest] = []
    var replies: [UUID: @MainActor (DocumentLifecycleDecision) -> Void] = [:]
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) {
        requests.append(request); replies[request.id] = completion
    }
    func dismiss(requestID: UUID) {}
    func answer(_ decision: DocumentLifecycleDecision, id: UUID? = nil) { replies[id ?? requests.last!.id]?(decision) }
}
@MainActor private final class QuitExecutor: DocumentLifecycleExecuting {
    var targets: [UUID: DocumentSession] = [:]
    var performed = 0
    func session(for windowID: UUID) -> DocumentSession? { targets[windowID] }
    func performLeave(_ request: DocumentLifecycleRequest) { performed += 1 }
}
@MainActor private final class QuitHarness {
    let registry = OpenDocumentRegistry()
    let prompt = QuitPrompt(), executor = QuitExecutor()
    var ids: [UUID] = []
    var jobs: [@MainActor () -> Void] = []
    var replies: [Bool] = []
    var destinations: [@MainActor (URL?) -> Void] = []
    var errors: [Error] = []
    var conflict = false
    var conflictCheck: (() -> Void)?
    lazy var saver = DocumentLifecycleSaveAdapter { [unowned self] _, _, complete in destinations.append(complete) }
    lazy var lifecycle = DocumentLifecycleCoordinator(prompt: prompt, saver: saver, executor: executor)
    lazy var quit = ApplicationTerminationCoordinator(lifecycle: lifecycle,
        targets: { [unowned self] in ids.compactMap { id in executor.targets[id].map { .init(windowID: id, session: $0) } } },
        hasConflict: { [unowned self] in conflictCheck?(); return conflict || registry.hasPendingFileOperations },
        schedule: { [unowned self] in jobs.append($0) },
        reportError: { [unowned self] _, error in errors.append(error) })
    @discardableResult func add(dirty: Bool = true, dependencies: DocumentSaveService.Dependencies = .init()) -> DocumentSession {
        let id = UUID(), session = DocumentSession(document: .preview, saveDependencies: dependencies, fileRegistry: registry)
        ids.append(id); executor.targets[id] = session
        registry.attachWindow(session: session, windowID: id, activate: {})
        if dirty { edit(session) }
        return session
    }
    func edit(_ session: DocumentSession, note: String = UUID().uuidString) {
        session.performTransaction(.init("quit edit")) { $0.note = note; return .changed }
    }
    func run() { while !jobs.isEmpty { jobs.removeFirst()() } }
    @discardableResult func start() -> ApplicationTerminationCoordinator.Disposition {
        quit.requestTermination { [unowned self] in replies.append($0) }
    }
}

@Test @MainActor func terminationAllCleanIsImmediate() {
    let h = QuitHarness(); _ = h.add(dirty: false); _ = h.add(dirty: false)
    #expect(h.start() == .now)
    #expect(h.replies.isEmpty && h.prompt.requests.isEmpty && h.executor.performed == 0)
}
@Test @MainActor func terminationDiscardThenCancelPreservesBothDocuments() {
    let h = QuitHarness(), a = h.add(), b = h.add()
    let revisions = [a.revision, b.revision]
    #expect(h.start() == .later); h.run(); h.prompt.answer(.discard); h.run()
    #expect(h.executor.performed == 0 && h.executor.targets.count == 2)
    h.prompt.answer(.cancel); h.run()
    #expect(h.replies == [false] && a.isDirty && b.isDirty)
    #expect([a.revision, b.revision] == revisions && a.canUndo && b.canUndo)
    #expect(!h.quit.isRunning)
}
@Test @MainActor func terminationBothDiscardConsumesTogetherWithoutClosingWindows() {
    let h = QuitHarness(), a = h.add(), b = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run(); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [true] && a.isDirty && b.isDirty && h.executor.performed == 0)
    #expect(h.ids.allSatisfy { h.lifecycle.activeRequest(for: $0) == nil })
}
@Test @MainActor func terminationEarlierDecisionInvalidatedByNewEdit() {
    let h = QuitHarness(), a = h.add(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run(); h.edit(a)
    h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false] && h.executor.performed == 0)
}

@MainActor private func quitDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e5-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@Test @MainActor func terminationSingleSaveUsesActualDiskAndCheckpoint() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), session = h.add()
        let revision = session.revision, id = session.documentID
        h.start(); h.run(); h.prompt.answer(.save)
        h.destinations.removeFirst()(directory.appendingPathComponent("saved.pyetgr")); h.run()
        #expect(h.replies == [true] && !session.isDirty && session.canUndo)
        #expect(session.documentID == id && session.revision == revision)
        let disk = try QETRCFileDecoder.decode(Data(contentsOf: session.sourceURL!), fallbackName: "test")
        #expect(disk.note == session.document.note)
    }
}
@Test @MainActor func terminationSaveThenCancelKeepsDiskFactAndAllWindows() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add(), b = h.add()
        h.start(); h.run(); h.prompt.answer(.save)
        let target = directory.appendingPathComponent("a.pyetgr")
        h.destinations.removeFirst()(target); h.run(); h.prompt.answer(.cancel); h.run()
        #expect(h.replies == [false] && !a.isDirty && b.isDirty)
        #expect(h.executor.targets.count == 2 && h.executor.performed == 0)
        let actual = try Data(contentsOf: target), expected = try QETRCFileEncoder.encode(a.document)
        #expect(actual == expected)
    }
}
@Test @MainActor func terminationBothSaveActuallyWritesBothBeforeReply() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add(), b = h.add()
        h.start(); h.run(); h.prompt.answer(.save)
        h.destinations.removeFirst()(directory.appendingPathComponent("a.pyetgr")); h.run()
        #expect(h.replies.isEmpty && !a.isDirty && b.isDirty)
        h.prompt.answer(.save); h.destinations.removeFirst()(directory.appendingPathComponent("b.pyetgr")); h.run()
        #expect(h.replies == [true] && !a.isDirty && !b.isDirty && a.canUndo && b.canUndo)
    }
}
@Test @MainActor func terminationDiscardThenFailedSaveDoesNotDiscardFirst() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add()
        let b = h.add(dependencies: .init(writeAtomically: { _, _ in throw CocoaError(.fileWriteNoPermission) }))
        let checkpoint = a.savedStateID
        h.start(); h.run(); h.prompt.answer(.discard); h.run(); h.prompt.answer(.save)
        h.destinations.removeFirst()(directory.appendingPathComponent("b.pyetgr")); h.run()
        #expect(h.replies == [false] && h.errors.count == 1 && a.isDirty && b.isDirty)
        #expect(a.savedStateID == checkpoint && h.executor.targets.count == 2 && h.executor.performed == 0)
    }
}
@Test @MainActor func terminationSavePanelCancelAndRetryRecovers() {
    let h = QuitHarness(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.save); h.destinations.removeFirst()(nil); h.run()
    #expect(h.replies == [false] && !h.quit.isRunning)
    h.start(); h.run(); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false, true])
}
@Test @MainActor func terminationDuplicateRequestsHaveOnePromptAndOneReply() {
    let h = QuitHarness(); _ = h.add()
    #expect(h.start() == .later); h.run()
    #expect(h.start() == .later); #expect(h.start() == .later)
    #expect(h.prompt.requests.count == 1)
    h.prompt.answer(.cancel); h.run(); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false])
}
@Test @MainActor func terminationLateCancelledPromptCannotAffectNextRound() {
    let h = QuitHarness(); _ = h.add()
    h.start(); h.run(); let old = h.prompt.requests.last!.id
    h.prompt.answer(.cancel); h.start(); h.run()
    h.prompt.answer(.discard, id: old); h.run()
    #expect(h.replies == [false] && h.quit.isRunning)
    h.prompt.answer(.discard); h.run(); #expect(h.replies == [false, true])
}
@Test @MainActor func terminationNewWindowInvalidatesCollectedDecisions() {
    let h = QuitHarness(); _ = h.add()
    h.start(); h.run(); _ = h.add(dirty: false); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false] && h.executor.targets.count == 2)
}
@Test @MainActor func terminationWindowGoneInvalidatesWholeRound() {
    let h = QuitHarness(); _ = h.add(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run()
    h.executor.targets.removeValue(forKey: h.ids[0]); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false] && h.executor.performed == 0)
}
@Test @MainActor func terminationSessionReplacementInvalidatesWholeRound() {
    let h = QuitHarness(); _ = h.add(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run()
    h.executor.targets[h.ids[0]] = DocumentSession(document: .preview, fileRegistry: h.registry)
    h.prompt.answer(.discard); h.run(); #expect(h.replies == [false])
}
@Test @MainActor func terminationDocumentReplacementInvalidatesWholeRound() {
    let h = QuitHarness(), a = h.add(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run()
    a.replaceDocument(.preview); h.prompt.answer(.discard); h.run(); #expect(h.replies == [false])
}
@Test @MainActor func terminationUndoRedoSameStateStillInvalidatesDecision() {
    let h = QuitHarness(), a = h.add(); _ = h.add()
    let before = a.revision
    h.start(); h.run(); h.prompt.answer(.discard); h.run()
    a.undo(); a.redo()
    #expect(a.currentStateID == before.stateID && a.generation != before.generation)
    h.prompt.answer(.discard); h.run(); #expect(h.replies == [false])
}
@Test @MainActor func terminationUndoAfterDecisionInvalidatesEvenWhenClean() {
    let h = QuitHarness(), a = h.add(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard); h.run(); a.undo()
    #expect(!a.isDirty)
    h.prompt.answer(.discard); h.run(); #expect(h.replies == [false])
}
@Test @MainActor func terminationFileOperationBeforeOrDuringQuitBlocksExit() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add()
        let permit = try h.registry.reserve(directory.appendingPathComponent("held.pyetgr"), session: a, operation: .export, requestID: UUID())
        #expect(h.start() == .cancel)
        h.registry.release(permit); h.start(); h.run(); h.conflict = true
        h.prompt.answer(.discard); h.run(); #expect(h.replies == [false])
    }
}
@Test @MainActor func terminationExistingCloseIntentDoesNotStealOrDuplicatePrompt() {
    let h = QuitHarness(); _ = h.add()
    h.lifecycle.requestLeave(windowID: h.ids[0], intent: .closeWindow) { _ in }
    #expect(h.start() == .cancel && h.prompt.requests.count == 1)
    #expect(h.lifecycle.activeRequest(for: h.ids[0])?.intent == .closeWindow)
    h.prompt.answer(.cancel)
    h.start(); h.run(); h.prompt.answer(.discard); h.run(); #expect(h.replies == [true])
}
@Test @MainActor func terminationConflictingCloseCannotConsumeExitAuthorization() {
    let h = QuitHarness(); _ = h.add()
    h.start(); h.run()
    let submission = h.lifecycle.requestLeave(windowID: h.ids[0], intent: .closeWindow) { _ in }
    guard case .conflict = submission else { Issue.record("Close must not join exit"); return }
    h.prompt.answer(.cancel); h.run(); #expect(h.replies == [false])
    #expect(h.lifecycle.activeRequest(for: h.ids[0]) == nil)
}
@Test @MainActor func terminationProtectedSourceRequiresSafeDestination() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add(dirty: false)
        let source = directory.appendingPathComponent("lossy.pyetgr")
        let bytes = Data(#"{"line":{"name":"test","stations":[]},"trains":[{"timetable":[]}]}"#.utf8)
        try bytes.write(to: source)
        let loaded = try DocumentLoadService.load(from: source)
        a.replaceDocument(loaded.document, importMetadata: loaded.metadata); a.sourceURL = source; h.edit(a)
        h.start(); h.run(); h.prompt.answer(.save)
        #expect(h.destinations.count == 1)
        h.destinations.removeFirst()(source); h.run()
        let sourceAfter = try Data(contentsOf: source)
        #expect(h.replies == [false] && a.isDirty && sourceAfter == bytes)
        h.start(); h.run(); h.prompt.answer(.save); h.destinations.removeFirst()(nil); h.run()
        #expect(h.replies == [false, false])
    }
}
@Test @MainActor func terminationRegistryOccupiedSaveCannotExit() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add(), b = h.add(dirty: false)
        let occupied = directory.appendingPathComponent("occupied.pyetgr")
        try QETRCFileEncoder.encode(b.document).write(to: occupied); b.sourceURL = occupied
        h.start(); h.run(); h.prompt.answer(.save); h.destinations.removeFirst()(occupied); h.run()
        #expect(h.replies == [false] && a.isDirty && h.errors.count == 1)
    }
}
@Test @MainActor func terminationSaveWithReentrantEditCannotExit() throws {
    try quitDirectory { directory in
        let h = QuitHarness()
        var onWrite: (() -> Void)?
        let a = h.add(dependencies: .init(writeAtomically: { bytes, url in try bytes.write(to: url, options: .atomic); onWrite?() }))
        onWrite = { h.edit(a) }
        h.start(); h.run(); h.prompt.answer(.save)
        h.destinations.removeFirst()(directory.appendingPathComponent("a.pyetgr")); h.run()
        #expect(h.replies == [false] && a.isDirty && a.lastConfirmedSave != nil)
        onWrite = nil
    }
}
@Test @MainActor func terminationBatchGrantCannotBeConsumedTwiceOrForClose() throws {
    let h = QuitHarness(); _ = h.add()
    var grant: DocumentLeaveAuthorization?
    h.lifecycle.requestLeave(windowID: h.ids[0], intent: .applicationExit) { if case .authorized(let value) = $0 { grant = value } }
    h.prompt.answer(.discard)
    let value = try #require(grant)
    #expect(h.lifecycle.consumeApplicationExit([value]))
    #expect(!h.lifecycle.consumeApplicationExit([value]) && !h.lifecycle.consume(value))
    #expect(h.executor.performed == 0)
}

@Test @MainActor func terminationNativeDelegatePairsOneLaterWithOneReply() {
    let h = QuitHarness(); _ = h.add()
    var actualReplies: [Bool] = []
    let bridge = ApplicationLifecycleBridge(requestTermination: { complete in h.quit.requestTermination(reply: complete) },
                                             reply: { actualReplies.append($0) })
    #expect(bridge.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
    h.run()
    #expect(bridge.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
    #expect(bridge.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
    h.prompt.answer(.cancel); h.run(); h.prompt.answer(.discard); h.run()
    #expect(actualReplies == [false])
    #expect(bridge.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
    h.run(); h.prompt.answer(.discard); h.run()
    #expect(actualReplies == [false, true])
}
@Test @MainActor func terminationFailedSaveThenActualRetrySucceeds() throws {
    try quitDirectory { directory in
        let h = QuitHarness()
        var fail = true
        let a = h.add(dependencies: .init(writeAtomically: { data, url in
            if fail { throw CocoaError(.fileWriteNoPermission) }
            try data.write(to: url, options: .atomic)
        }))
        let url = directory.appendingPathComponent("retry.pyetgr")
        h.start(); h.run(); h.prompt.answer(.save); h.destinations.removeFirst()(url); h.run()
        #expect(h.replies == [false] && a.isDirty && !h.quit.isRunning)
        fail = false
        h.start(); h.run(); h.prompt.answer(.save); h.destinations.removeFirst()(url); h.run()
        #expect(h.replies == [false, true] && !a.isDirty)
    }
}
@Test @MainActor func terminationFinalCheckRejectsReentrantRosterChange() {
    let h = QuitHarness(); _ = h.add()
    h.start(); h.run(); h.prompt.answer(.discard)
    h.conflictCheck = { h.conflictCheck = nil; _ = h.add(dirty: false) }
    h.run(); #expect(h.replies == [false] && h.executor.performed == 0)
}
@Test @MainActor func terminationBatchFailureConsumesNoPartialAuthorization() throws {
    let h = QuitHarness(), a = h.add(); _ = h.add()
    var grants: [DocumentLeaveAuthorization] = []
    for id in h.ids {
        h.lifecycle.requestLeave(windowID: id, intent: .applicationExit) { if case .authorized(let value) = $0 { grants.append(value) } }
        h.prompt.answer(.discard)
    }
    #expect(grants.count == 2)
    h.edit(a)
    #expect(!h.lifecycle.consumeApplicationExit(grants))
    #expect(h.ids.allSatisfy { h.lifecycle.activeRequest(for: $0) != nil })
    for grant in grants { h.lifecycle.cancel(windowID: grant.request.windowID, requestID: grant.request.id) }
}

@MainActor private final class QuitNativeUI: DocumentWindowLifecycleUI {
    let prompt = QuitPrompt()
    func bind(window: NSWindow, id: UUID) {}
    func unbind(id: UUID) {}
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) { prompt.present(request, completion: completion) }
    func dismiss(requestID: UUID) { prompt.dismiss(requestID: requestID) }
    func chooseDestination(_ request: DocumentLifecycleRequest, name: String, completion: @escaping @MainActor (URL?) -> Void) { completion(nil) }
    func showError(_ error: Error, windowID: UUID) {}
}
@MainActor private final class QuitNativeHarness {
    let ui = QuitNativeUI()
    let id = UUID(), workspace: DiagramWorkspace, window: NSWindow
    var registry: OpenDocumentRegistry { workspace.session.fileRegistry }
    var jobs: [@MainActor () -> Void] = []
    var replies: [Bool] = []
    var closes = 0
    lazy var controller: DocumentWindowLifecycleController = DocumentWindowLifecycleController(ui: ui, fileRegistry: registry,
        schedule: { [unowned self] in jobs.append($0) }, performClose: { [unowned self] window in
            if controller.shouldClose(window) && controller.confirmCloseAfterOriginal(window) { closes += 1 }
        })
    init() {
        _ = NSApplication.shared
        workspace = DiagramWorkspace(document: .preview)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        workspace.addTrain()
        registry.attachWindow(session: workspace.session, windowID: id, activate: {})
        controller.register(windowID: id, window: window, workspace: workspace)
    }
    func run() { while !jobs.isEmpty { jobs.removeFirst()() } }
    func start() -> ApplicationTerminationCoordinator.Disposition { controller.requestTermination { [unowned self] in replies.append($0) } }
}
@Test @MainActor func terminationNativeQuitBlocksCloseAndReplacementThenRestoresClose() {
    let h = QuitNativeHarness()
    #expect(h.start() == .later); h.run()
    let docID = h.workspace.session.documentID
    #expect(!h.controller.shouldClose(h.window))
    h.controller.requestReplacement(URL(fileURLWithPath: "/unavailable-test.pyetgr"), windowID: h.id)
    #expect(h.ui.prompt.requests.count == 1 && h.workspace.session.documentID == docID)
    h.ui.prompt.answer(.cancel); h.run()
    #expect(h.replies == [false] && h.closes == 0)
    #expect(!h.controller.shouldClose(h.window)); h.ui.prompt.answer(.discard); h.run()
    #expect(h.closes == 1)
    h.controller.windowDidClose(windowID: h.id)
}
@Test @MainActor func terminationNativeExistingClosePromptIsNotStolen() {
    let h = QuitNativeHarness()
    #expect(!h.controller.shouldClose(h.window))
    #expect(h.start() == .cancel && h.ui.prompt.requests.count == 1)
    h.ui.prompt.answer(.cancel); h.run()
    #expect(h.start() == .later); h.run(); h.ui.prompt.answer(.cancel); h.run()
    #expect(h.replies == [false] && h.closes == 0)
    h.controller.windowDidClose(windowID: h.id)
}
@Test @MainActor func terminationRegistryIncludesBackgroundAndMinimizedWindows() {
    let h = QuitNativeHarness()
    h.window.miniaturize(nil)
    #expect(h.registry.activeWindows.map(\.windowID) == [h.id])
    #expect(h.start() == .later); h.run()
    #expect(h.ui.prompt.requests.first?.windowID == h.id)
    h.ui.prompt.answer(.cancel); h.run(); #expect(h.replies == [false])
    h.controller.windowDidClose(windowID: h.id)
    h.registry.windowClosed(sessionID: h.workspace.session.registryID, windowID: h.id)
    #expect(h.registry.activeWindows.isEmpty)
}

@Test @MainActor func terminationEarlierCleanGrantCannotIgnoreLaterEdit() {
    let h = QuitHarness(), a = h.add(dirty: false); _ = h.add()
    h.start(); h.run()
    #expect(h.prompt.requests.count == 1 && h.prompt.requests[0].windowID == h.ids[1])
    h.edit(a); h.prompt.answer(.discard); h.run()
    #expect(h.replies == [false] && a.isDirty)
}
@Test @MainActor func terminationSavedGrantUndoRedoToSameCleanStateIsStillStale() throws {
    try quitDirectory { directory in
        let h = QuitHarness(), a = h.add(); _ = h.add()
        h.start(); h.run(); h.prompt.answer(.save)
        h.destinations.removeFirst()(directory.appendingPathComponent("a.pyetgr")); h.run()
        let saved = a.revision
        a.undo(); a.redo()
        #expect(!a.isDirty && a.currentStateID == saved.stateID && a.generation != saved.generation)
        h.prompt.answer(.discard); h.run()
        #expect(h.replies == [false] && a.lastConfirmedSave?.revision == saved)
    }
}
@Test @MainActor func terminationIncomingOpenBlocksEvenAnEmptyApplication() throws {
    try quitDirectory { directory in
        let h = QuitHarness()
        let token = try h.registry.reserveIncomingOpen(directory.appendingPathComponent("pending.pyetgr"))
        #expect(h.start() == .cancel && h.replies.isEmpty)
        h.registry.releaseIncomingOpen(token)
        #expect(h.start() == .now)
    }
}
