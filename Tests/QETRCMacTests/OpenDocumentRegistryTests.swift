import Foundation
import AppKit
import Testing
@testable import QETRCMac

@MainActor private func withRegistryDirectory(root: URL? = nil, _ body: (URL) throws -> Void) throws {
    let directory = (root ?? FileManager.default.temporaryDirectory).appendingPathComponent("qetrc-e3-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}
@MainActor private func registryInput() throws -> Data { try QETRCFileEncoder.encode(.preview) }

@MainActor private final class RegistryFlag { var value = false }
@MainActor private final class RegistryWeak { weak var session: DocumentSession? }
@MainActor private final class RegistrySessionBox { var session: DocumentSession! }

@Test @MainActor func registryDuplicateOpenPreservesOriginalWorkspace() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("diagram.pyetgr")
        try registryInput().write(to: url)
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(url); a.addTrain(); a.searchText = "keep"
        let identity = b.session.documentID, revision = a.session.revision
        b.open(url)
        #expect(b.session.documentID == identity && b.sourceURL == nil)
        #expect(a.isDirty && a.session.revision == revision && a.searchText == "keep")
    }
}

@Test @MainActor func registryDirectSaveCannotOverwriteAnotherSession() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("owned.pyetgr"), original = try registryInput()
        try original.write(to: url)
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(url); a.addTrain(); b.addTrain(); b.addTrain()
        var failed = false
        b.session.saveService.save(to: url) { if case .failure = $0 { failed = true } }
        #expect(failed && b.session.lastConfirmedSave == nil)
        #expect(try Data(contentsOf: url) == original)
    }
}

@Test @MainActor func registryExportCannotOverwriteAnotherSession() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("owned.pyetgr"), original = try registryInput()
        try original.write(to: url)
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(url)
        #expect(throws: (any Error).self) { try b.writeExport(Data("projection".utf8), to: url) }
        #expect(try Data(contentsOf: url) == original)
    }
}

@Test(arguments: ["same", "symlink", "hardlink", "normalized"])
@MainActor func registryDuplicateAliasesActivateWithoutDecodeOrDiscardPrompt(_ alias: String) throws {
    try withRegistryDirectory { dir in
        let original = dir.appendingPathComponent("original.pyetgr")
        try registryInput().write(to: original)
        let url: URL
        switch alias {
        case "symlink":
            url = dir.appendingPathComponent("symbol.pyetgr")
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: original)
        case "hardlink":
            url = dir.appendingPathComponent("hard.pyetgr")
            try FileManager.default.linkItem(at: original, to: url)
        case "normalized": url = dir.appendingPathComponent("./original.pyetgr")
        default: url = original
        }
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(original); a.addTrain(); b.addTrain()
        var activated = 0
        a.session.fileRegistry.attachWindow(session: a.session, windowID: UUID()) { activated += 1 }
        let aRevision = a.session.revision, bRevision = b.session.revision
        // Disk becomes invalid; a duplicate must not try decoding it again.
        try Data("not JSON".utf8).write(to: original)
        b.requestOpen(url)
        #expect(activated == 1 && !b.isOpenConfirmationPresented)
        #expect(a.session.revision == aRevision && b.session.revision == bRevision)
        #expect(a.session.canUndo && b.session.canUndo && b.sourceURL == nil)
    }
}

@Test @MainActor func registryOpenReservationAndFailureRecovery() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("open.pyetgr")
        try registryInput().write(to: url)
        let registry = OpenDocumentRegistry()
        let a = DocumentSession(document: .preview, fileRegistry: registry)
        let b = DocumentSession(document: .preview, fileRegistry: registry)
        guard case .reserved(let permit) = try registry.beginOpen(url, session: a) else { Issue.record("missing permit"); return }
        #expect(registry.hasConflictingOperation(a))
        #expect(throws: OpenDocumentRegistry.RegistryError.self) { try registry.beginOpen(url, session: b) }
        registry.release(permit)
        guard case .reserved(let next) = try registry.beginOpen(url, session: b) else { Issue.record("not released"); return }
        registry.release(permit) // late old release must not release next
        #expect(registry.hasConflictingOperation(b))
        registry.release(next)
        #expect(!registry.hasConflictingOperation(b))
        let workspace = DiagramWorkspace(document: .preview)
        try Data("bad".utf8).write(to: url)
        let id = workspace.session.documentID
        workspace.open(url)
        #expect(workspace.session.documentID == id && !workspace.session.fileRegistry.hasConflictingOperation(workspace.session))
        try registryInput().write(to: url)
        workspace.open(url)
        #expect(workspace.sourceURL == url)
    }
}

@Test @MainActor func registryMissingTargetReservesParentAndName() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), url = dir.appendingPathComponent("new.pyetgr")
        let a = DocumentSession(document: .preview, fileRegistry: registry), b = DocumentSession(document: .preview, fileRegistry: registry)
        let permit = try registry.reserve(url, session: a, operation: .save, requestID: UUID())
        #expect(permit.target.resource == nil)
        #expect(throws: OpenDocumentRegistry.RegistryError.self) { try registry.reserve(dir.appendingPathComponent("./new.pyetgr"), session: b, operation: .save, requestID: UUID()) }
        let other = try registry.reserve(dir.appendingPathComponent("other.pyetgr"), session: b, operation: .save, requestID: UUID())
        registry.release(other); registry.release(permit)
        let retry = try registry.reserve(url, session: b, operation: .save, requestID: UUID())
        registry.release(retry)
    }
}

@Test @MainActor func registryFileIdentityUsesVolumeCaseRulesAndUncertainty() throws {
    try withRegistryDirectory { dir in
        let upper = try FileIdentity(dir.appendingPathComponent("Case.pyetgr"))
        let lower = try FileIdentity(dir.appendingPathComponent("case.pyetgr"))
        #expect(upper.compare(to: lower) == (upper.caseSensitive ? .different : .same))
        if case .identified = FileIdentity.resolve(dir.appendingPathComponent("absent-parent/file.pyetgr")) { Issue.record("unavailable parent accepted") }
        let registry = OpenDocumentRegistry(), session = DocumentSession(document: .preview)
        #expect(throws: (any Error).self) { try registry.reserve(dir.appendingPathComponent("missing/file.pyetgr"), session: session, operation: .save, requestID: UUID()) }
    }
}

@Test @MainActor func registryAtomicSaveRefreshesIdentityAndDuplicateDetection() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("atomic.pyetgr")
        try registryInput().write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(url)
        let before = try FileIdentity(url)
        workspace.addTrain(); workspace.save()
        let after = try FileIdentity(url)
        #expect(before.compare(to: after) == .same && before.resource != after.resource)
        workspace.addTrain(); workspace.save()
        #expect(!workspace.isDirty)
        #expect(try workspace.session.fileRegistry.existingOwner(of: url) == workspace.session.registryID)
    }
}

@Test(arguments: ["encode", "writer", "completion"])
@MainActor func registryReentrantOtherSessionCannotTakeReservedTarget(_ stage: String) throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("shared.pyetgr"), other = dir.appendingPathComponent("other.pyetgr")
        let registry = OpenDocumentRegistry()
        let b = DocumentSession(document: .preview, fileRegistry: registry)
        var failures = 0, aWrites = 0
        @MainActor func attempt() {
            b.saveService.save(to: url) { if case .failure = $0 { failures += 1 } }
        }
        let a = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            if stage == "encode" { attempt() }
            return try QETRCFileEncoder.encode(doc)
        }, writeAtomically: { data, target in
            aWrites += 1
            if stage == "writer" { attempt() }
            try data.write(to: target, options: .atomic)
        }), fileRegistry: registry)
        a.saveService.save(to: url) { result in
            if case .failure(let error) = result { Issue.record(error) }
            if stage == "completion" { attempt() }
        }
        #expect(failures == 1 && aWrites == 1 && b.sourceURL == nil)
        #expect(!registry.hasConflictingOperation(a) && !registry.hasConflictingOperation(b))
        b.saveService.save(to: other)
        #expect(b.sourceURL == other)
    }
}

@Test(arguments: ["encode", "write", "cancel"])
@MainActor func registryFailuresAndCancellationDoNotLeak(_ kind: String) throws {
    try withRegistryDirectory { dir in
        struct Failure: Error {}
        let url = dir.appendingPathComponent("retry.pyetgr")
        let registry = OpenDocumentRegistry()
        var encode = 0
        let a = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            encode += 1
            if kind == "encode" { throw Failure() }
            return try QETRCFileEncoder.encode(doc)
        }, writeAtomically: { _, _ in throw Failure() }), fileRegistry: registry)
        if kind == "cancel" {
            let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, done in done(nil) })
            workspace.saveAs()
            #expect(!workspace.session.fileRegistry.hasConflictingOperation(workspace.session))
        } else {
            a.saveService.save(to: url)
            #expect(encode == 1 && a.lastConfirmedSave == nil)
        }
        #expect(!registry.hasConflictingOperation(a))
        let b = DocumentSession(document: .preview, fileRegistry: registry)
        b.saveService.save(to: url)
        #expect(b.sourceURL == url)
    }
}

@Test @MainActor func registryReplacementCloseAndReleaseCleanup() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), url = dir.appendingPathComponent("released.pyetgr")
        try registryInput().write(to: url)
        var a: DocumentSession? = DocumentSession(document: .preview, fileRegistry: registry)
        a!.sourceURL = url
        let id = a!.registryID, windowID = UUID()
        registry.attachWindow(session: a!, windowID: windowID, activate: {})
        registry.windowClosed(sessionID: id, windowID: UUID())
        #expect(try registry.existingOwner(of: url) == id)
        registry.windowClosed(sessionID: id, windowID: windowID)
        #expect(try registry.existingOwner(of: url) == nil)
        #expect(throws: OpenDocumentRegistry.RegistryError.self) { try registry.reserve(url, session: a!, operation: .save, requestID: UUID()) }
        a = nil
        var b: DocumentSession? = DocumentSession(document: .preview, fileRegistry: registry)
        b!.sourceURL = url
        b!.replaceDocument(.preview)
        #expect(try registry.existingOwner(of: url) == nil)
        b!.sourceURL = url
        let weakSession = RegistryWeak(); weakSession.session = b
        b = nil
        #expect(weakSession.session == nil)
        #expect(try registry.existingOwner(of: url) == nil)
    }
}

@Test(arguments: ["same", "symlink", "hardlink"])
@MainActor func registrySaveAndExportRejectAnotherOwnersAliases(_ kind: String) throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("owner.pyetgr"), original = try registryInput()
        try original.write(to: url)
        let alias = kind == "same" ? url : dir.appendingPathComponent("alias.pyetgr")
        if kind == "symlink" { try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url) }
        if kind == "hardlink" { try FileManager.default.linkItem(at: url, to: alias) }
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(url)
        var conflict = false
        b.session.saveService.save(to: alias) { if case .failure(let error) = $0 { conflict = error is OpenDocumentRegistry.RegistryError } }
        #expect(conflict)
        #expect(throws: OpenDocumentRegistry.RegistryError.self) { try b.writeExport(Data("projection".utf8), to: alias) }
        #expect(try Data(contentsOf: url) == original)
    }
}

@Test @MainActor func registryE2ProtectedOriginalRemainsGloballyProtectedAfterSaveAs() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("lossy.pyetgr"), safe = dir.appendingPathComponent("safe.pyetgr")
        let bytes = Data(#"{"trains":[{"checi":[],"timetable":[]}]}"#.utf8)
        try bytes.write(to: url)
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(url); a.session.saveService.save(to: safe)
        #expect(a.sourceURL == safe && a.session.importSafetyPolicy == .requiresSaveAs)
        var protected = false
        b.session.saveService.save(to: url) { if case .failure(let error) = $0 { protected = error is ImportSafetyError } }
        #expect(protected)
        #expect(throws: ImportSafetyError.self) { try b.writeExport(Data("bad".utf8), to: url) }
        #expect(try Data(contentsOf: url) == bytes)
    }
}

@Test(arguments: ["modify", "replace", "delete", "during-encode"])
@MainActor func registryExternalVersionChangesRefuseOverwrite(_ kind: String) throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("external.pyetgr"), original = try registryInput()
        try original.write(to: url)
        let armed = RegistryFlag()
        let session = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            if armed.value && kind == "during-encode" { try Data("external".utf8).write(to: url) }
            return try QETRCFileEncoder.encode(doc)
        }))
        session.sourceURL = url
        session.document.note = "unsaved"
        let checkpoint = session.savedStateID, revision = session.revision
        switch kind {
        case "modify": try Data("external".utf8).write(to: url)
        case "replace": try original.write(to: url, options: .atomic)
        case "delete": try FileManager.default.removeItem(at: url)
        default: armed.value = true
        }
        var conflict = false
        session.saveService.save(to: url) { if case .failure(let error as OpenDocumentRegistry.RegistryError) = $0, case .externalChange = error { conflict = true } }
        #expect(conflict && session.isDirty && session.savedStateID == checkpoint && session.revision == revision)
        let other = dir.appendingPathComponent("recovery.pyetgr")
        armed.value = false; session.saveService.save(to: other)
        #expect(session.sourceURL == other && !session.isDirty)
    }
}

@Test @MainActor func registryReservationsDoNotMutateSessionOrWindowState() throws {
    try withRegistryDirectory { dir in
        let workspace = DiagramWorkspace(document: .preview)
        workspace.addTrain(); workspace.undo(); workspace.searchText = "keep"
        let session = workspace.session, state = workspace.windowState
        let revision = session.revision, saved = session.savedStateID, id = session.documentID
        let before = try QETRCFileEncoder.encode(workspace.document)
        let permit = try session.fileRegistry.reserve(dir.appendingPathComponent("x.pyetgr"), session: session, operation: .save, requestID: UUID())
        try session.fileRegistry.validate(permit, session: session)
        session.fileRegistry.release(permit)
        #expect(workspace.session === session && workspace.windowState === state && workspace.searchText == "keep")
        #expect(session.documentID == id && session.revision == revision && session.savedStateID == saved && session.canRedo)
        #expect(try QETRCFileEncoder.encode(workspace.document) == before)
    }
}

@Test @MainActor func registryRemovedSourceParentDoesNotBlockUnrelatedTargets() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry()
        let vanished = dir.appendingPathComponent("vanished")
        try FileManager.default.createDirectory(at: vanished, withIntermediateDirectories: false)
        let source = vanished.appendingPathComponent("old.pyetgr")
        try registryInput().write(to: source)
        let a = DocumentSession(document: .preview, fileRegistry: registry)
        a.sourceURL = source
        try FileManager.default.removeItem(at: vanished)
        let b = DocumentSession(document: .preview, fileRegistry: registry)
        let safe = dir.appendingPathComponent("safe.pyetgr")
        b.saveService.save(to: safe)
        #expect(b.sourceURL == safe)
        #expect(try registry.existingOwner(of: safe) == b.registryID)
        // Keep a alive until after checking the unrelated operation.
        #expect(a.sourceURL == source)
    }
}

@Test @MainActor func registryReplacementDuringEncodingCannotReleaseNewPermit() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), target = dir.appendingPathComponent("old.pyetgr")
        let newTarget = dir.appendingPathComponent("new.pyetgr")
        let box = RegistrySessionBox()
        var newPermit: OpenDocumentRegistry.Permit?
        box.session = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            box.session.replaceDocument(.preview)
            newPermit = try registry.reserve(newTarget, session: box.session, operation: .open, requestID: UUID())
            return try QETRCFileEncoder.encode(doc)
        }), fileRegistry: registry)
        defer { box.session = nil }
        let session = box.session!
        session.saveService.save(to: target)
        #expect(session.sourceURL == nil && !FileManager.default.fileExists(atPath: target.path))
        #expect(registry.hasConflictingOperation(session))
        let permit = try #require(newPermit)
        try registry.validate(permit, session: session)
        registry.release(permit)
        #expect(!registry.hasConflictingOperation(session))
    }
}

@Test @MainActor func registryCloseDuringEncodingReleasesAfterOperationReturns() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), target = dir.appendingPathComponent("closed.pyetgr"), window = UUID()
        var a: DocumentSession!
        a = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            registry.windowClosed(sessionID: a.registryID, windowID: window)
            #expect(registry.hasConflictingOperation(a))
            return try QETRCFileEncoder.encode(doc)
        }), fileRegistry: registry)
        registry.attachWindow(session: a, windowID: window, activate: {})
        a.saveService.save(to: target)
        #expect(!registry.hasConflictingOperation(a) && a.lastConfirmedSave == nil)
        let b = DocumentSession(document: .preview, fileRegistry: registry)
        b.saveService.save(to: target)
        #expect(b.sourceURL == target)
    }
}

@Test @MainActor func registryTargetAliasChangedDuringEncodingCannotReachOtherOwner() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), occupied = dir.appendingPathComponent("owned.pyetgr")
        let alias = dir.appendingPathComponent("alias.pyetgr")
        try registryInput().write(to: occupied)
        let b = DocumentSession(document: .preview, fileRegistry: registry); b.sourceURL = occupied
        let original = try Data(contentsOf: occupied)
        var writes = 0
        let a = DocumentSession(document: .preview, saveDependencies: .init(encode: { doc in
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: occupied)
            return try QETRCFileEncoder.encode(doc)
        }, writeAtomically: { _, _ in writes += 1 }), fileRegistry: registry)
        a.saveService.save(to: alias)
        #expect(writes == 0 && a.lastConfirmedSave == nil)
        #expect(try Data(contentsOf: occupied) == original)
    }
}

@MainActor private final class RegistryPrompt: DocumentLifecyclePrompting {
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) { Issue.record("clean document should not prompt") }
    func dismiss(requestID: UUID) {}
}
@MainActor private final class RegistryExecutor: DocumentLifecycleExecuting {
    weak var target: DocumentSession?
    var performed = 0
    init(_ target: DocumentSession) { self.target = target }
    func session(for windowID: UUID) -> DocumentSession? { target }
    func performLeave(_ request: DocumentLifecycleRequest) { performed += 1 }
}

@Test @MainActor func registryLifecycleDefaultConflictHookChecksRealPermits() throws {
    try withRegistryDirectory { dir in
        let registry = OpenDocumentRegistry(), target = dir.appendingPathComponent("busy.pyetgr")
        let session = DocumentSession(document: .preview, fileRegistry: registry), window = UUID()
        let executor = RegistryExecutor(session)
        let coordinator = DocumentLifecycleCoordinator(prompt: RegistryPrompt(),
            saver: DocumentLifecycleSaveAdapter(chooseDestination: { _, _, done in done(nil) }), executor: executor)
        let permit = try registry.reserve(target, session: session, operation: .open, requestID: UUID())
        var blocked = false
        coordinator.requestLeave(windowID: window, intent: .closeWindow) { if case .denied(.conflictingFileOperation) = $0 { blocked = true } }
        #expect(blocked)
        registry.release(permit)
        var grant: DocumentLeaveAuthorization?
        coordinator.requestLeave(windowID: window, intent: .closeWindow) { if case .authorized(let value) = $0 { grant = value } }
        let authorization = try #require(grant)
        let later = try registry.reserve(target, session: session, operation: .open, requestID: UUID())
        #expect(!coordinator.consume(authorization) && executor.performed == 0)
        registry.release(later)
    }
}

@Test @MainActor func registryWindowAttachmentUsesNotificationsWithoutReplacingDelegate() throws {
    try withRegistryDirectory { dir in
        let session = DocumentSession(document: .preview), url = dir.appendingPathComponent("window.pyetgr")
        try registryInput().write(to: url); session.sourceURL = url
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let attachment = RegistryAttachmentView(session: session)
        window.contentView = attachment
        // No NSWindow.close call: model the notification boundary only. This is
        // not counted as a real native GUI close/activation acceptance.
        let previousDelegate = window.delegate
        attachment.attach()
        #expect(window.delegate === previousDelegate)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
        #expect(try session.fileRegistry.existingOwner(of: url) == nil)
        window.contentView = nil
    }
}

@Test @MainActor func registryNativeRouterColdLaunchCoalescesAliasesAndProtectsPendingOpen() throws {
    try withRegistryDirectory { dir in
        let url = dir.appendingPathComponent("cold.pyetgr"), link = dir.appendingPathComponent("link.pyetgr")
        try registryInput().write(to: url)
        try FileManager.default.linkItem(at: url, to: link)
        let router = ApplicationFileOpenRouter(registry: .shared)
        #expect(router.open(url) && router.open(link) && router.pendingRequestIDs.count == 1)
        let b = DiagramWorkspace(document: .preview)
        var blocked = false
        b.session.saveService.save(to: link) { if case .failure(let error) = $0 { blocked = error is OpenDocumentRegistry.RegistryError } }
        #expect(blocked)
        router.windowReady(b)
        #expect(router.pendingRequestIDs.isEmpty && b.sourceURL == url)
        var activations = 0
        b.session.fileRegistry.attachWindow(session: b.session, windowID: UUID()) { activations += 1 }
        b.addTrain()
        let revision = b.session.revision
        #expect(router.open(link) && activations == 1 && b.session.revision == revision && b.session.canUndo)
    }
}

@Test @MainActor func registryNativeRouterRequestsEachWindowOnceAndOldCancellationIsHarmless() throws {
    try withRegistryDirectory { dir in
        let router = ApplicationFileOpenRouter(registry: .shared)
        let a = dir.appendingPathComponent("a.pyetgr"), b = dir.appendingPathComponent("b.pyetgr")
        try registryInput().write(to: a); try registryInput().write(to: b)
        #expect(router.open(a) && router.open(b))
        let ids = router.pendingRequestIDs
        var requests = 0
        router.createWindow = { requests += 1 }
        router.createWindow = { requests += 1 }
        #expect(requests == 2)
        router.cancelIncoming(ids[0]); router.cancelIncoming(ids[0])
        #expect(router.pendingRequestIDs == [ids[1]])
        let workspace = DiagramWorkspace(document: .preview)
        router.windowReady(workspace)
        #expect(workspace.sourceURL == b && router.pendingRequestIDs.isEmpty)
        let next = DiagramWorkspace(document: .preview)
        next.session.saveService.save(to: a)
        #expect(next.sourceURL == a)
    }
}

@Test @MainActor func registryNativeRouterDecodeFailureReleasesAndCanRetry() throws {
    try withRegistryDirectory { dir in
        let router = ApplicationFileOpenRouter(registry: .shared), url = dir.appendingPathComponent("bad.pyetgr")
        try Data("invalid JSON".utf8).write(to: url)
        let workspace = DiagramWorkspace(document: .preview), original = workspace.session.documentID
        router.createWindow = { router.windowReady(workspace) }
        defer { router.createWindow = nil }
        #expect(router.open(url) && router.pendingRequestIDs.isEmpty)
        #expect(workspace.sourceURL == nil && workspace.session.documentID == original && workspace.status.contains("无法读取"))
        try registryInput().write(to: url)
        #expect(router.open(url) && workspace.sourceURL == url)
        #expect(!router.open(dir.appendingPathComponent("absent-dir/file.pyetgr")) && router.lastFailure != nil)
    }
}

@Test @MainActor func registryVolumeCaseAwareReservations() throws {
    let mounted = ProcessInfo.processInfo.environment["QETRC_E3_CASE_VOLUME"].map { URL(fileURLWithPath: $0) }
    try withRegistryDirectory(root: mounted) { dir in
        let upper = dir.appendingPathComponent("Case.pyetgr"), lower = dir.appendingPathComponent("case.pyetgr")
        let identity = try FileIdentity(upper)
        if mounted != nil { #expect(identity.caseSensitive) }
        let registry = OpenDocumentRegistry()
        let a = DocumentSession(document: .preview, fileRegistry: registry), b = DocumentSession(document: .preview, fileRegistry: registry)
        let first = try registry.reserve(upper, session: a, operation: .save, requestID: UUID())
        defer { registry.release(first) }
        if identity.caseSensitive {
            let second = try registry.reserve(lower, session: b, operation: .save, requestID: UUID())
            try Data("A".utf8).write(to: upper); try Data("B".utf8).write(to: lower)
            #expect(try FileIdentity(upper).compare(to: FileIdentity(lower)) == .different)
            #expect(try Data(contentsOf: upper) != Data(contentsOf: lower))
            registry.release(second)
        } else {
            #expect(throws: OpenDocumentRegistry.RegistryError.self) { try registry.reserve(lower, session: b, operation: .save, requestID: UUID()) }
        }
    }
}
