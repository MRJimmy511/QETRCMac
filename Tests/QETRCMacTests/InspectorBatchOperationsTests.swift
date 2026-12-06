import Foundation
import Testing
@testable import QETRCMac

@MainActor private func batchFixture32() -> DiagramWorkspace {
    var document = DiagramDocument.preview
    let originals = document.trains
    document.trains = (1...32).map { index in
        let source = originals[index % originals.count]
        return Train(number: "S7-\(index)", category: source.category, origin: source.origin,
                     destination: source.destination, color: source.color, stops: source.stops)
    }
    return DiagramWorkspace(document: document)
}

@Test(arguments: [1, 3, 32])
@MainActor func inspectorBatchOperationsUseOnlyExplicitTargets(_ count: Int) {
    let workspace = batchFixture32()
    let ids = Set(workspace.document.trains.prefix(count).map(\.id))
    let selection = count == 32 ? [workspace.document.trains[0].id] : Array(ids)
    workspace.selectedTrainIDs = Set(selection)
    #expect(workspace.filteredTrains.count == 32)
    let targets = count == 32 ? Set(workspace.filteredTrains.map(\.id)) : workspace.selectedTrainIDs
    workspace.setCategoryForFilteredTrains("S7", targets: targets)
    #expect(workspace.document.trains.filter { $0.category == "S7" }.count == count)
    workspace.setVisibilityForFilteredTrains(false, targets: targets)
    workspace.setPenForFilteredTrains(width: 3, style: 2, targets: targets)
    workspace.addTagToFilteredTrains("测试标记", targets: targets)
    #expect(workspace.document.trains.filter { !$0.visible && $0.lineWidth == 3 && $0.lineStyle == 2 && $0.tags == ["测试标记"] }.count == count)
    workspace.removeTagFromFilteredTrains("测试标记", targets: targets)
    #expect(workspace.document.trains.allSatisfy { $0.tags.isEmpty })
    workspace.undo()
    #expect(workspace.document.trains.filter { $0.tags == ["测试标记"] }.count == count)
    workspace.redo()
    #expect(workspace.document.trains.allSatisfy { $0.tags.isEmpty })
    workspace.resetPenForFilteredTrains(targets: targets)
    #expect(workspace.document.trains.filter { targets.contains($0.id) }.allSatisfy { $0.lineWidth == 0 && $0.lineStyle == 1 })
}

@Test @MainActor func inspectorCopyPreviewRejectsConflictsAndCommitsOnceThenReopens() throws {
    let workspace = batchFixture32()
    let originals = workspace.document.trains
    let targets = Set(originals.prefix(3).map(\.id))
    let initial = workspace.session.revision
    var draft = try #require(workspace.prepareTrainCopies(targets: targets, offset: -7))
    #expect(workspace.session.revision == initial && !workspace.session.canUndo)
    draft.rows[0].number = originals[1].number
    #expect(workspace.commitTrainCopies(draft) == 0)
    #expect(workspace.session.revision == initial && !workspace.session.canUndo)
    for index in draft.rows.indices { draft.rows[index].number = "COPY-\(index)" }
    #expect(workspace.commitTrainCopies(draft) == 3)
    #expect(workspace.document.trains.count == 35)
    #expect(workspace.document.trains.prefix(32).map(\.number) == originals.map(\.number))
    #expect(workspace.document.trains.last?.stops.first?.departure == originals[2].stops[0].departure - 7)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("s7.pyetgr")
    workspace.sourceURL = url
    workspace.save()
    let reopened = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "s7")
    #expect(reopened.trains.map(\.number) == workspace.document.trains.map(\.number))
    #expect(reopened.trains.suffix(3).map(\.stops) == workspace.document.trains.suffix(3).map(\.stops))
    workspace.undo()
    #expect(workspace.document.trains.count == 32)
    workspace.redo()
    #expect(workspace.document.trains.count == 35)
}

@Test @MainActor func inspectorBatchNoChangeAndStalePreviewKeepRedo() throws {
    let workspace = batchFixture32()
    let train = workspace.document.trains[0]
    let targets: Set<Train.ID> = [train.id]
    let draft = try #require(workspace.prepareTrainCopies(targets: targets, offset: 2))
    workspace.setCategoryForFilteredTrains("试验", targets: targets)
    workspace.undo()
    let revision = workspace.session.revision
    workspace.setCategoryForFilteredTrains(train.category, targets: targets)
    workspace.removeTagFromFilteredTrains("不存在", targets: targets)
    workspace.applyAutomaticTrainEdit(.terminals, targets: [])
    #expect(workspace.commitTrainCopies(draft) == 0)
    #expect(workspace.session.revision == revision && workspace.session.canRedo)
}

@Test @MainActor func inspectorAutomaticEditsRemainScopedAndUndoable() {
    let workspace = batchFixture32()
    let targets: Set<Train.ID> = [workspace.document.trains[0].id]
    let originals = workspace.document.trains
    workspace.updateTrainPresentation(id: originals[0].id, number: "G7001")
    workspace.applyAutomaticTrainEdit(.inferTypes, targets: targets)
    #expect(workspace.document.trains[0].category == "高速")
    #expect(workspace.document.trains.dropFirst().map(\.category) == originals.dropFirst().map(\.category))
    workspace.applyAutomaticTrainEdit(.penStyles, targets: targets)
    #expect(workspace.document.trains.dropFirst().map(\.lineWidth) == originals.dropFirst().map(\.lineWidth))
    workspace.applyAutomaticTrainEdit(.businessStops, targets: targets)
    #expect(workspace.document.trains.dropFirst().map(\.stops) == originals.dropFirst().map(\.stops))
    let revision = workspace.session.revision
    workspace.applyAutomaticTrainEdit(.businessStops, targets: targets)
    #expect(workspace.session.revision == revision)
    workspace.applyAutomaticTrainEdit(.terminals, targets: targets)
    workspace.applyAutomaticTrainEdit(.correctTimetables, targets: targets)
    #expect(workspace.document.trains.dropFirst().map(\.stops) == originals.dropFirst().map(\.stops))
}

@Test @MainActor func inspectorOffsetFieldsHaveSecondPrecisionAndUseExistingHistory() throws {
    #expect(InspectorBatchOperations.offset(negative: false, hours: "01", minutes: "15", seconds: "20") == 4520)
    #expect(InspectorBatchOperations.offset(negative: true, hours: "00", minutes: "02", seconds: "30") == -150)
    #expect(InspectorBatchOperations.offset(negative: false, hours: "00", minutes: "60", seconds: "00") == nil)
    #expect(InspectorBatchOperations.offset(negative: false, hours: "00", minutes: "00", seconds: "60") == nil)
    #expect(InspectorBatchOperations.offset(negative: false, hours: "24", minutes: "00", seconds: "01") == nil)

    let workspace = DiagramWorkspace(document: .preview)
    let source = try #require(workspace.document.trains.first)
    let offset = try #require(InspectorBatchOperations.offset(negative: true, hours: "00", minutes: "02", seconds: "30"))
    let draft = try #require(workspace.prepareTrainCopies(targets: [source.id], offsetSeconds: offset))
    #expect(draft.offsetSeconds == -150)
    workspace.shiftFilteredTrains(bySeconds: offset, targets: [source.id])
    let shifted = try #require(workspace.document.trains.first)
    #expect(shifted.stops.first?.arrivalTime.seconds == 26_850)
    workspace.undo()
    #expect(workspace.document.trains.first?.stops == source.stops)
    workspace.redo()
    #expect(workspace.document.trains.first?.stops == shifted.stops)
}
