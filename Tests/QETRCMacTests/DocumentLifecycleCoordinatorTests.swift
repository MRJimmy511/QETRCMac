import Foundation
import Testing
@testable import QETRCMac

@MainActor private final class LifecycleBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}
@MainActor private final class LifecycleWeak<Value: AnyObject> { weak var value: Value? }

@MainActor private final class LifecyclePrompt: DocumentLifecyclePrompting {
    var requests: [DocumentLifecycleRequest] = []
    var replies: [UUID: @MainActor (DocumentLifecycleDecision) -> Void] = [:]
    var dismissed: [UUID] = []
    var onDismiss: (@MainActor (UUID) -> Void)?
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) {
        requests.append(request); replies[request.id] = completion
    }
    func dismiss(requestID: UUID) { dismissed.append(requestID); onDismiss?(requestID) }
    func answer(_ decision: DocumentLifecycleDecision, id: UUID? = nil) {
        guard let id = id ?? requests.last?.id else { return }
        replies[id]?(decision)
    }
}

@MainActor private final class LifecycleExecutor: DocumentLifecycleExecuting {
    private final class Reference {
        weak var session: DocumentSession?
        init(_ session: DocumentSession) { self.session = session }
    }
    private var targets: [UUID: Reference] = [:]
    var performed: [DocumentLifecycleRequest] = []
    func bind(_ session: DocumentSession, to window: UUID) { targets[window] = Reference(session) }
    func session(for windowID: UUID) -> DocumentSession? { targets[windowID]?.session }
    func performLeave(_ request: DocumentLifecycleRequest) { performed.append(request) }
}

@MainActor private final class LifecycleReplies {
    var values: [DocumentLifecycleResult] = []
    var authorization: DocumentLeaveAuthorization? {
        guard case .authorized(let value) = values.last else { return nil }
        return value
    }
    func receive(_ value: DocumentLifecycleResult) { values.append(value) }
}

@MainActor private struct LifecycleHarness {
    let window = UUID()
    let session: DocumentSession
    let prompt = LifecyclePrompt()
    let executor = LifecycleExecutor()
    let replies = LifecycleReplies()
    let coordinator: DocumentLifecycleCoordinator
    init(session: DocumentSession = DocumentSession(document: .preview),
         saver: any DocumentLifecycleSaving = DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in complete(nil) }),
         conflict: @escaping @MainActor (DocumentSession) -> Bool = { _ in false }) {
        self.session = session
        coordinator = DocumentLifecycleCoordinator(prompt: prompt, saver: saver, executor: executor,
                                                    hasConflictingOperation: conflict)
        executor.bind(session, to: window)
    }
    @discardableResult func request(_ intent: DocumentLifecycleIntent = .closeWindow) -> DocumentLifecycleSubmission {
        coordinator.requestLeave(windowID: window, intent: intent, completion: replies.receive)
    }
}

@MainActor private func lifecycleEdit(_ session: DocumentSession, _ note: String = "edited") {
    session.performTransaction(.init("lifecycle edit")) { document in document.note = note; return .changed }
}

@MainActor private func withLifecycleDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e1-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@Test @MainActor func lifecycleCoordinatorCleanAuthorizationIsBoundAndSingleUse() throws {
    let h = LifecycleHarness()
    h.request()
    let authorization = try #require(h.replies.authorization)
    #expect(authorization.request.sessionID == ObjectIdentifier(h.session))
    #expect(authorization.request.documentID == h.session.documentID)
    #expect(authorization.request.revision == h.session.revision)
    #expect(authorization.request.windowID == h.window)
    #expect(h.prompt.requests.isEmpty && h.executor.performed.isEmpty)
    #expect(h.coordinator.consume(authorization))
    #expect(!h.coordinator.consume(authorization))
    #expect(h.executor.performed.count == 1 && h.coordinator.activeRequest(for: h.window) == nil)
}

@Test @MainActor func lifecycleCoordinatorDiscardDoesNotChangeCheckpointOrHistory() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    let bytes = try QETRCFileEncoder.encode(h.session.document)
    let revision = h.session.revision, saved = h.session.savedStateID
    h.request(); h.prompt.answer(.discard)
    let authorization = try #require(h.replies.authorization)
    #expect(h.session.revision == revision && h.session.savedStateID == saved && h.session.isDirty)
    #expect(h.session.canUndo && !h.session.canRedo)
    #expect(try QETRCFileEncoder.encode(h.session.document) == bytes)
    #expect(h.coordinator.consume(authorization))
    #expect(h.session.isDirty && h.replies.values.count == 1)
}

@Test @MainActor func lifecycleCoordinatorCancelRestoresIdleAndIgnoresOldPrompt() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    let bytes = try QETRCFileEncoder.encode(h.session.document)
    let revision = h.session.revision
    h.request()
    let old = try #require(h.prompt.requests.last?.id)
    h.prompt.answer(.cancel)
    #expect(h.coordinator.activeRequest(for: h.window) == nil)
    h.request()
    let current = try #require(h.prompt.requests.last?.id)
    h.prompt.answer(.discard, id: old)
    #expect(h.replies.values.count == 1 && h.executor.performed.isEmpty)
    #expect(h.coordinator.activeRequest(for: h.window)?.id == current)
    #expect(h.session.revision == revision)
    #expect(try QETRCFileEncoder.encode(h.session.document) == bytes)
    h.prompt.answer(.discard, id: current)
    #expect(h.replies.authorization != nil)
}

@Test @MainActor func lifecycleCoordinatorRealSaveWaitsForIdleAndWritesCapturedDocument() throws {
    try withLifecycleDirectory { directory in
        let h = LifecycleHarness()
        let target = directory.appendingPathComponent("saved.pyetgr")
        h.session.sourceURL = target
        lifecycleEdit(h.session)
        let revision = h.session.revision
        h.request(); h.prompt.answer(.save)
        let authorization = try #require(h.replies.authorization)
        #expect(h.session.lastConfirmedSave?.revision == revision)
        #expect(!h.session.isDirty && h.session.canUndo)
        #expect(!h.session.saveService.hasPendingRequests)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: target), fallbackName: "saved").note == "edited")
        #expect(h.coordinator.consume(authorization))
    }
}

@Test @MainActor func lifecycleCoordinatorDuplicateAndConflictingIntentsDoNotDuplicatePrompt() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    let first = h.request(), second = h.request()
    let id = try #require(h.prompt.requests.last?.id)
    #expect(first == .started(id) && second == .joined(id))
    let conflicting = h.coordinator.requestLeave(windowID: h.window, intent: .applicationExit, completion: h.replies.receive)
    #expect(conflicting == .conflict(activeRequestID: id))
    #expect(h.prompt.requests.count == 1 && h.coordinator.activeRequest(for: h.window)?.id == id)
    h.prompt.answer(.discard)
    #expect(h.replies.values.count == 3)
    let token = try #require(h.replies.authorization)
    #expect(h.coordinator.consume(token))
    #expect(!h.coordinator.consume(token))
}

@Test @MainActor func lifecycleCoordinatorDiscardAuthorizationRejectsSameStateDifferentGeneration() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    h.request(); h.prompt.answer(.discard)
    let token = try #require(h.replies.authorization)
    lifecycleEdit(h.session, "later")
    #expect(h.session.undo())
    #expect(h.session.currentStateID == token.request.revision.stateID)
    #expect(h.session.generation != token.request.revision.generation)
    #expect(!h.coordinator.consume(token) && h.executor.performed.isEmpty)
    #expect(h.coordinator.activeRequest(for: h.window) == nil)
}

@Test @MainActor func lifecycleCoordinatorUntitledSaveAndDestinationCancellation() throws {
    try withLifecycleDirectory { directory in
        var selections: [@MainActor (URL?) -> Void] = []
        let saver = DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in selections.append(complete) })
        let h = LifecycleHarness(saver: saver)
        lifecycleEdit(h.session)
        let revision = h.session.revision, checkpoint = h.session.savedStateID
        h.request(); h.prompt.answer(.save)
        #expect(h.coordinator.activeRequest(for: h.window)?.phase == .saving)
        selections[0](nil)
        #expect(h.coordinator.activeRequest(for: h.window) == nil)
        #expect(h.session.revision == revision && h.session.savedStateID == checkpoint)
        #expect(h.session.sourceURL == nil && h.session.isDirty && h.session.canUndo)
        if case .cancelled = h.replies.values.last {} else { Issue.record("expected destination cancellation") }
        h.request(); h.prompt.answer(.save)
        let target = directory.appendingPathComponent("first.pyetgr")
        selections[1](target)
        let token = try #require(h.replies.authorization)
        selections[1](directory.appendingPathComponent("duplicate.pyetgr"))
        #expect(h.replies.values.count == 2 && !h.session.isDirty && h.session.sourceURL == target)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("duplicate.pyetgr").path))
        #expect(h.coordinator.consume(token))
    }
}

@Test(arguments: ["encoding", "writing"])
@MainActor func lifecycleCoordinatorSaveFailurePreservesFileCheckpointAndCanRetry(_ failure: String) throws {
    try withLifecycleDirectory { directory in
        let target = directory.appendingPathComponent("existing.pyetgr")
        let original = Data("original file".utf8)
        try original.write(to: target)
        let reject = LifecycleBox(true)
        let session = DocumentSession(document: .preview, saveDependencies: .init(encode: { document in
            if reject.value && failure == "encoding" { throw CocoaError(.fileWriteInapplicableStringEncoding) }
            return try QETRCFileEncoder.encode(document)
        }, writeAtomically: { data, url in
            if reject.value && failure == "writing" { throw CocoaError(.fileWriteNoPermission) }
            try data.write(to: url, options: .atomic)
        }))
        let h = LifecycleHarness(session: session)
        session.sourceURL = target; lifecycleEdit(session)
        let revision = session.revision, checkpoint = session.savedStateID
        h.request(); h.prompt.answer(.save)
        if case .saveFailed(let error) = h.replies.values.last {
            #expect((error as NSError).domain == NSCocoaErrorDomain)
        } else { Issue.record("save error was not preserved") }
        #expect(h.coordinator.activeRequest(for: h.window) == nil && h.executor.performed.isEmpty)
        #expect(session.revision == revision && session.savedStateID == checkpoint && session.isDirty)
        #expect(session.sourceURL == target && session.canUndo && !session.canRedo)
        #expect(try Data(contentsOf: target) == original)
        reject.value = false
        h.request(); h.prompt.answer(.save)
        #expect(h.replies.authorization != nil && !session.isDirty)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: target), fallbackName: "retry").note == "edited")
    }
}

@Test(arguments: ["edit", "undo", "redo", "same-state", "new", "open", "direct", "legacy"])
@MainActor func lifecycleCoordinatorRealSaveInterleavingsRejectObsoletePermission(_ operation: String) throws {
    try withLifecycleDirectory { directory in
        let target = directory.appendingPathComponent("captured.pyetgr")
        let opened = directory.appendingPathComponent("opened.pyetgr")
        try QETRCFileEncoder.encode(.preview).write(to: opened)
        let reference = LifecycleWeak<DiagramWorkspace>()
        var didInterleave = false
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            let workspace = reference.value!
            if !didInterleave {
                didInterleave = true
                switch operation {
                case "edit": workspace.addTrain()
                case "undo": workspace.undo()
                case "redo": workspace.redo()
                case "same-state": workspace.addTrain(); workspace.undo()
                case "new": workspace.newDiagram()
                case "open": workspace.open(opened)
                case "direct": workspace.document.note = "legacy direct write"
                case "legacy": workspace.addPage()
                default: break
                }
            }
            try data.write(to: url, options: .atomic)
        }))
        reference.value = workspace
        let h = LifecycleHarness(session: workspace.session)
        workspace.sourceURL = target
        workspace.addTypeRule()
        if operation == "redo" { workspace.addTrain(); workspace.undo() }
        let captured = try QETRCFileEncoder.encode(workspace.document)
        let originalRevision = h.session.revision, originalIdentity = h.session.documentID
        h.request(); h.prompt.answer(.save)
        #expect(try Data(contentsOf: target) == captured)
        #expect(h.session.saveService.lastDiskWrite?.documentID == originalIdentity)
        #expect(h.session.saveService.lastDiskWrite?.revision == originalRevision)
        #expect(h.coordinator.activeRequest(for: h.window) == nil && h.executor.performed.isEmpty)
        if case .invalidatedDuringSave(let reason, outcome: .saved(let result)) = h.replies.values.last {
            #expect(reason == ((operation == "new" || operation == "open") ? .documentReplaced : .revisionChanged))
            #expect(result.receipt.revision == originalRevision && result.receipt.documentID == originalIdentity)
            if operation == "same-state" { #expect(result.confirmation == .interveningChanges(contentMatches: true)) }
            if operation == "new" || operation == "open" { #expect(result.confirmation == .differentDocument) }
        } else { Issue.record("obsolete save must not grant leave") }
        if operation == "new" || operation == "open" {
            #expect(h.session.documentID != originalIdentity && h.session.lastConfirmedSave == nil)
            #expect(h.session.sourceURL == (operation == "open" ? opened : nil))
        } else {
            #expect(h.session.savedStateID == originalRevision.stateID)
            #expect(h.session.isDirty == (operation != "same-state"))
            if operation == "same-state" {
                #expect(h.session.currentStateID == originalRevision.stateID && h.session.generation > originalRevision.generation)
            }
        }
        // New request evaluates the latest revision, including a clean state
        // restored by undo; the rejected request never becomes valid again.
        h.request()
        if h.replies.authorization == nil { h.prompt.answer(.discard) }
        let retry = try #require(h.replies.authorization)
        #expect(retry.request.revision == h.session.revision)
        #expect(h.coordinator.consume(retry))
    }
}

@Test(arguments: ["edit", "undo", "redo", "same-state", "new", "session"])
@MainActor func lifecycleCoordinatorIssuedGrantIsRevalidatedAtConsumption(_ change: String) throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session, "B"); lifecycleEdit(h.session, "C"); _ = h.session.undo()
    h.request(); h.prompt.answer(.discard)
    let token = try #require(h.replies.authorization)
    let replacement = DocumentSession(document: .preview)
    switch change {
    case "edit": lifecycleEdit(h.session, "D")
    case "undo": _ = h.session.undo()
    case "redo": _ = h.session.redo()
    case "same-state": _ = h.session.redo(); _ = h.session.undo()
    case "new": h.session.replaceDocument(.preview)
    case "session": h.executor.bind(replacement, to: h.window)
    default: break
    }
    #expect(!h.coordinator.consume(token))
    #expect(h.executor.performed.isEmpty && h.coordinator.activeRequest(for: h.window) == nil)
    #expect(h.replies.values.count == 1)
}

@Test @MainActor func lifecycleCoordinatorLateDestinationCannotWriteAfterCancelOrReplacement() throws {
    try withLifecycleDirectory { directory in
        var selections: [@MainActor (URL?) -> Void] = []
        let h = LifecycleHarness(saver: DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in selections.append(complete) }))
        lifecycleEdit(h.session)
        h.request(); h.prompt.answer(.save)
        #expect(h.coordinator.cancel(windowID: h.window))
        h.session.replaceDocument(.preview)
        let revision = h.session.revision
        h.request()
        let current = try #require(h.replies.authorization)
        let target = directory.appendingPathComponent("stale.pyetgr")
        selections[0](target)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(h.session.revision == revision && h.session.sourceURL == nil && !h.session.isDirty)
        #expect(h.replies.values.count == 2)
        #expect(h.coordinator.consume(current))
    }
}

@Test @MainActor func lifecycleCoordinatorPromptChangedBeforeReplyIsInvalidated() {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    h.request()
    lifecycleEdit(h.session, "edited while prompt open")
    h.prompt.answer(.discard)
    if case .invalidated(.revisionChanged) = h.replies.values.last {} else { Issue.record("stale decision accepted") }
    #expect(h.coordinator.activeRequest(for: h.window) == nil && h.executor.performed.isEmpty)
    h.request(); h.prompt.answer(.cancel)
    #expect(h.prompt.requests.count == 2)
}

@Test @MainActor func lifecycleCoordinatorDuplicateWhileSavingJoinsAndExitConflicts() throws {
    try withLifecycleDirectory { directory in
        var choose: (@MainActor (URL?) -> Void)?
        let h = LifecycleHarness(saver: DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in choose = complete }))
        lifecycleEdit(h.session)
        h.request(); h.prompt.answer(.save)
        let id = try #require(h.coordinator.activeRequest(for: h.window)?.id)
        #expect(h.request() == .joined(id))
        #expect(h.request(.applicationExit) == .conflict(activeRequestID: id))
        #expect(h.prompt.requests.count == 1 && h.coordinator.activeRequest(for: h.window)?.phase == .saving)
        choose?(directory.appendingPathComponent("saved.pyetgr"))
        let token = try #require(h.replies.authorization)
        #expect(h.replies.values.count == 3 && h.coordinator.consume(token))
        #expect(h.executor.performed.last?.intent == .closeWindow)
    }
}

@Test @MainActor func lifecycleCoordinatorLateSaveResultCannotCompleteNewRequest() throws {
    try withLifecycleDirectory { directory in
        let saver = HeldLifecycleSaver()
        let h = LifecycleHarness(saver: saver)
        h.session.sourceURL = directory.appendingPathComponent("real.pyetgr")
        lifecycleEdit(h.session)
        h.request(); h.prompt.answer(.save)
        #expect(!h.session.isDirty && h.coordinator.activeRequest(for: h.window)?.phase == .saving)
        #expect(h.coordinator.cancel(windowID: h.window))
        h.request(.applicationExit)
        let next = try #require(h.replies.authorization)
        saver.deliver?(); saver.deliver?()
        #expect(h.replies.values.count == 2 && h.coordinator.activeRequest(for: h.window)?.id == next.request.id)
        #expect(h.coordinator.consume(next) && h.executor.performed.last?.intent == .applicationExit)
    }
}

@MainActor private final class HeldLifecycleSaver: DocumentLifecycleSaving {
    var deliver: (@MainActor () -> Void)?
    func save(session: DocumentSession, request: DocumentLifecycleRequest,
              isCurrent: @escaping @MainActor () -> Bool,
              completion: @escaping @MainActor (DocumentLifecycleSaveOutcome) -> Void) {
        DocumentLifecycleSaveAdapter(chooseDestination: { _, _, callback in callback(nil) })
            .save(session: session, request: request, isCurrent: isCurrent) { outcome in
                self.deliver = { completion(outcome) }
            }
    }
}

@Test @MainActor func lifecycleCoordinatorBusySaveCannotGrantCleanDocumentPermission() throws {
    try withLifecycleDirectory { directory in
        var h: LifecycleHarness!
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            h.request()
            #expect(h.session.saveService.hasPendingRequests)
            #expect(h.replies.authorization == nil && h.coordinator.activeRequest(for: h.window) == nil)
            try data.write(to: url, options: .atomic)
        }))
        h = LifecycleHarness(session: session)
        session.saveService.save(to: directory.appendingPathComponent("clean.pyetgr"))
        if case .denied(.conflictingFileOperation) = h.replies.values.last {} else { Issue.record("active save was not blocked") }
        h.request()
        #expect(h.replies.authorization != nil)
    }
}

@Test @MainActor func lifecycleCoordinatorExternalConflictAndFakeCapabilityCannotBypassChecks() throws {
    let conflict = LifecycleBox(true)
    let h = LifecycleHarness(conflict: { _ in conflict.value })
    h.request()
    #expect(h.replies.authorization == nil && h.coordinator.activeRequest(for: h.window) == nil)
    conflict.value = false
    h.request()
    let token = try #require(h.replies.authorization)
    let lookalike = DocumentLeaveAuthorization(request: token.request, reason: .discarded)
    #expect(!h.coordinator.consume(lookalike))
    #expect(h.coordinator.activeRequest(for: h.window)?.id == token.request.id)
    conflict.value = true
    #expect(!h.coordinator.consume(token))
    conflict.value = false
    h.request()
    #expect(h.coordinator.consume(try #require(h.replies.authorization)))
}

@Test @MainActor func lifecycleCoordinatorCancellationDoesNotMutateWorkspaceOrUndoRedo() throws {
    try withLifecycleDirectory { directory in
        let workspace = DiagramWorkspace(document: .preview)
        workspace.addPage(); workspace.addTrain(); workspace.undo()
        workspace.selectedTrainID = workspace.document.trains.first?.id
        workspace.scale = 2; workspace.searchText = "keep"; workspace.isInspectorVisible = false
        let target = directory.appendingPathComponent("unchanged.pyetgr")
        let sentinel = Data("unchanged disk".utf8)
        try sentinel.write(to: target); workspace.sourceURL = target
        let h = LifecycleHarness(session: workspace.session)
        let content = try QETRCFileEncoder.encode(workspace.document)
        let revision = h.session.revision, checkpoint = h.session.savedStateID
        let selected = workspace.selectedTrainID, windowState = workspace.windowState, status = workspace.status
        h.request(); h.prompt.answer(.cancel)
        #expect(workspace.session === h.session && workspace.windowState === windowState)
        #expect(h.session.revision == revision && h.session.savedStateID == checkpoint)
        #expect(h.session.sourceURL == target && h.session.canUndo && h.session.canRedo)
        #expect(workspace.selectedTrainID == selected && workspace.scale == 2 && workspace.searchText == "keep")
        #expect(!workspace.isInspectorVisible && workspace.status == status)
        #expect(try QETRCFileEncoder.encode(workspace.document) == content)
        #expect(try Data(contentsOf: target) == sentinel)
    }
}

@Test @MainActor func lifecycleCoordinatorReentrantPromptDismissalCannotAuthorizeChangedState() {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    h.prompt.onDismiss = { _ in lifecycleEdit(h.session, "changed during dismissal") }
    h.request(); h.prompt.answer(.discard)
    #expect(h.replies.authorization == nil && h.executor.performed.isEmpty)
    #expect(h.coordinator.activeRequest(for: h.window) == nil)
}

@Test @MainActor func lifecycleCoordinatorDifferentWindowsAndReplacementTargetsStayIndependent() throws {
    let h = LifecycleHarness()
    let second = DocumentSession(document: .preview), otherWindow = UUID()
    h.executor.bind(second, to: otherWindow)
    lifecycleEdit(h.session)
    h.request()
    let target = URL(fileURLWithPath: "/not-opened/replacement.pyetgr")
    let other = LifecycleReplies()
    h.coordinator.requestLeave(windowID: otherWindow, intent: .replaceDocument(target), completion: other.receive)
    let token = try #require(other.authorization)
    #expect(h.coordinator.consume(token))
    #expect(h.executor.performed.last?.windowID == otherWindow)
    #expect(h.executor.performed.last?.intent == .replaceDocument(target))
    #expect(h.coordinator.activeRequest(for: h.window)?.phase == .awaitingDecision)
    h.prompt.answer(.cancel)
    #expect(h.session.isDirty && !second.isDirty)
}

@Test @MainActor func lifecycleCoordinatorMissingOrDeallocatedTargetRecovers() {
    let prompt = LifecyclePrompt(), executor = LifecycleExecutor(), replies = LifecycleReplies()
    let coordinator = DocumentLifecycleCoordinator(prompt: prompt,
        saver: DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in complete(nil) }), executor: executor)
    let window = UUID()
    #expect(coordinator.requestLeave(windowID: window, intent: .closeWindow, completion: replies.receive) == .unavailable)
    var session: DocumentSession? = DocumentSession(document: .preview)
    executor.bind(session!, to: window)
    lifecycleEdit(session!)
    coordinator.requestLeave(windowID: window, intent: .closeWindow, completion: replies.receive)
    let weakSession = LifecycleWeak<DocumentSession>()
    weakSession.value = session
    session = nil
    #expect(weakSession.value == nil)
    prompt.answer(.discard)
    #expect(coordinator.activeRequest(for: window) == nil && executor.performed.isEmpty)
}

@Test @MainActor func lifecycleSaveIdleNotificationPreservesFIFOAndWaitsThroughQueuedWrites() throws {
    try withLifecycleDirectory { directory in
        var events: [String] = []
        var session: DocumentSession!
        let first = directory.appendingPathComponent("first.pyetgr"), second = directory.appendingPathComponent("second.pyetgr")
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            events.append(url == first ? "write1" : "write2")
            #expect(session.saveService.hasPendingRequests)
            if url == first {
                session.saveService.whenIdle { events.append("idle"); #expect(!session.saveService.hasPendingRequests) }
                session.saveService.save(to: second) { _ in events.append("complete2") }
            }
            try data.write(to: url, options: .atomic)
        }))
        session.saveService.save(to: first) { _ in events.append("complete1") }
        #expect(events == ["write1", "complete1", "write2", "complete2", "idle"])
        var immediate = false
        session.saveService.whenIdle { immediate = true }
        #expect(immediate)
    }
}

@Test @MainActor func lifecycleCoordinatorChangedDocumentSupersedesOldPromptWithoutDuplicateCompletion() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session, "B"); h.request()
    let old = try #require(h.prompt.requests.last?.id)
    lifecycleEdit(h.session, "C"); h.request()
    let current = try #require(h.prompt.requests.last?.id)
    #expect(old != current && h.replies.values.count == 1)
    h.prompt.answer(.save, id: old); h.prompt.answer(.discard, id: old)
    #expect(h.coordinator.activeRequest(for: h.window)?.id == current && h.replies.values.count == 1)
    h.prompt.answer(.discard, id: current)
    let token = try #require(h.replies.authorization)
    h.prompt.answer(.cancel, id: current); h.prompt.answer(.save, id: current)
    #expect(h.replies.values.count == 2)
    #expect(h.coordinator.consume(token))
}

@Test @MainActor func lifecycleCoordinatorExitRequestCannotBorrowCloseOrReplacementPermission() throws {
    let h = LifecycleHarness()
    lifecycleEdit(h.session)
    h.request(.applicationExit)
    let active = try #require(h.prompt.requests.last?.id)
    #expect(h.request(.closeWindow) == .conflict(activeRequestID: active))
    #expect(h.request(.replaceDocument(URL(fileURLWithPath: "/not-opened/next.pyetgr"))) == .conflict(activeRequestID: active))
    #expect(h.prompt.requests.count == 1)
    h.prompt.answer(.discard)
    let token = try #require(h.replies.authorization)
    #expect(token.request.intent == .applicationExit)
    #expect(h.coordinator.consume(token) && h.executor.performed.count == 1)
    #expect(h.executor.performed[0].intent == .applicationExit)
}

@Test @MainActor func lifecycleCoordinatorActualWriterReentryCoalescesRequestsUntilIdle() throws {
    try withLifecycleDirectory { directory in
        let sessionRef = LifecycleWeak<DocumentSession>()
        let harness = LifecycleBox<LifecycleHarness?>(nil)
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            let h = harness.value!
            let id = h.coordinator.activeRequest(for: h.window)!.id
            #expect(sessionRef.value?.saveService.hasPendingRequests == true)
            #expect(h.request() == .joined(id))
            #expect(h.request(.applicationExit) == .conflict(activeRequestID: id))
            #expect(h.replies.authorization == nil && h.executor.performed.isEmpty)
            try data.write(to: url, options: .atomic)
        }))
        sessionRef.value = session
        let h = LifecycleHarness(session: session); harness.value = h
        session.sourceURL = directory.appendingPathComponent("actual.pyetgr")
        lifecycleEdit(session); h.request(); h.prompt.answer(.save)
        #expect(h.replies.values.count == 3 && h.prompt.requests.count == 1)
        let token = try #require(h.replies.authorization)
        #expect(h.coordinator.consume(token))
        harness.value = nil
    }
}

@Test @MainActor func lifecycleCoordinatorQueuedLaterSaveCannotMasqueradeAsFirstSaveResult() throws {
    try withLifecycleDirectory { directory in
        let reference = LifecycleWeak<DocumentSession>()
        let first = directory.appendingPathComponent("first.pyetgr"), second = directory.appendingPathComponent("second.pyetgr")
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            if url == first { reference.value?.saveService.save(to: second) }
            try data.write(to: url, options: .atomic)
        }))
        reference.value = session
        let h = LifecycleHarness(session: session)
        session.sourceURL = first; lifecycleEdit(session)
        h.request(); h.prompt.answer(.save)
        #expect(session.sourceURL == second && !session.isDirty && !session.saveService.hasPendingRequests)
        let firstBytes = try Data(contentsOf: first), secondBytes = try Data(contentsOf: second)
        #expect(firstBytes == secondBytes)
        if case .denied(.unconfirmedSave) = h.replies.values.last {} else { Issue.record("old receipt was accepted") }
        #expect(h.coordinator.activeRequest(for: h.window) == nil)
        h.request()
        let token = try #require(h.replies.authorization)
        #expect(h.coordinator.consume(token))
    }
}

@Test @MainActor func lifecycleCoordinatorTRCSourceUsesFullSaveDestinationWithoutOverwritingSource() throws {
    try withLifecycleDirectory { directory in
        let source = directory.appendingPathComponent("original.trc"), full = directory.appendingPathComponent("full.pyetgr")
        let original = Data("TRC original".utf8)
        try original.write(to: source)
        let h = LifecycleHarness(saver: DocumentLifecycleSaveAdapter(chooseDestination: { request, suggested, complete in
            #expect(request.phase == .saving && suggested.hasSuffix(".pyetgr"))
            complete(full)
        }))
        h.session.sourceURL = source; lifecycleEdit(h.session)
        h.request(); h.prompt.answer(.save)
        #expect(h.replies.authorization != nil && h.session.sourceURL == full)
        #expect(try Data(contentsOf: source) == original)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: full), fallbackName: "full").note == "edited")
    }
}

@Test @MainActor func lifecycleCoordinatorUnverifiedSaveSuccessCannotGrantPermission() {
    let saver = UnverifiedLifecycleSaver()
    let h = LifecycleHarness(saver: saver)
    lifecycleEdit(h.session)
    h.request(); h.prompt.answer(.save)
    if case .denied(.unconfirmedSave) = h.replies.values.last {} else { Issue.record("unverified result accepted") }
    #expect(h.session.isDirty && h.session.lastConfirmedSave == nil)
    #expect(h.executor.performed.isEmpty && h.coordinator.activeRequest(for: h.window) == nil)
}

@MainActor private final class UnverifiedLifecycleSaver: DocumentLifecycleSaving {
    func save(session: DocumentSession, request: DocumentLifecycleRequest,
              isCurrent: @escaping @MainActor () -> Bool,
              completion: @escaping @MainActor (DocumentLifecycleSaveOutcome) -> Void) {
        let claimed = DocumentSaveRequest(id: UUID(), sequence: 1, documentID: session.documentID,
            revision: session.revision, targetURL: URL(fileURLWithPath: "/not-written/false.pyetgr"), data: Data())
        completion(.saved(.init(receipt: DocumentSaveReceipt(claimed), confirmation: .currentRevision)))
    }
}

@Test @MainActor func lifecycleCoordinatorAuthorizationCallbacksCanConsumeAndReenterWithoutCompletingTwice() {
    let h = LifecycleHarness()
    var completions = 0
    h.coordinator.requestLeave(windowID: h.window, intent: .closeWindow) { result in
        completions += 1
        if case .authorized(let token) = result {
            #expect(h.coordinator.consume(token))
            h.request(.applicationExit)
        }
    }
    #expect(completions == 1 && h.executor.performed.count == 1)
    #expect(h.coordinator.activeRequest(for: h.window)?.intent == .applicationExit)
    #expect(h.replies.authorization != nil)
}

@Test @MainActor func lifecycleSaveIdleWaitsForUnpreparedHeadDuringEncoderReentry() throws {
    try withLifecycleDirectory { directory in
        let reference = LifecycleWeak<DocumentSession>()
        var events: [String] = []
        var encodings = 0
        let first = directory.appendingPathComponent("first.pyetgr"), second = directory.appendingPathComponent("second.pyetgr")
        let session = DocumentSession(document: .preview, saveDependencies: .init(encode: { document in
            encodings += 1; events.append("encode\(encodings)")
            let service = reference.value!.saveService
            if encodings == 1 {
                service.whenIdle { events.append("idle"); #expect(!service.hasPendingRequests) }
                service.save(to: second) { _ in events.append("complete2") }
                #expect(!events.contains("idle"))
            }
            return try QETRCFileEncoder.encode(document)
        }, writeAtomically: { data, url in
            events.append(url == first ? "write1" : "write2")
            try data.write(to: url, options: .atomic)
        }))
        reference.value = session
        session.saveService.save(to: first) { _ in events.append("complete1") }
        #expect(events == ["encode1", "encode2", "write1", "complete1", "write2", "complete2", "idle"])
    }
}

@Test @MainActor func lifecycleCoordinatorFailedSaveStillReportsErrorWhenRevisionChanged() throws {
    try withLifecycleDirectory { directory in
        let reference = LifecycleWeak<DocumentSession>()
        let target = directory.appendingPathComponent("original.pyetgr")
        let sentinel = Data("original preserved".utf8)
        try sentinel.write(to: target)
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { _, _ in
            lifecycleEdit(reference.value!, "changed before write failure")
            throw CocoaError(.fileWriteNoPermission)
        }))
        reference.value = session
        let h = LifecycleHarness(session: session)
        session.sourceURL = target; lifecycleEdit(session)
        let checkpoint = session.savedStateID
        h.request(); h.prompt.answer(.save)
        if case .invalidatedDuringSave(.revisionChanged, outcome: .failed(let error)) = h.replies.values.last {
            #expect((error as NSError).code == CocoaError.fileWriteNoPermission.rawValue)
        } else { Issue.record("write failure must not disappear behind revision invalidation") }
        #expect(session.savedStateID == checkpoint && session.isDirty && session.lastConfirmedSave == nil)
        #expect(try Data(contentsOf: target) == sentinel)
        #expect(h.coordinator.activeRequest(for: h.window) == nil && h.executor.performed.isEmpty)
    }
}

@Test(arguments: ["edit", "new-request"])
@MainActor func lifecycleCoordinatorReentrantOperationCheckCannotConsumeStaleAuthorization(_ action: String) throws {
    let armed = LifecycleBox(false)
    let reference = LifecycleBox<LifecycleHarness?>(nil)
    let h = LifecycleHarness(conflict: { session in
        if armed.value {
            armed.value = false
            if action == "edit" { lifecycleEdit(session, "edited during operation check") }
            else {
                let current = reference.value!
                _ = current.coordinator.cancel(windowID: current.window)
                current.request(.applicationExit)
            }
        }
        return false
    })
    reference.value = h
    lifecycleEdit(h.session)
    h.request(); h.prompt.answer(.discard)
    let old = try #require(h.replies.authorization)
    armed.value = true
    #expect(!h.coordinator.consume(old))
    #expect(h.executor.performed.isEmpty)
    if action == "new-request" {
        #expect(h.coordinator.activeRequest(for: h.window)?.intent == .applicationExit)
        #expect(h.coordinator.activeRequest(for: h.window)?.phase == .awaitingDecision)
    }
    reference.value = nil
}
