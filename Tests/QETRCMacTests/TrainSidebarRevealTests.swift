import SwiftUI
import Testing
@testable import QETRCMac

@MainActor private func viewport(_ w: DiagramWorkspace) -> DiagramNativeViewport {
    DiagramNativeViewport(renderer: w.diagramRenderer(scope: .currentView),
                          state: w.windowState,
                          selectedTrainID: Binding(get: { w.selectedTrainID }, set: { w.selectedTrainID = $0 }))
}

@MainActor @Test func canvasSelectionCanRevealSameRowTwiceWithoutEditing() throws {
    var doc = DiagramDocument.preview
    doc.trains[1].number = doc.trains[0].number
    let w = DiagramWorkspace(document: doc)
    let other = DiagramWorkspace(document: doc)
    let original = w.session.revision
    let request = w.windowState.trainRevealRequest
    let otherRequest = other.windowState.trainRevealRequest
    let id = doc.trains[1].id
    let canvas = viewport(w)
    canvas.selectFromCanvas(id)
    let first = w.windowState.trainRevealRequest
    #expect(first != request && w.selectedTrainIDs == [id])
    canvas.selectFromCanvas(id)
    let second = w.windowState.trainRevealRequest
    #expect(second != first && w.selectedTrainID == id)
    canvas.selectFromCanvas(nil)
    #expect(w.selectedTrainIDs.isEmpty && w.windowState.trainRevealRequest == second)
    w.selectedTrainIDs = [doc.trains[0].id]
    #expect(w.windowState.trainRevealRequest == second)
    #expect(other.windowState.trainRevealRequest == otherRequest && other.selectedTrainIDs.isEmpty)
    #expect(w.session.revision == original && !w.isDirty && !w.session.canUndo)
}

@MainActor @Test func canvasCommandClickRevealsOnlyAddedTrainAndPreservesFilter() {
    let w = DiagramWorkspace(document: .preview)
    let a = w.document.trains[0], b = w.document.trains[1]
    w.addTrain()
    w.undo()
    let revision = w.session.revision
    w.selectedTrainID = a.id
    w.searchText = b.number
    let canvas = viewport(w)
    let before = w.windowState.trainRevealRequest
    canvas.toggleFromCanvas(b.id)
    let added = w.windowState.trainRevealRequest
    #expect(added != before && w.selectedTrainIDs == [a.id,b.id] && w.selectedTrainID == b.id)
    canvas.toggleFromCanvas(b.id)
    #expect(w.windowState.trainRevealRequest == added && w.selectedTrainIDs == [a.id])
    #expect(w.searchText == b.number && w.session.revision == revision && w.session.canRedo)
}
