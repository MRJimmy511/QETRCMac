import Foundation
import Observation
import Testing
import os
@testable import QETRCMac

private enum TransactionTestError: Error { case rejected }

@MainActor @discardableResult
private func setTransactionNote(_ session: DocumentSession, _ value: String) -> Bool {
    session.performTransaction(.init("修改备注")) { document in
        guard document.note != value else { return .unchanged }
        document.note = value
        return .changed
    }
}

@Test @MainActor func transactionCommitHasIdentityAndMonotonicGeneration() {
    let session = DocumentSession(document: .preview)
    let initial = session.revision
    #expect(!session.isDirty && !session.canUndo && !session.canRedo)
    #expect(setTransactionNote(session, "edit"))
    #expect(session.currentStateID != initial.stateID)
    #expect(session.generation == initial.generation + 1)
    #expect(session.document.note == "edit" && session.isDirty)
    #expect(session.canUndo && !session.canRedo)
    #expect(session.undoActionName == "修改备注")
}

@Test @MainActor func transactionThrowRollsBackCandidateAndPreservesRedo() throws {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "redo target")
    #expect(session.undo())
    let revision = session.revision
    let note = session.document.note
    #expect(throws: TransactionTestError.self) {
        try session.performTransaction(.init("失败")) { candidate in
            candidate.note = "must not escape"
            candidate.trains.removeAll()
            throw TransactionTestError.rejected
        }
    }
    #expect(session.revision == revision && session.document.note == note)
    #expect(session.canRedo && !session.canUndo && !session.isDirty)
    #expect(session.redo())
    #expect(session.document.note == "redo target")
}

@Test @MainActor func transactionUnchangedDiscardsCandidateWithoutHistoryOrNotification() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "redo target")
    #expect(session.undo())
    let revision = session.revision
    let count = session.document.trains.count
    let notifications = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking {
        _ = session.document
        _ = session.revision
        _ = session.canRedo
    } onChange: {
        notifications.withLock { $0 += 1 }
    }
    #expect(!session.performTransaction(.init("无变化")) { candidate in
        candidate.trains.removeAll()
        return .unchanged
    })
    #expect(session.revision == revision && session.document.trains.count == count)
    #expect(session.canRedo && !session.canUndo && !session.isDirty)
    #expect(notifications.withLock { $0 } == 0)
}

@Test @MainActor func transactionUndoRedoRestoreIDsButNeverRewindGeneration() {
    let session = DocumentSession(document: .preview)
    let a = session.currentStateID
    setTransactionNote(session, "B")
    let b = session.currentStateID
    setTransactionNote(session, "C")
    let c = session.currentStateID
    let generation = session.generation
    #expect(session.undo() && session.currentStateID == b)
    #expect(session.generation == generation + 1)
    #expect(session.undo() && session.currentStateID == a && !session.isDirty)
    #expect(session.generation == generation + 2)
    #expect(!session.undo() && session.generation == generation + 2)
    #expect(session.redo() && session.currentStateID == b)
    #expect(session.redo() && session.currentStateID == c)
    #expect(session.generation == generation + 4)
    #expect(!session.redo() && session.generation == generation + 4)
}

@Test @MainActor func transactionBranchEditGetsNewIDAndClearsRedoOnlyOnCommit() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "B")
    let b = session.currentStateID
    setTransactionNote(session, "C")
    let discarded = session.currentStateID
    #expect(session.undo())
    #expect(!setTransactionNote(session, "B") && session.canRedo)
    #expect(setTransactionNote(session, "D"))
    #expect(session.currentStateID != b && session.currentStateID != discarded)
    #expect(!session.canRedo && !session.redo())
    #expect(session.undo() && session.currentStateID == b)
    #expect(session.redo() && session.document.note == "D")
}

@Test @MainActor func transactionSavedCheckpointUsesStateIdentityNotGeneration() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "saved B")
    let saved = session.revision
    #expect(session.markSaved(ifCurrent: saved))
    #expect(!session.isDirty)
    setTransactionNote(session, "C")
    #expect(session.isDirty)
    #expect(session.undo())
    #expect(session.currentStateID == saved.stateID && !session.isDirty)
    #expect(session.generation > saved.generation)
    #expect(session.undo() && session.isDirty)
    #expect(session.redo() && !session.isDirty)
    #expect(session.redo() && session.isDirty)
}

@Test @MainActor func transactionRejectsStaleSaveCheckpointEvenAfterUndoToSameState() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "B")
    let stale = session.revision
    let originalCheckpoint = session.savedStateID
    setTransactionNote(session, "C")
    #expect(!session.markSaved(ifCurrent: stale))
    #expect(session.savedStateID == originalCheckpoint)
    #expect(session.undo() && session.currentStateID == stale.stateID)
    #expect(!session.markSaved(ifCurrent: stale))
    #expect(session.savedStateID == originalCheckpoint && session.isDirty)
    #expect(session.markSaved(ifCurrent: session.revision) && !session.isDirty)
}

@Test @MainActor func transactionResetInvalidatesOldRevisionAndClearsTheSameHistory() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "B")
    let previous = session.revision
    session.replaceDocument(.preview)
    #expect(session.currentStateID != previous.stateID)
    #expect(session.generation == previous.generation + 1)
    #expect(!session.isDirty && !session.canUndo && !session.canRedo)
    #expect(!session.markSaved(ifCurrent: previous))
}

@Test @MainActor func transactionBoundedHistoryDoesNotReuseOrConfuseSavedIDs() {
    let session = DocumentSession(document: .preview, historyLimit: 2)
    let saved = session.savedStateID
    for note in ["B", "C", "D"] { setTransactionNote(session, note) }
    #expect(session.undo() && session.document.note == "C")
    #expect(session.undo() && session.document.note == "B")
    #expect(!session.undo() && session.currentStateID != saved && session.isDirty)
}

@Test @MainActor func transactionNestedEntryIsRejectedWithoutASecondCommit() {
    let session = DocumentSession(document: .preview)
    let initial = session.revision
    let committed = session.performTransaction(.init("outer")) { candidate in
        #expect(!setTransactionNote(session, "inner"))
        candidate.note = "outer"
        return .changed
    }
    #expect(committed)
    #expect(session.generation == initial.generation + 1 && session.document.note == "outer")
    #expect(session.undo() && !session.canUndo)
}

@Test @MainActor func transactionLegacyWritesInvalidateStateButDoNotInventUndo() {
    let session = DocumentSession(document: .preview)
    setTransactionNote(session, "B")
    #expect(session.undo() && session.canRedo)
    let initial = session.revision
    session.document.note = "untracked compatibility write"
    #expect(session.currentStateID != initial.stateID)
    #expect(session.generation > initial.generation && session.isDirty)
    #expect(!session.canRedo && !session.canUndo)
}

@Test @MainActor func transactionSupersededCandidateDoesNotOverwriteLegacyWrite() {
    let session = DocumentSession(document: .preview)
    let initial = session.revision
    let committed = session.performTransaction(.init("superseded")) { candidate in
        candidate.note = "candidate"
        session.document.note = "legacy escape hatch"
        return .changed
    }
    #expect(!committed && session.document.note == "legacy escape hatch")
    #expect(session.generation == initial.generation + 1 && session.isDirty)
    #expect(!session.canUndo && !session.canRedo)
}

@Test @MainActor func transactionRejectedNestedWorkspaceCommandKeepsWindowState() {
    let workspace = transactionWorkspace()
    let session = workspace.session
    let status = workspace.status
    let selection = workspace.selectedTrainID
    let count = workspace.document.trains.count
    session.performTransaction(.init("outer")) { candidate in
        workspace.addTrain()
        candidate.note = "outer"
        return .changed
    }
    #expect(workspace.status == status && workspace.selectedTrainID == selection)
    #expect(session.document.trains.count == count)
    #expect(session.undo() && !session.canUndo)
}

@MainActor private func transactionWorkspace() -> DiagramWorkspace {
    var document = DiagramDocument.preview
    document.typeRules = [.init(category: "A", pattern: "^A", passenger: true),
                          .init(category: "B", pattern: "^B", passenger: false)]
    document.typeStyles["A"] = .init(colorHex: "#123456", lineStyle: 1, lineWidth: 2)
    return DiagramWorkspace(document: document)
}

@Test(arguments: ["inspector", "add-train", "visibility", "add-rule", "update-rule", "remove-rule", "move-rule", "type-style"])
@MainActor func transactionActualWorkspaceCommandsCommitExactlyOnce(_ operation: String) throws {
    let workspace = transactionWorkspace()
    let session = workspace.session
    let before = session.revision
    let data = try QETRCFileEncoder.encode(session.document)
    switch operation {
    case "inspector": workspace.updateTrainPresentation(id: workspace.document.trains[0].id, number: "renamed", passenger: 2)
    case "add-train": workspace.addTrain()
    case "visibility": workspace.setAllTrainVisibility(false)
    case "add-rule": workspace.addTypeRule()
    case "update-rule": workspace.updateTypeRule(at: 0, pattern: "^updated")
    case "remove-rule": workspace.removeTypeRule(at: 0)
    case "move-rule": workspace.moveTypeRule(from: IndexSet(integer: 0), to: 2)
    case "type-style": workspace.updateTypeStyle(named: "A", colorHex: "#2468AC")
    default: Issue.record("Unknown operation")
    }
    #expect(session.generation == before.generation + 1)
    #expect(session.currentStateID != before.stateID && workspace.isDirty)
    #expect(session.undoActionName != nil && session.canUndo)
    let edited = session.currentStateID
    workspace.undo()
    #expect(session.currentStateID == before.stateID && !workspace.isDirty)
    #expect(try QETRCFileEncoder.encode(session.document) == data)
    #expect(!session.canUndo && session.canRedo)
    workspace.redo()
    #expect(session.currentStateID == edited && workspace.isDirty)
}

@Test(arguments: ["inspector", "visibility", "rule", "move-rule", "type-style", "invalid-rule", "invalid-move"])
@MainActor func transactionActualWorkspaceNoOpsPreserveRedo(_ operation: String) {
    let workspace = transactionWorkspace()
    workspace.addTrain()
    workspace.undo()
    let session = workspace.session
    let revision = session.revision
    let train = workspace.document.trains[0]
    switch operation {
    case "inspector": workspace.updateTrainPresentation(id: train.id, number: train.number, passenger: train.passenger, lineWidth: train.lineWidth)
    case "visibility": workspace.setAllTrainVisibility(true)
    case "rule": workspace.updateTypeRule(at: 0, pattern: workspace.document.typeRules[0].pattern)
    case "move-rule": workspace.moveTypeRule(from: IndexSet(integer: 0), to: 1)
    case "type-style": workspace.updateTypeStyle(named: "A", colorHex: "#123456", lineStyle: 1, lineWidth: 2)
    case "invalid-rule": workspace.removeTypeRule(at: -1)
    case "invalid-move": workspace.moveTypeRule(from: IndexSet(integer: 99), to: 0)
    default: Issue.record("Unknown operation")
    }
    #expect(session.revision == revision && !workspace.isDirty)
    #expect(session.canRedo && !session.canUndo)
    workspace.redo()
    #expect(workspace.document.trains.count == DiagramDocument.preview.trains.count + 1)
}

@Test @MainActor func transactionInspectorValidationPreservesRedoAndReferencesAreAtomic() {
    var document = DiagramDocument.preview
    let number = document.trains[0].number
    document.routings = [TrainRouting(name: "routing", model: "", owner: "", note: "", entries: [.init(trainNumber: number, link: true, virtual: false)])]
    document.paths = [TrainPath(name: "path", note: "", startStation: "", segments: [], rulers: [], trainNumbers: [number], valid: true)]
    let workspace = DiagramWorkspace(document: document)
    let session = workspace.session
    workspace.addTrain()
    workspace.undo()
    let revision = session.revision
    workspace.updateTrainPresentation(id: document.trains[0].id, number: "")
    workspace.updateTrainPresentation(id: document.trains[0].id, number: document.trains[1].number)
    #expect(session.revision == revision && session.canRedo)
    workspace.updateTrainPresentation(id: document.trains[0].id, number: "new name")
    #expect(session.generation == revision.generation + 1 && !session.canRedo)
    #expect(session.document.routings[0].entries[0].trainNumber == "new name")
    #expect(session.document.paths[0].trainNumbers == ["new name"])
    workspace.undo()
    #expect(session.document.trains[0].number == number)
    #expect(session.document.routings[0].entries[0].trainNumber == number)
    #expect(session.document.paths[0].trainNumbers == [number])
    #expect(session.currentStateID == revision.stateID && !workspace.isDirty)
}

@Test @MainActor func transactionLegacyAndMigratedCommandsUseOneSnapshotHistory() {
    let workspace = transactionWorkspace()
    let session = workspace.session
    let initial = session.currentStateID
    workspace.addTrain()
    let first = session.currentStateID
    workspace.updateActivePage(note: "legacy page command")
    let second = session.currentStateID
    workspace.updateTypeStyle(named: "A", lineWidth: 3)
    let third = session.currentStateID
    workspace.undo()
    #expect(session.currentStateID == second && workspace.activePage.note == "legacy page command")
    workspace.undo()
    #expect(session.currentStateID == first && workspace.activePage.note != "legacy page command")
    workspace.undo()
    #expect(session.currentStateID == initial && !workspace.isDirty && !session.canUndo)
    workspace.redo(); workspace.redo(); workspace.redo()
    #expect(session.currentStateID == third && !session.canRedo)
}

@Test @MainActor func transactionSaveCheckpointTracksActualFileSuccessAndFailure() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s2b-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = transactionWorkspace()
    let session = workspace.session
    workspace.sourceURL = directory.appendingPathComponent("saved.pyetgr")
    workspace.addTrain()
    let saved = session.revision
    workspace.save()
    #expect(!workspace.isDirty && session.savedStateID == saved.stateID)
    #expect(session.revision == saved)
    #expect(try QETRCFileDecoder.decode(Data(contentsOf: workspace.sourceURL!), fallbackName: "saved").trains.count == session.document.trains.count)
    workspace.updateTypeStyle(named: "A", lineWidth: 3)
    workspace.sourceURL = directory
    let beforeFailure = session.revision
    workspace.save()
    #expect(workspace.status.contains("保存失败"))
    #expect(session.revision == beforeFailure && session.savedStateID == saved.stateID && workspace.isDirty)
    workspace.undo()
    #expect(session.currentStateID == saved.stateID && !workspace.isDirty)
    workspace.undo()
    #expect(workspace.isDirty)
    workspace.redo()
    #expect(session.currentStateID == saved.stateID && !workspace.isDirty)
}
