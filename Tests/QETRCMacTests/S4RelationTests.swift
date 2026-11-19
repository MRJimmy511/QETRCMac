import Testing
@testable import QETRCMac

@Test @MainActor func s4DeletingTrainClearsPathAndDoesNotReattachSameName() {
    var document = DiagramDocument.preview
    let train = document.trains[0]
    document.paths = [.init(name: "P", note: "", trainNumbers: [train.number], valid: true)]
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = train.id
    workspace.removeSelectedTrain()
    #expect(workspace.document.paths[0].trainNumbers.isEmpty)
    workspace.undo()
    #expect(workspace.document.paths[0].trainNumbers == [train.number])
    workspace.redo()
    #expect(workspace.document.paths[0].trainNumbers.isEmpty)
}

@Test @MainActor func s4PathNoOpPreservesRevisionAndRedo() {
    var document = DiagramDocument.preview
    document.paths = [.init(name: "P", note: "", trainNumbers: [], valid: true)]
    let workspace = DiagramWorkspace(document: document)
    workspace.updatePathMetadata(at: 0, name: "P2")
    workspace.undo()
    let revision = workspace.session.revision
    let saved = workspace.session.savedStateID
    workspace.updatePathMetadata(at: 0, name: "P")
    #expect(workspace.session.revision == revision)
    #expect(workspace.session.savedStateID == saved)
    #expect(workspace.session.canRedo)
    workspace.redo()
    #expect(workspace.document.paths[0].name == "P2")
}

@Test @MainActor func s4LocalRailwayRenameDoesNotRewriteTrainRecords() {
    let workspace = DiagramWorkspace(document: .preview)
    let before = workspace.document.trains
    workspace.renameStation(at: 0, to: "仅线路改名")
    #expect(workspace.document.trains.map(\.stops) == before.map(\.stops))
    #expect(workspace.document.trains.map(\.origin) == before.map(\.origin))
    #expect(workspace.document.trains.map(\.destination) == before.map(\.destination))
}
