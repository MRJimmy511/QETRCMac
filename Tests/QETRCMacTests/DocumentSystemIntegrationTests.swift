import AppKit
import Testing
@testable import QETRCMac

// These are deterministic cross-module tests, NOT native GUI acceptance.
@MainActor private final class IntegrationUI: DocumentWindowLifecycleUI {
    var requests: [DocumentLifecycleRequest] = []
    var answers: [UUID: @MainActor (DocumentLifecycleDecision) -> Void] = [:]
    var destinations: [@MainActor (URL?) -> Void] = []
    var errors: [Error] = []
    func bind(window: NSWindow, id: UUID) {}
    func unbind(id: UUID) {}
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) { requests.append(request); answers[request.id] = completion }
    func dismiss(requestID: UUID) {}
    func chooseDestination(_ request: DocumentLifecycleRequest, name: String, completion: @escaping @MainActor (URL?) -> Void) { destinations.append(completion) }
    func showError(_ error: Error, windowID: UUID) { errors.append(error) }
    func answer(_ value: DocumentLifecycleDecision) { if let id = requests.last?.id { answers[id]?(value) } }
}
@MainActor private final class IntegrationWindows {
    final class Slot {
        let id = UUID(), workspace: DiagramWorkspace, window: NSWindow
        var bridge: WindowLifecycleBridge!
        init(_ workspace: DiagramWorkspace) {
            self.workspace = workspace
            window = NSWindow(contentRect: .init(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
        }
    }
    let ui = IntegrationUI(), registry = OpenDocumentRegistry.shared
    var slots: [Slot] = [], jobs: [@MainActor () -> Void] = []
    var closed: [UUID] = [], activated: [UUID] = [], exitReplies: [Bool] = []
    lazy var controller: DocumentWindowLifecycleController = DocumentWindowLifecycleController(ui: ui,
        schedule: { [unowned self] in jobs.append($0) }, performClose: { [unowned self] window in
            guard let slot = slots.first(where: { $0.window === window }), slot.bridge.windowShouldClose(window) else { return }
            // Model willClose only after the actual bridge authorizes it. A
            // real NSWindow.performClose/event loop is exercised separately.
            controller.windowDidClose(windowID: slot.id)
            registry.windowClosed(sessionID: slot.workspace.session.registryID, windowID: slot.id)
            closed.append(slot.id)
        })
    init() { _ = NSApplication.shared }
    @discardableResult func attach(_ workspace: DiagramWorkspace) -> Slot {
        let slot = Slot(workspace); slots.append(slot)
        registry.attachWindow(session: workspace.session, windowID: slot.id) { [weak self] in self?.activated.append(slot.id) }
        controller.register(windowID: slot.id, window: slot.window, workspace: workspace)
        slot.bridge = WindowLifecycleBridge(shouldClose: { [unowned self] in controller.shouldClose($0) },
                                           confirmClose: { [unowned self] in controller.confirmCloseAfterOriginal($0) })
        slot.bridge.attach(to: slot.window)
        return slot
    }
    func run() { while !jobs.isEmpty { jobs.removeFirst()() } }
    func close(_ slot: Slot) { #expect(!slot.bridge.windowShouldClose(slot.window)); run() }
    func quit() -> ApplicationTerminationCoordinator.Disposition { controller.requestTermination { [unowned self] in exitReplies.append($0) } }
    func cleanup() {
        for slot in slots {
            controller.windowDidClose(windowID: slot.id)
            registry.windowClosed(sessionID: slot.workspace.session.registryID, windowID: slot.id)
            slot.bridge.detach()
        }
    }
}
@MainActor private func integrationDirectory(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e6-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(dir)
}
@MainActor private func integrationFile(_ dir: URL, _ name: String) throws -> URL {
    let url = dir.appendingPathComponent(name + ".pyetgr")
    try QETRCFileEncoder.encode(.preview).write(to: url)
    return url
}

@Test @MainActor func integrationEditHistorySaveCloseAndReopen() throws {
    try integrationDirectory { dir in
        let file = try integrationFile(dir, "edit"), group = IntegrationWindows()
        defer { group.cleanup() }
        let w = DiagramWorkspace(document: .preview); w.open(file)
        let slot = group.attach(w), owner = w.session, state = w.windowState
        let initial = owner.revision, count = w.document.trains.count
        w.scale = 1.8; w.searchText = "G"; w.isInspectorVisible = true
        #expect(owner.revision == initial && !owner.isDirty)
        w.addTrain(); let added = owner.revision
        w.undo(); #expect(owner.currentStateID == initial.stateID && !owner.isDirty)
        w.redo(); #expect(owner.currentStateID == added.stateID && owner.generation > added.generation)
        w.save()
        #expect(!owner.isDirty && owner.savedStateID == owner.currentStateID && owner.canUndo)
        #expect(owner === w.session && state === w.windowState)
        let bytes = try Data(contentsOf: file)
        #expect(try QETRCFileDecoder.decode(bytes, fallbackName: "test").trains.count == count + 1)
        group.close(slot); #expect(group.closed == [slot.id])
        #expect(try group.registry.existingOwner(of: file) == nil)
        let reopened = DiagramWorkspace(document: .preview); reopened.open(file)
        #expect(reopened.document.trains.count == count + 1 && !reopened.isDirty)
        #expect(reopened.session !== owner && reopened.windowState !== state)
    }
}

@Test @MainActor func integrationLossyImportSafeSaveThenCrossWindowProtection() throws {
    try integrationDirectory { dir in
        let source = dir.appendingPathComponent("lossy.pyetgr"), alias = dir.appendingPathComponent("alias.pyetgr")
        let original = Data(#"{"line":{"name":"lossy","stations":[]},"trains":[{"timetable":[]}],"extension_root":{"keep":true}}"#.utf8)
        try original.write(to: source); try FileManager.default.linkItem(at: source, to: alias)
        var picker: (@MainActor (URL?) -> Void)?
        let a = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in picker = complete })
        a.open(source); a.addTrain()
        let group = IntegrationWindows(); defer { group.cleanup() }
        _ = group.attach(a)
        #expect(a.session.importSafetyPolicy == .requiresSaveAs && !a.session.importDiagnostics.isEmpty)
        let revision = a.session.revision, saved = a.session.savedStateID
        a.save(); picker?(alias)
        #expect(a.isDirty && a.session.revision == revision && a.session.savedStateID == saved)
        let safe = dir.appendingPathComponent("safe.pyetgr")
        a.save(); picker?(safe)
        #expect(!a.isDirty && a.sourceURL == safe && a.session.canUndo)
        let b = DiagramWorkspace(document: .preview); let bs = group.attach(b)
        var denied = false
        b.session.saveService.save(to: alias) { if case .failure = $0 { denied = true } }
        #expect(denied)
        #expect(throws: ImportSafetyError.self) { try b.writeExport(Data("projection".utf8), to: alias) }
        #expect(try Data(contentsOf: source) == original)
        #expect(!group.registry.hasPendingFileOperations)
        group.close(bs); #expect(group.closed.contains(bs.id))
    }
}

@Test @MainActor func integrationAliasesAtomicSaveAndOwnerRelease() throws {
    try integrationDirectory { dir in
        let file = try integrationFile(dir, "owner"), symlink = dir.appendingPathComponent("symlink.pyetgr")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: file)
        let group = IntegrationWindows(); defer { group.cleanup() }
        let a = DiagramWorkspace(document: .preview); a.open(file); let sa = group.attach(a)
        a.addTrain(); a.save()
        let hard = dir.appendingPathComponent("hard.pyetgr")
        try FileManager.default.linkItem(at: file, to: hard)
        let b = DiagramWorkspace(document: .preview); let sb = group.attach(b)
        let identity = b.session.documentID
        group.controller.requestReplacement(symlink, windowID: sb.id)
        group.controller.requestReplacement(hard, windowID: sb.id)
        #expect(group.activated == [sa.id, sa.id] && b.session.documentID == identity)
        var blocked = false
        b.session.saveService.save(to: hard) { if case .failure = $0 { blocked = true } }
        #expect(blocked && !group.registry.hasPendingFileOperations)
        #expect(throws: OpenDocumentRegistry.RegistryError.self) { try b.writeExport(Data("export".utf8), to: symlink) }
        group.close(sa)
        group.controller.requestReplacement(file, windowID: sb.id); group.run()
        #expect(b.sourceURL == file && b.document.trains.count == a.document.trains.count)
    }
}

@Test @MainActor func integrationSaveOneCancelOtherThenIndependentClose() throws {
    try integrationDirectory { dir in
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        let af = try integrationFile(dir, "a"), bf = try integrationFile(dir, "b")
        a.open(af); b.open(bf); a.addTrain(); b.addTrain()
        let group = IntegrationWindows(); defer { group.cleanup() }
        let sa = group.attach(a), sb = group.attach(b)
        a.scale = 1.5; b.scale = 0.75
        #expect(group.quit() == .later); group.run()
        let first = group.ui.requests.last!.windowID
        let savedWindow = first == sa.id ? sa : sb, dirtyWindow = first == sa.id ? sb : sa
        group.ui.answer(.save); group.run(); group.ui.answer(.cancel); group.run()
        #expect(group.exitReplies == [false] && group.closed.isEmpty)
        #expect(!savedWindow.workspace.isDirty && dirtyWindow.workspace.isDirty)
        #expect(savedWindow.workspace.session.canUndo && dirtyWindow.workspace.session.canUndo)
        #expect(a.scale == 1.5 && b.scale == 0.75)
        group.close(savedWindow); #expect(group.closed == [savedWindow.id])
        group.close(dirtyWindow); group.ui.answer(.cancel); group.run()
        #expect(group.closed == [savedWindow.id])
        group.close(dirtyWindow); group.ui.answer(.discard); group.run()
        #expect(group.closed.count == 2 && !group.registry.hasPendingFileOperations)
    }
}

@Test(arguments: [false, true]) @MainActor
func integrationLegacyWritesDuringFIFOAreTrackedAndBlockQuit(_ afterPhysicalWrite: Bool) throws {
    try integrationDirectory { dir in
        let file = try integrationFile(dir, "fifo"), group = IntegrationWindows()
        defer { group.cleanup() }
        var hook: (@MainActor () -> Void)?, written: [Data] = []
        var nested: Result<DocumentSaveResult, Error>?
        let w = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            if !afterPhysicalWrite { hook?() }
            written.append(data); try data.write(to: url, options: .atomic)
            if afterPhysicalWrite { hook?() }
        }))
        w.open(file); let slot = group.attach(w); w.addTrain()
        let captured = w.session.currentStateID
        hook = {
            hook = nil
            w.addPage(); w.document.note = "legacy + direct"
            w.isDirty = false // Legacy bridge must not invent a save checkpoint.
            #expect(w.isDirty && group.quit() == .cancel)
            w.session.saveService.save(to: file) { nested = $0 }
        }
        w.save()
        if afterPhysicalWrite {
            // A custom writer has changed disk BEFORE returning its receipt.
            // E3 cannot yet attribute that change to a confirmed write. It
            // fails closed, not by inventing a checkpoint or dropping edits.
            guard case .failure(let error) = nested else { Issue.record("Expected conservative rejection"); return }
            #expect(error as? OpenDocumentRegistry.RegistryError == .externalChange)
            #expect(written.count == 1 && w.isDirty && w.session.savedStateID == captured)
            #expect(w.document.note == "legacy + direct" && !group.registry.hasPendingFileOperations)
            group.close(slot); group.ui.answer(.cancel); group.run()
            #expect(group.closed.isEmpty)
            w.save() // Once the first receipt is confirmed, retry is valid.
        } else {
            _ = try #require(nested).get()
        }
        #expect(written.count == 2 && !w.isDirty && w.session.savedStateID != captured)
        #expect(w.session.savedStateID == w.session.currentStateID && w.session.canUndo)
        #expect(!group.registry.hasPendingFileOperations)
        let disk = try DocumentLoadService.load(from: file).document
        #expect(disk.note == "legacy + direct" && disk.pages.count == w.document.pages.count)
        group.close(slot); #expect(group.closed == [slot.id])
    }
}

@Test @MainActor func integrationSparseConfigurationSurvivesSaveAsCloseAndReopen() throws {
    let casesURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Compatibility/qt-sparse-type-configs.json")
    let cases = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: casesURL)) as? [[String: Any]])
    for item in cases {
        try integrationDirectory { dir in
            let config = try #require(item["config"] as? [String: Any])
            let root: [String: Any] = ["line": ["name": "sparse", "stations": []], "config": config,
                "extension_root": ["keep": true],
                "trains": [["checi": ["G1", "", ""], "type": "客运测试", "passenger": 1,
                             "UI": ["color": "#ABCDEF", "pen_extension": 12], "timetable": []]]]
            let original = dir.appendingPathComponent("original.pyetgr"), copy = dir.appendingPathComponent("copy.pyetgr")
            try JSONSerialization.data(withJSONObject: root).write(to: original)
            let w = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, completion in completion(copy) })
            w.open(original); let group = IntegrationWindows(); defer { group.cleanup() }
            let slot = group.attach(w); w.addTrain(); w.undo(); w.redo(); w.saveAs()
            #expect(w.sourceURL == copy && !w.isDirty && w.session.canUndo)
            group.close(slot)
            let reopened = DiagramWorkspace(document: .preview); reopened.open(copy)
            let saved = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(reopened.document)) as? [String: Any])
            #expect(NSDictionary(dictionary: saved["config"] as! [String: Any]).isEqual(to: config))
            #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
            let trains = try #require(saved["trains"] as? [[String: Any]])
            let pen = try #require(trains[0]["UI"] as? [String: Any])
            #expect(pen["width"] == nil && pen["style"] == nil && pen["pen_extension"] as? Int == 12)
            #expect(reopened.document.trains.count == 2)
        }
    }
}

@Test @MainActor func integrationMalformedReplaceKeepsProtectedSessionAndWindowState() throws {
    try integrationDirectory { dir in
        let source = dir.appendingPathComponent("lossy.pyetgr"), bad = dir.appendingPathComponent("bad.pyetgr")
        try Data(#"{"line":{"name":"source","stations":[]},"trains":[{}]}"#.utf8).write(to: source)
        try Data(#"{"line":{"name":"bad"},"trains":{}}"#.utf8).write(to: bad)
        let w = DiagramWorkspace(document: .preview); w.open(source); w.addTrain(); w.undo()
        w.scale = 1.9; w.searchText = "unchanged"
        let owner = w.session, revision = owner.revision, selection = w.selectedTrainID
        let group = IntegrationWindows(); defer { group.cleanup() }
        let slot = group.attach(w)
        group.controller.requestReplacement(bad, windowID: slot.id); group.run()
        #expect(group.ui.errors.count == 1 && group.ui.requests.isEmpty)
        #expect(w.session === owner && owner.revision == revision && owner.canRedo)
        #expect(owner.sourceURL == source && owner.importSafetyPolicy == .requiresSaveAs)
        #expect(w.scale == 1.9 && w.searchText == "unchanged" && w.selectedTrainID == selection)
        #expect(!group.registry.hasPendingFileOperations)
        w.redo(); #expect(group.quit() == .later); group.run(); group.ui.answer(.save)
        group.ui.destinations.removeFirst()(nil); group.run()
        #expect(group.exitReplies == [false] && w.isDirty && owner.canUndo)
    }
}

@Test @MainActor func integrationSavedStateUndoRedoInvalidatesQuitBatch() throws {
    try integrationDirectory { dir in
        let a = DiagramWorkspace(document: .preview), b = DiagramWorkspace(document: .preview)
        a.open(try integrationFile(dir, "a")); b.open(try integrationFile(dir, "b"))
        a.addTrain(); b.addTrain()
        let group = IntegrationWindows(); defer { group.cleanup() }
        let sa = group.attach(a); _ = group.attach(b)
        #expect(group.quit() == .later); group.run()
        let first = group.ui.requests.last!.windowID == sa.id ? a : b
        group.ui.answer(.save); group.run()
        let saved = first.session.revision
        first.undo(); first.redo()
        #expect(!first.isDirty && first.session.currentStateID == saved.stateID && first.session.generation != saved.generation)
        group.ui.answer(.discard); group.run()
        #expect(group.exitReplies == [false] && group.closed.isEmpty)
        #expect(!group.registry.hasPendingFileOperations)
    }
}
