import Testing
@testable import QETRCMac

@Test @MainActor func inspectorDeletionCancellationDoesNotEditDocument() {
    let workspace = DiagramWorkspace(document: .preview)
    workspace.selectedTrainID = workspace.document.trains[0].id
    let revision = workspace.session.revision
    let ids = workspace.document.trains.map(\.id)
    var pending = InspectorDeletionRequest(workspace: workspace)
    #expect(pending != nil)
    pending = nil // Dismissing the UI request does not call a business operation.
    #expect(workspace.document.trains.map(\.id) == ids)
    #expect(workspace.session.revision == revision)
    #expect(!workspace.isDirty)
}

@Test @MainActor func inspectorDeletionConfirmationUsesExistingUndoRedo() {
    let workspace = DiagramWorkspace(document: .preview)
    let ids = workspace.document.trains.map(\.id)
    workspace.selectedTrainID = ids[0]
    let request = InspectorDeletionRequest(workspace: workspace)
    #expect(request?.confirm(in: workspace) == true)
    #expect(workspace.document.trains.map(\.id) == Array(ids.dropFirst()))
    workspace.undo()
    #expect(workspace.document.trains.map(\.id) == ids)
    workspace.redo()
    #expect(workspace.document.trains.map(\.id) == Array(ids.dropFirst()))
}

@Test @MainActor func inspectorDeletionCannotDeleteChangedSelection() {
    let workspace = DiagramWorkspace(document: .preview)
    let ids = workspace.document.trains.map(\.id)
    workspace.selectedTrainID = ids[0]
    let request = InspectorDeletionRequest(workspace: workspace)
    workspace.selectedTrainID = ids[1]
    #expect(request?.confirm(in: workspace) == false)
    #expect(workspace.document.trains.map(\.id) == ids)
    #expect(!workspace.isDirty)
}

@Test @MainActor func inspectorDeletionRejectsStaleRevisionAndMissingSelection() {
    let workspace = DiagramWorkspace(document: .preview)
    #expect(InspectorDeletionRequest(workspace: workspace) == nil)
    workspace.selectedTrainID = workspace.document.trains[0].id
    let request = InspectorDeletionRequest(workspace: workspace)
    workspace.shiftSelectedTrain(by: 5)
    workspace.undo() // Even the same restored state must not reuse an old confirmation.
    let ids = workspace.document.trains.map(\.id)
    #expect(request?.confirm(in: workspace) == false)
    #expect(workspace.document.trains.map(\.id) == ids)
}
