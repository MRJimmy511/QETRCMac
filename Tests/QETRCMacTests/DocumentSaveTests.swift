import Foundation
import Testing
@testable import QETRCMac

private enum SaveTestError: Error { case encode, write }

@MainActor private func withSaveDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s2c-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@MainActor private func saveEdit(_ session: DocumentSession, _ note: String) {
    session.performTransaction(.init("save test edit")) { candidate in
        guard candidate.note != note else { return .unchanged }
        candidate.note = note
        return .changed
    }
}

private func savedNote(_ data: Data) throws -> String {
    try QETRCFileDecoder.decode(data, fallbackName: "saved").note
}

@Test @MainActor func saveLegacyFalseDirtyFlagCannotInventDiskCheckpoint() {
    let workspace = DiagramWorkspace(document: .preview)
    let checkpoint = workspace.session.savedStateID
    workspace.addTrain()
    workspace.isDirty = false
    #expect(workspace.isDirty)
    #expect(workspace.session.savedStateID == checkpoint)
}

@Test @MainActor func saveNormalWorkspaceWritesCapturedVersion() throws {
    try withSaveDirectory { (directory: URL) throws -> Void in
        let workspace = DiagramWorkspace(document: .preview)
        let url = directory.appendingPathComponent("normal.pyetgr")
        workspace.sourceURL = url
        workspace.addTrain()
        let revision = workspace.session.revision
        workspace.save()
        #expect(workspace.status.contains("已保存"))
        #expect(!workspace.isDirty && workspace.session.revision == revision)
        #expect(workspace.session.lastConfirmedSave?.revision == revision)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "saved").trains.count == workspace.document.trains.count)
        #expect(workspace.session.canUndo)
    }
}

@Test @MainActor func saveUntitledUsesDestinationPickerAndFullDocument() throws {
    try withSaveDirectory { (directory: URL) throws -> Void in
        let url = directory.appendingPathComponent("first.json")
        var pickerCount = 0
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in
            pickerCount += 1
            complete(url)
        })
        #expect(workspace.sourceURL == nil)
        workspace.addTrain()
        workspace.save()
        #expect(pickerCount == 1 && workspace.sourceURL == url && !workspace.isDirty)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "saved").trains.count == workspace.document.trains.count)
    }
}

@Test @MainActor func saveAsSuccessMovesTargetOnlyAfterWriteAndLeavesOriginal() throws {
    try withSaveDirectory { directory in
        let original = directory.appendingPathComponent("original.pyetgr")
        let target = directory.appendingPathComponent("copy.pyetgr")
        let sentinel = Data("original remains".utf8)
        try sentinel.write(to: original)
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in complete(target) })
        workspace.sourceURL = original
        workspace.addTrain()
        let revision = workspace.session.revision
        workspace.saveAs()
        #expect(workspace.sourceURL == target && !workspace.isDirty)
        #expect(workspace.session.lastConfirmedSave?.targetURL == target)
        #expect(workspace.session.revision == revision && workspace.session.canUndo)
        #expect(try Data(contentsOf: original) == sentinel)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: target), fallbackName: "copy").trains.count == workspace.document.trains.count)
    }
}

@Test @MainActor func saveAsCancelPreservesEveryDocumentAndHistoryState() throws {
    let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in complete(nil) })
    workspace.sourceURL = URL(fileURLWithPath: "/not-written/original.pyetgr")
    workspace.addTrain(); workspace.undo()
    let before = try QETRCFileEncoder.encode(workspace.document)
    let revision = workspace.session.revision
    let checkpoint = workspace.session.savedStateID
    let url = workspace.sourceURL
    let status = workspace.status
    workspace.saveAs()
    #expect(try QETRCFileEncoder.encode(workspace.document) == before)
    #expect(workspace.session.revision == revision && workspace.session.savedStateID == checkpoint)
    #expect(workspace.sourceURL == url && workspace.status == status)
    #expect(!workspace.session.canUndo && workspace.session.canRedo && !workspace.isDirty)
}

@Test @MainActor func saveAsPanelFromOldDocumentCannotSaveReplacement() throws {
    try withSaveDirectory { directory in
        var choose: ((URL?) -> Void)?
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in choose = complete })
        workspace.addTrain()
        workspace.saveAs()
        workspace.newDiagram()
        let revision = workspace.session.revision
        choose?(directory.appendingPathComponent("old-panel.pyetgr"))
        #expect(workspace.session.revision == revision && workspace.sourceURL == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("old-panel.pyetgr").path))
        #expect(workspace.session.lastConfirmedSave == nil)
    }
}

@Test @MainActor func saveAsFailureDoesNotMoveTargetOrCheckpoint() throws {
    try withSaveDirectory { directory in
        let original = directory.appendingPathComponent("original.pyetgr")
        let target = directory.appendingPathComponent("failed.pyetgr")
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { _, _ in throw SaveTestError.write }),
                                         saveDestinationPicker: { _, complete in complete(target) })
        workspace.sourceURL = original
        workspace.addTrain()
        let checkpoint = workspace.session.savedStateID
        let revision = workspace.session.revision
        workspace.saveAs()
        #expect(workspace.sourceURL == original && workspace.isDirty)
        #expect(workspace.session.savedStateID == checkpoint && workspace.session.revision == revision)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(workspace.status.contains("保存失败") && workspace.session.canUndo)
    }
}

@Test @MainActor func saveRealEncodingFailureDoesNotCallWriterOrDamageOriginal() throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("encoding.pyetgr")
        let sentinel = Data("existing file".utf8)
        try sentinel.write(to: target)
        var writes = 0
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            writes += 1
            try data.write(to: url, options: .atomic)
        }))
        session.document.preservedPayload["invalid_number"] = Double.nan
        let before = session.revision
        let checkpoint = session.savedStateID
        var outcome: Result<DocumentSaveResult, Error>?
        session.saveService.save(to: target) { outcome = $0 }
        #expect(throws: (any Error).self) { try #require(outcome).get() }
        #expect(writes == 0 && session.revision == before && session.savedStateID == checkpoint)
        #expect(session.isDirty && session.sourceURL == nil)
        #expect(try Data(contentsOf: target) == sentinel)
    }
}

@Test(arguments: ["encode", "write"])
@MainActor func savePropagatesOriginalDependencyError(_ stage: String) throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("errors.pyetgr")
        let sentinel = Data("do not overwrite".utf8)
        try sentinel.write(to: target)
        var dependencies = DocumentSaveService.Dependencies()
        if stage == "encode" { dependencies.encode = { _ in throw SaveTestError.encode } }
        else { dependencies.writeAtomically = { _, _ in throw SaveTestError.write } }
        let session = DocumentSession(document: .preview, saveDependencies: dependencies)
        saveEdit(session, "B")
        let checkpoint = session.savedStateID
        var outcome: Result<DocumentSaveResult, Error>?
        session.saveService.save(to: target) { outcome = $0 }
        let result = try #require(outcome)
        if case .failure(let error) = result { #expect(error is SaveTestError) }
        else { Issue.record("Expected original failure") }
        #expect(session.savedStateID == checkpoint && session.isDirty && session.sourceURL == nil)
        #expect(try Data(contentsOf: target) == sentinel)
    }
}

@Test @MainActor func saveAtomicPermissionFailurePreservesExistingFile() throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("protected.pyetgr")
        let original = Data("original bytes stay intact".utf8)
        try original.write(to: target)
        let session = DocumentSession(document: .preview)
        saveEdit(session, "B")
        let checkpoint = session.savedStateID
        // Real local filesystem denial, not an injected writer failure.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        var outcome: Result<DocumentSaveResult, Error>?
        session.saveService.save(to: target) { outcome = $0 }
        let result = try #require(outcome)
        if case .failure(let error) = result {
            #expect((error as NSError).domain == NSCocoaErrorDomain)
            #expect((error as NSError).code == CocoaError.fileWriteNoPermission.rawValue)
        } else { Issue.record("Read-only parent must reject atomic replacement") }
        #expect(try Data(contentsOf: target) == original)
        #expect(session.savedStateID == checkpoint && session.isDirty)
    }
}

@Test(arguments: ["directory", "missing-parent", "parent-is-file"])
@MainActor func saveInvalidFilesystemStateDoesNotChangeCheckpoint(_ kind: String) throws {
    try withSaveDirectory { directory in
        let parent = directory.appendingPathComponent("parent.pyetgr")
        let sentinel = Data("parent file".utf8)
        try sentinel.write(to: parent)
        let target: URL
        if kind == "directory" {
            target = directory.appendingPathComponent("target.pyetgr", isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        } else if kind == "parent-is-file" { target = parent.appendingPathComponent("child.pyetgr") }
        else { target = directory.appendingPathComponent("missing/child.pyetgr") }
        let session = DocumentSession(document: .preview)
        saveEdit(session, "B")
        let revision = session.revision
        let checkpoint = session.savedStateID
        var outcome: Result<DocumentSaveResult, Error>?
        session.saveService.save(to: target) { outcome = $0 }
        #expect(throws: (any Error).self) { try #require(outcome).get() }
        #expect(session.revision == revision && session.savedStateID == checkpoint && session.isDirty)
        #expect(session.sourceURL == nil && session.saveService.lastDiskWrite == nil)
        #expect(try Data(contentsOf: parent) == sentinel)
    }
}

@Test(arguments: ["transaction", "legacy-page", "legacy-station", "import-railway", "session-direct", "workspace-direct", "legacy-flag"])
@MainActor func saveInterleavedEditsKeepCurrentDirtyAndRecordWrittenVersion(_ path: String) throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("interleaved.pyetgr")
        var workspace: DiagramWorkspace!
        workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            switch path {
            case "transaction": workspace.addTrain()
            case "legacy-page": workspace.updateActivePage(note: "during save")
            case "legacy-station": workspace.updateStation(at: 0, tracks: ["during save"])
            case "import-railway": workspace.mergeRailways([Railway(name: "imported", stations: [])])
            case "session-direct": workspace.session.document.note = "during save"
            case "workspace-direct": workspace.document.note = "during save"
            case "legacy-flag": workspace.isDirty = true
            default: Issue.record("Unknown edit path")
            }
            workspace.isDirty = false
            try data.write(to: url, options: .atomic)
        }))
        defer { workspace = nil }
        let written = workspace.session.revision
        let bytes = try QETRCFileEncoder.encode(workspace.document)
        workspace.sourceURL = target
        workspace.save()
        #expect(try Data(contentsOf: target) == bytes)
        #expect(workspace.isDirty && workspace.session.currentStateID != written.stateID)
        #expect(workspace.session.savedStateID == written.stateID)
        #expect(workspace.session.lastConfirmedSave?.revision == written)
        #expect(workspace.sourceURL == target)
        #expect(workspace.session.saveService.lastDiskWrite?.revision == written)
    }
}

@Test(arguments: ["undo", "redo"])
@MainActor func saveUndoRedoDuringWriteUsesActualDiskCheckpoint(_ operation: String) throws {
    try withSaveDirectory { directory in
        var session: DocumentSession!
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            if operation == "undo" { session.undo() } else { session.redo() }
            try data.write(to: url, options: .atomic)
        }))
        saveEdit(session, "B")
        if operation == "redo" { session.undo() }
        defer { session = nil }
        let captured = session.revision
        let originalNote = session.document.note
        var outcome: Result<DocumentSaveResult, Error>?
        let target = directory.appendingPathComponent("history.pyetgr")
        session.saveService.save(to: target) { outcome = $0 }
        let saved = try #require(outcome).get()
        #expect(saved.confirmation == .interveningChanges(contentMatches: false))
        #expect(session.savedStateID == captured.stateID && session.isDirty)
        #expect(try savedNote(Data(contentsOf: target)) == originalNote)
        if operation == "undo" { session.redo() } else { session.undo() }
        #expect(session.currentStateID == captured.stateID && !session.isDirty)
    }
}

@Test @MainActor func saveSameStateDifferentGenerationRecordsDiskButRejectsCurrentRevisionClaim() throws {
    try withSaveDirectory { directory in
        var session: DocumentSession!
        var captured: DocumentRevision!
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            saveEdit(session, "C")
            session.undo()
            #expect(session.currentStateID == captured.stateID && session.generation != captured.generation)
            #expect(!session.markSaved(ifCurrent: captured))
            try data.write(to: url, options: .atomic)
        }))
        saveEdit(session, "B")
        defer { session = nil }
        captured = session.revision
        var outcome: Result<DocumentSaveResult, Error>?
        session.saveService.save(to: directory.appendingPathComponent("same-state.pyetgr")) { outcome = $0 }
        let result = try #require(outcome).get()
        #expect(result.confirmation == .interveningChanges(contentMatches: true))
        #expect(result.receipt.revision == captured)
        #expect(session.revision != captured && session.savedStateID == captured.stateID && !session.isDirty)
        #expect(session.canRedo)
    }
}

@Test(arguments: ["open", "new"])
@MainActor func saveOldDocumentCompletionCannotChangeReplacement(_ operation: String) throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("old.pyetgr")
        let other = directory.appendingPathComponent("other.pyetgr")
        try Data(#"{"line":{"name":"other","stations":[]},"markdown":"replacement"}"#.utf8).write(to: other)
        var workspace: DiagramWorkspace!
        var afterSwitch: DocumentRevision!
        var statusAfterSwitch = ""
        workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            if operation == "open" { workspace.open(other) } else { workspace.newDiagram() }
            afterSwitch = workspace.session.revision
            statusAfterSwitch = workspace.status
            try data.write(to: url, options: .atomic)
        }))
        defer { workspace = nil }
        workspace.addTrain()
        workspace.sourceURL = target
        let previousIdentity = workspace.session.documentID
        workspace.save()
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(workspace.session.documentID != previousIdentity && workspace.session.revision == afterSwitch)
        #expect(workspace.status == statusAfterSwitch && !workspace.isDirty)
        #expect(workspace.sourceURL == (operation == "open" ? other : nil))
        #expect(workspace.session.lastConfirmedSave == nil)
        #expect(workspace.session.saveService.lastDiskWrite?.documentID == previousIdentity)
    }
}

@Test(arguments: [false, true])
@MainActor func saveReentrantRequestsAreFIFOForSameAndDifferentTargets(_ differentTarget: Bool) throws {
    try withSaveDirectory { directory in
        let first = directory.appendingPathComponent("first.pyetgr")
        let second = differentTarget ? directory.appendingPathComponent("second.json") : first
        var session: DocumentSession!
        var writtenNotes: [String] = []
        var outcomes: [DocumentSaveResult] = []
        var depth = 0
        var maximumDepth = 0
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            depth += 1; maximumDepth = max(maximumDepth, depth)
            defer { depth -= 1 }
            if writtenNotes.isEmpty {
                writtenNotes.append(try savedNote(data))
                saveEdit(session, "C")
                session.saveService.save(to: second) { result in
                    if case .success(let value) = result { outcomes.append(value) }
                    else { Issue.record("Second save failed") }
                }
                #expect(outcomes.isEmpty)
            } else { writtenNotes.append(try savedNote(data)) }
            try data.write(to: url, options: .atomic)
        }))
        defer { session = nil }
        saveEdit(session, "B")
        session.saveService.save(to: first) { result in
            if case .success(let value) = result { outcomes.append(value) }
            else { Issue.record("First save failed") }
        }
        #expect(writtenNotes == ["B", "C"] && maximumDepth == 1)
        #expect(outcomes.count == 2)
        let firstResult = try #require(outcomes.first)
        let lastResult = try #require(outcomes.last)
        #expect(firstResult.receipt.sequence < lastResult.receipt.sequence)
        #expect(firstResult.confirmation == .interveningChanges(contentMatches: false))
        #expect(lastResult.confirmation == .currentRevision && !session.isDirty)
        #expect(session.sourceURL == second && session.savedStateID == lastResult.receipt.revision.stateID)
        #expect(try savedNote(Data(contentsOf: second)) == "C")
        if differentTarget { #expect(try savedNote(Data(contentsOf: first)) == "B") }
    }
}

@Test @MainActor func saveReentrantEncodingCannotReverseWriteOrder() throws {
    try withSaveDirectory { (directory: URL) throws -> Void in
        let target = directory.appendingPathComponent("encoder.pyetgr")
        var session: DocumentSession!
        var encodeCount = 0
        var notes: [String] = []
        session = DocumentSession(document: .preview, saveDependencies: .init(encode: { snapshot in
            encodeCount += 1
            if encodeCount == 1 {
                saveEdit(session, "C")
                session.saveService.save(to: target)
            }
            return try QETRCFileEncoder.encode(snapshot)
        }, writeAtomically: { data, url in
            notes.append(try savedNote(data))
            try data.write(to: url, options: .atomic)
        }))
        defer { session = nil }
        saveEdit(session, "B")
        session.saveService.save(to: target)
        #expect(notes == ["B", "C"] && encodeCount == 2)
        #expect(try savedNote(Data(contentsOf: target)) == "C")
        #expect(!session.isDirty)
    }
}

@Test @MainActor func saveFailedFirstRequestDoesNotBlockQueuedSuccess() throws {
    try withSaveDirectory { (directory: URL) throws -> Void in
        let target = directory.appendingPathComponent("queue.pyetgr")
        var session: DocumentSession!
        var count = 0
        var failures = 0
        var successes = 0
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            count += 1
            if count == 1 {
                saveEdit(session, "C")
                session.saveService.save(to: target) { if case .success = $0 { successes += 1 } }
                throw SaveTestError.write
            }
            try data.write(to: url, options: .atomic)
        }))
        defer { session = nil }
        saveEdit(session, "B")
        session.saveService.save(to: target) { if case .failure = $0 { failures += 1 } }
        #expect(failures == 1 && successes == 1 && count == 2)
        #expect(try savedNote(Data(contentsOf: target)) == "C")
        #expect(!session.isDirty && session.saveService.lastDiskWrite?.sequence == 2)
    }
}

@Test @MainActor func saveQueuedOldDocumentRequestIsRejectedBeforeWriting() throws {
    try withSaveDirectory { directory in
        let target = directory.appendingPathComponent("active.pyetgr")
        let queued = directory.appendingPathComponent("queued.pyetgr")
        var session: DocumentSession!
        var writes = 0
        var queuedFailed = false
        session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            writes += 1
            session.saveService.save(to: queued) { if case .failure = $0 { queuedFailed = true } }
            session.replaceDocument(.preview)
            try data.write(to: url, options: .atomic)
        }))
        defer { session = nil }
        session.saveService.save(to: target)
        #expect(writes == 1 && queuedFailed)
        #expect(!FileManager.default.fileExists(atPath: queued.path))
        #expect(session.sourceURL == nil && session.lastConfirmedSave == nil && !session.isDirty)
        #expect(session.saveService.lastDiskWrite != nil)
    }
}

@Test @MainActor func savePreservesUndoRedoAndCleanStateOnCheckpointReturn() throws {
    try withSaveDirectory { directory in
        let session = DocumentSession(document: .preview)
        saveEdit(session, "B"); saveEdit(session, "C")
        session.undo()
        let before = session.revision
        session.saveService.save(to: directory.appendingPathComponent("history.pyetgr"))
        #expect(session.revision == before && session.canUndo && session.canRedo && !session.isDirty)
        session.redo()
        #expect(session.isDirty && session.document.note == "C")
        session.undo()
        #expect(!session.isDirty && session.currentStateID == before.stateID)
        session.undo()
        #expect(session.isDirty && session.canRedo)
    }
}

@Test(arguments: ["trc", "trf", "csv", "png", "pdf", "unknown"])
@MainActor func saveServiceRejectsNonFullDocumentTargets(_ fileExtension: String) throws {
    try withSaveDirectory { directory in
        let session = DocumentSession(document: .preview)
        saveEdit(session, "B")
        let before = session.revision
        let checkpoint = session.savedStateID
        let target = directory.appendingPathComponent("export.\(fileExtension)")
        var failed = false
        session.saveService.save(to: target) { if case .failure = $0 { failed = true } }
        #expect(failed && !FileManager.default.fileExists(atPath: target.path))
        #expect(session.revision == before && session.savedStateID == checkpoint && session.isDirty)
    }
}

@Test @MainActor func saveServiceRejectsNonFileURLWithoutCallingWriter() {
    var writes = 0
    let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { _, _ in writes += 1 }))
    var failed = false
    session.saveService.save(to: URL(string: "https://example.invalid/not-a-file.pyetgr")!) { if case .failure = $0 { failed = true } }
    #expect(failed && writes == 0 && session.lastConfirmedSave == nil)
}

@Test(arguments: [false, true])
@MainActor func saveImportedTRCRoutesToFullSaveAsWithoutOverwritingExchange(_ cancel: Bool) throws {
    try withSaveDirectory { directory in
        let exchange = directory.appendingPathComponent("input.trc")
        let full = directory.appendingPathComponent("full.pyetgr")
        let preview = DiagramDocument.preview
        let data = try TRCExchange.encode(preview, railway: preview.railway)
        try data.write(to: exchange)
        var picks = 0
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in
            picks += 1; complete(cancel ? nil : full)
        })
        workspace.open(exchange)
        workspace.addTrain()
        let checkpoint = workspace.session.savedStateID
        workspace.save()
        #expect(picks == 1)
        #expect(try Data(contentsOf: exchange) == data)
        if cancel {
            #expect(workspace.sourceURL == exchange && workspace.isDirty && workspace.session.savedStateID == checkpoint)
            #expect(!FileManager.default.fileExists(atPath: full.path))
        } else {
            #expect(workspace.sourceURL == full && !workspace.isDirty)
            #expect(try QETRCFileDecoder.decode(Data(contentsOf: full), fallbackName: "full").trains.count == workspace.document.trains.count)
        }
    }
}

@Test(arguments: ["trc", "trf", "csv", "png", "pdf", "pyetgr"])
@MainActor func saveExportWriteBoundaryCannotAdvanceFullDocumentCheckpoint(_ fileExtension: String) throws {
    try withSaveDirectory { directory in
        let workspace = DiagramWorkspace(document: .preview)
        workspace.addTrain(); workspace.addTypeRule(); workspace.undo()
        let revision = workspace.session.revision
        let checkpoint = workspace.session.savedStateID
        let url = workspace.sourceURL
        let payload = Data("test export payload".utf8)
        try workspace.writeExport(payload, to: directory.appendingPathComponent("projection.\(fileExtension)"))
        #expect(workspace.session.revision == revision && workspace.session.savedStateID == checkpoint)
        #expect(workspace.isDirty && workspace.sourceURL == url)
        #expect(workspace.session.canUndo && workspace.session.canRedo)
        #expect(workspace.session.saveService.lastDiskWrite == nil)
    }
}

@Test(arguments: [false, true])
@MainActor func saveExportCannotOverwriteActiveFullDocument(_ dirty: Bool) throws {
    try withSaveDirectory { directory in
        let workspace = DiagramWorkspace(document: .preview)
        let target = directory.appendingPathComponent("full.pyetgr")
        workspace.sourceURL = target
        workspace.addTrain(); workspace.save()
        if dirty { workspace.addTypeRule() }
        let original = try Data(contentsOf: target)
        let revision = workspace.session.revision
        let checkpoint = workspace.session.savedStateID
        #expect(throws: (any Error).self) {
            try workspace.writeExport(Data("partial projection".utf8), to: target)
        }
        #expect(try Data(contentsOf: target) == original)
        #expect(workspace.session.revision == revision && workspace.session.savedStateID == checkpoint)
        #expect(workspace.isDirty == dirty)
    }
}

@Test(arguments: ["missing", "empty", "rules-only", "color-only", "line-only", "explicit-zero", "global-inheritance", "transparent"])
@MainActor func saveS1SparseConfigurationAndPartialPensRemainCompatible(_ name: String) throws {
    try withSaveDirectory { directory in
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Compatibility/qt-sparse-type-configs.json")
        let cases = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [[String: Any]])
        let config = try #require(cases.first { $0["name"] as? String == name }?["config"] as? [String: Any])
        let root: [String: Any] = ["line": ["name": "sparse", "stations": []], "config": config,
            "extension_root": ["keep": true], "trains": [["checi": ["G1", "", ""], "type": "客运测试", "passenger": 1,
                "UI": ["Color": "#fedcba", "LineWidth": 0, "LineStyle": 0, "extension_pen": "keep"], "timetable": []]]]
        let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: name))
        let target = directory.appendingPathComponent("sparse.pyetgr")
        workspace.sourceURL = target
        workspace.save()
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: target)) as? [String: Any])
        #expect(NSDictionary(dictionary: try #require(saved["config"] as? [String: Any])).isEqual(to: config))
        #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
        let trains = try #require(saved["trains"] as? [[String: Any]])
        let pen = try #require(trains[0]["UI"] as? [String: Any])
        #expect(pen["Color"] as? String == "#fedcba" && pen["LineWidth"] as? Double == 0)
        #expect(pen["LineStyle"] as? Int == 0 && pen["extension_pen"] as? String == "keep")
        #expect(!workspace.isDirty)
    }
}
