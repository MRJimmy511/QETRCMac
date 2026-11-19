import Foundation
import Testing
import SwiftUI
@testable import QETRCMac

private func s4OwnershipDocument() -> DiagramDocument {
    let names = ["甲", "乙", "丙", "丁"]
    let railway = Railway(name: "主线", stations: names.enumerated().map { .init(name: $0.element, kilometer: Double($0.offset * 10)) })
    func train(_ number: String, _ offset: Int) -> Train {
        Train(number: number, category: "高速", origin: "", destination: "", color: .blue,
              stops: names.enumerated().map { .init(station: $0.element, arrival: 480 + offset + $0.offset * 10, departure: 481 + offset + $0.offset * 10) })
    }
    let trains = [train("G1", 0), train("G2", 60)]
    let paths = [
        TrainPath(name: "前段", note: "原备注", startStation: "甲", segments: [.init(railwayName: "主线", endStation: "乙", direction: 0, mileage: 10)], rulers: [.init(name: "径路尺", rulerNames: ["基本尺"])], trainNumbers: ["G2", "G1"], valid: true),
        TrainPath(name: "后段", note: "", startStation: "乙", segments: [.init(railwayName: "主线", endStation: "丁", direction: 0, mileage: 20)], trainNumbers: ["G1"], valid: true)
    ]
    return DiagramDocument(title: "S4 独立关系测试", railways: [railway], pages: [.init(name: "页面", railwayNames: [railway.name])], trains: trains, paths: paths)
}

@MainActor private func s4Unchanged(_ workspace: DiagramWorkspace, _ action: () -> Void) throws {
    let revision = workspace.session.revision, saved = workspace.session.savedStateID
    let dirty = workspace.session.isDirty, undo = workspace.session.canUndo, redo = workspace.session.canRedo
    let source = workspace.session.sourceURL
    // Canonical key ordering avoids mistaking Foundation JSON dictionary order
    // for a document mutation; every field and array position is still checked.
    let before = try QETRCFileEncoder.encode(workspace.document, pretty: true)
    action()
    #expect(workspace.session.revision == revision)
    #expect(workspace.session.savedStateID == saved)
    #expect(workspace.session.isDirty == dirty)
    #expect(workspace.session.canUndo == undo && workspace.session.canRedo == redo)
    #expect(workspace.session.sourceURL == source)
    #expect(try QETRCFileEncoder.encode(workspace.document, pretty: true) == before)
}

@Test @MainActor func s4CopyInheritsPathMembershipAndUndoRestoresExactOrder() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let first = workspace.document.trains[0], originalOrder = workspace.document.paths.map(\.trainNumbers)
    workspace.selectedTrainID = first.id
    let generation = workspace.session.generation
    workspace.duplicateSelectedTrain(offset: 0)
    let copy = workspace.document.trains.last!
    #expect(copy.id != first.id && copy.number != first.number)
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1", copy.number])
    #expect(workspace.document.paths[1].trainNumbers == ["G1", copy.number])
    #expect(workspace.document.paths.allSatisfy { $0.resolvedTrainIDs(in: workspace.document.trains).contains(copy.id) })
    #expect(workspace.session.generation == generation + 1)
    workspace.undo()
    #expect(workspace.document.trains.map(\.number) == ["G1", "G2"])
    #expect(workspace.document.paths.map(\.trainNumbers) == originalOrder)
    workspace.redo()
    #expect(workspace.document.trains.last?.id == copy.id)
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1", copy.number])
}

@Test @MainActor func s4BatchCopyPreservesSourceSpecificAssignments() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    #expect(workspace.duplicateFilteredTrains(offset: 0) == 2)
    let copies = Array(workspace.document.trains.suffix(2))
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1"] + copies.map(\.number))
    #expect(workspace.document.paths[1].trainNumbers == ["G1", copies[0].number])
    workspace.undo()
    #expect(workspace.document.trains.count == 2)
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2", "G1"], ["G1"]])
}

@Test @MainActor func s4SplitClearsOriginalAssignmentsAndRestoresObjectsOnUndoRedo() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let source = workspace.document.trains[0]
    workspace.selectedTrainID = source.id
    #expect(workspace.splitSelectedTrain(after: 1))
    let splitIDs = workspace.document.trains.map(\.id)
    #expect(!splitIDs.contains(source.id))
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2"], []])
    workspace.undo()
    #expect(workspace.document.trains[0].id == source.id)
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2", "G1"], ["G1"]])
    workspace.redo()
    #expect(workspace.document.trains.map(\.id) == splitIDs)
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2"], []])
}

@Test @MainActor func s4MergeClearsBothOriginalAssignmentsAndUndoRestoresOrder() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let ids = workspace.document.trains.map(\.id)
    workspace.selectedTrainID = ids[0]
    #expect(workspace.mergeSelectedTrain(with: ids[1]))
    #expect(workspace.document.trains.count == 1)
    #expect(workspace.document.paths.allSatisfy { $0.trainNumbers.isEmpty })
    workspace.undo()
    #expect(workspace.document.trains.map(\.id) == ids)
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2", "G1"], ["G1"]])
    workspace.redo()
    #expect(workspace.document.paths.allSatisfy { $0.trainNumbers.isEmpty })
}

@Test func s4StickyAmbiguousReferenceDoesNotResolveAfterDuplicateRemoved() {
    var document = s4OwnershipDocument()
    var duplicate = document.trains[1]
    duplicate.number = "G1"
    document.trains[1] = duplicate
    document.paths = [document.paths[1]]
    document.resolvePathReferences()
    #expect(document.paths[0].trainReferences == [.unresolved(name: "G1", reason: .ambiguous)])
    document.trains.removeLast()
    document.resolvePathReferences()
    #expect(document.paths[0].trainReferences == [.unresolved(name: "G1", reason: .ambiguous)])
    let result = TrainRailwayBinding.bind(document: document).trains[document.trains[0].id]!
    #expect(result.mode == .ambiguous && result.runs.isEmpty)
}

@Test func s4StickyMissingReferenceDoesNotAttachNewSameNamedObject() {
    var document = s4OwnershipDocument()
    document.paths[0].trainNumbers = ["未来车次"]
    document.paths.removeLast()
    document.resolvePathReferences()
    var new = document.trains[0]
    new.number = "未来车次"
    document.trains = [new]
    document.resolvePathReferences()
    #expect(document.paths[0].trainReferences == [.unresolved(name: "未来车次", reason: .missing)])
    #expect(document.paths[0].resolvedTrainIDs(in: document.trains).isEmpty)
    let result = TrainRailwayBinding.bind(document: document).trains[new.id]!
    #expect(result.mode == .ambiguous && result.runs.isEmpty)
}

@Test @MainActor func s4RenameFollowsIdentityThroughRealSaveReopenAndUndo() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s4-ownership-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let trainID = workspace.document.trains[0].id
    workspace.updateTrainPresentation(id: trainID, number: "G901")
    #expect(workspace.document.paths[0].resolvedTrainIDs(in: workspace.document.trains).last == trainID)
    #expect(workspace.document.paths.map(\.trainNumbers) == [["G2", "G901"], ["G901"]])
    let url = directory.appendingPathComponent("renamed.pyetgr")
    var saveFailure: Error?
    var didSave = false
    workspace.session.saveService.save(to: url) {
        switch $0 { case .success: didSave = true; case .failure(let error): saveFailure = error }
    }
    #expect(didSave && saveFailure == nil)
    #expect(!workspace.session.isDirty)
    let reopened = try DocumentLoadService.load(from: url).document
    #expect(reopened.paths.map(\.trainNumbers) == [["G2", "G901"], ["G901"]])
    let newID = reopened.trains.first { $0.number == "G901" }!.id
    #expect(newID != trainID)
    #expect(reopened.paths.allSatisfy { $0.resolvedTrainIDs(in: reopened.trains).contains(newID) })
    workspace.undo()
    #expect(workspace.document.trains[0].number == "G1" && workspace.document.trains[0].id == trainID)
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1"])
    #expect(workspace.session.isDirty)
    workspace.redo()
    #expect(workspace.document.trains[0].number == "G901")
    #expect(!workspace.session.isDirty)
}

@Test @MainActor func s4MetadataNoOpPreservesCompleteHistoryState() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    workspace.updatePathMetadata(at: 0, name: "前段改名")
    workspace.undo()
    try s4Unchanged(workspace) { workspace.updatePathMetadata(at: 0, name: "前段", startStation: "甲", valid: true) }
    workspace.redo()
    #expect(workspace.document.paths[0].name == "前段改名")
}

@Test @MainActor func s4SegmentNoOpPreservesCompleteHistoryState() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    workspace.updatePathSegment(pathIndex: 0, segmentIndex: 0, endStation: "丙")
    workspace.undo()
    try s4Unchanged(workspace) { workspace.updatePathSegment(pathIndex: 0, segmentIndex: 0, railwayName: "主线", endStation: "乙", mileage: 10) }
    workspace.redo()
    #expect(workspace.document.paths[0].segments[0].endStation == "丙")
}

@Test @MainActor func s4RulerNoOpPreservesCompleteHistoryState() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    workspace.updatePathRuler(pathIndex: 0, rulerIndex: 0, segmentIndex: 0, rulerName: "另一标尺")
    workspace.undo()
    try s4Unchanged(workspace) { workspace.updatePathRuler(pathIndex: 0, rulerIndex: 0, name: "径路尺", segmentIndex: 0, rulerName: "基本尺") }
    workspace.redo()
    #expect(workspace.document.paths[0].rulers[0].rulerNames == ["另一标尺"])
}

@Test @MainActor func s4InvalidPathEditsAndDuplicateNamesDoNotConsumeRedo() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    workspace.updatePathMetadata(at: 0, name: "临时")
    workspace.undo()
    try s4Unchanged(workspace) {
        workspace.updatePathMetadata(at: 0, name: "后段")
        workspace.updatePathMetadata(at: 99, name: "不存在")
        workspace.updatePathSegment(pathIndex: 0, segmentIndex: 99, endStation: "丁")
        workspace.updatePathSegment(pathIndex: 0, segmentIndex: 0, mileage: -.infinity)
        workspace.updatePathRuler(pathIndex: 0, rulerIndex: 0, segmentIndex: 99, rulerName: "错误")
        workspace.toggleTrain(id: UUID(), inPathAt: 0)
        workspace.toggleTrain("不存在的车次", inPathAt: 0)
    }
}

@Test @MainActor func s4DuplicateTrainRenameRefusesWithoutChangingRelationOrHistory() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    workspace.updatePathMetadata(at: 0, name: "临时")
    workspace.undo()
    try s4Unchanged(workspace) { workspace.updateTrainPresentation(id: workspace.document.trains[0].id, number: "G2") }
}

@Test @MainActor func s4CacheRebuildsAfterUndoRestoresStateIDWithNewGeneration() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let first = workspace.document.trains[0]
    let initial = workspace.session.revision
    #expect(workspace.bindingResult.trains[first.id]!.runs.count == 2)
    workspace.toggleTrain(id: first.id, inPathAt: 1)
    #expect(workspace.bindingResult.trains[first.id]!.runs.count == 1)
    workspace.undo()
    #expect(workspace.session.revision.stateID == initial.stateID)
    #expect(workspace.session.revision.generation > initial.generation)
    #expect(workspace.bindingResult.trains[first.id]!.runs.count == 2)
    workspace.redo()
    #expect(workspace.bindingResult.trains[first.id]!.runs.count == 1)
}

@Test @MainActor func s4CacheRebuildsAfterReplacingDocumentWithSameRuntimeTrainID() {
    let document = s4OwnershipDocument(), session = DocumentSession(document: s4OwnershipDocument())
    session.replaceDocument(document)
    let trainID = document.trains[0].id, oldDocumentID = session.documentID
    #expect(session.bindingResult.trains[trainID]!.runs.count == 2)
    var replacement = document
    replacement.paths.removeLast()
    session.replaceDocument(replacement)
    #expect(session.documentID != oldDocumentID)
    #expect(session.bindingResult.trains[trainID]!.runs.count == 1)
    #expect(!session.isDirty && !session.canUndo && !session.canRedo)
}

@Test @MainActor func s4DirectDocumentWriteInvalidatesBindingCacheAndDirtyIdentity() {
    let session = DocumentSession(document: s4OwnershipDocument())
    let trainID = session.document.trains[0].id
    #expect(session.bindingResult.trains[trainID]!.runs.count == 2)
    let generation = session.generation
    session.document.paths.removeLast()
    #expect(session.generation == generation + 1 && session.isDirty)
    #expect(session.bindingResult.trains[trainID]!.runs.count == 1)
}

@Test @MainActor func s4ReadingBindingNeverCreatesTransactionOrDirtyState() throws {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    try s4Unchanged(workspace) {
        for _ in 0..<3 { #expect(workspace.bindingResult.trains.count == 2) }
    }
    #expect(!workspace.session.canUndo && !workspace.session.isDirty)
}

@Test @MainActor func s4RelationshipEditingPreservesInvalidRawUnknownMidnightAndTerminals() throws {
    var document = s4OwnershipDocument()
    document.trains[0].stops[0].arrivalTime = .imported("非法时刻")
    document.trains[0].stops[0].departureTime = .imported(nil)
    document.trains[0].stops[1].arrivalTime = .imported("00:00:00")
    document.trains[0].stops[1].departureTime = .imported(NSNull())
    let originalStops = document.trains[0].stops
    let workspace = DiagramWorkspace(document: document), trainID = document.trains[0].id
    workspace.toggleTrain(id: trainID, inPathAt: 0)
    workspace.updateTrainPresentation(id: trainID, number: "G301")
    #expect(workspace.document.trains[0].stops == originalStops)
    #expect(workspace.document.trains[0].origin.isEmpty && workspace.document.trains[0].destination.isEmpty)
    let output = try QETRCFileEncoder.encode(workspace.document)
    let root = try JSONSerialization.jsonObject(with: output) as! [String: Any]
    let rows = ((root["trains"] as! [[String: Any]])[0]["timetable"] as! [[String: Any]])
    #expect(rows[0]["ddsj"] as? String == "非法时刻")
    #expect(rows[0]["cfsj"] == nil)
    #expect(rows[1]["ddsj"] as? String == "00:00:00")
    #expect(rows[1]["cfsj"] is NSNull)
    workspace.undo(); workspace.undo()
    #expect(workspace.document.trains[0].stops == originalStops)
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1"])
}

@Test func s4EncoderRefusesDanglingResolvedTrainIdentity() {
    var document = s4OwnershipDocument()
    document.paths[0].trainReferences = [.resolved(trainID: UUID(), originalName: "G1")]
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(document) }
}

@Test func s4EncoderRefusesStickyMissingReferenceThatWouldReconnectOnReopen() {
    var document = s4OwnershipDocument()
    document.paths[0].trainReferences = [.unresolved(name: "G1", reason: .missing)]
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(document) }
}

@Test func s4EncoderRefusesStickyAmbiguityMadeUniqueBeforeSave() {
    var document = s4OwnershipDocument()
    document.paths[0].trainReferences = [.unresolved(name: "G1", reason: .ambiguous)]
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(document) }
}

@Test @MainActor func s4SessionFreezesMissingWireReferenceBeforeNewTrainAppears() {
    var document = s4OwnershipDocument()
    document.paths[0].trainNumbers = ["新建列车"]
    let workspace = DiagramWorkspace(document: document)
    workspace.addTrain()
    let train = workspace.document.trains.last!
    #expect(workspace.document.paths[0].resolvedTrainIDs(in: workspace.document.trains).isEmpty)
    #expect(workspace.bindingResult.trains[train.id]?.mode == .ambiguous)
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(workspace.document) }
}

@Test func s4EncoderRefusesResolvedIdentityWithAmbiguousWireName() {
    var document = s4OwnershipDocument()
    document.resolvePathReferences()
    document.trains[1].number = "G1"
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(document) }
}

@Test @MainActor func s4ExplicitAssignmentCancellationRestoresMemberPositionOnUndo() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let trainID = workspace.document.trains[1].id
    workspace.toggleTrain(id: trainID, inPathAt: 0)
    #expect(workspace.document.paths[0].trainNumbers == ["G1"])
    workspace.undo()
    #expect(workspace.document.paths[0].trainNumbers == ["G2", "G1"])
    workspace.redo()
    #expect(workspace.document.paths[0].trainNumbers == ["G1"])
}

@Test @MainActor func s4RuntimePathAssignmentOrderFollowsUserActionAndUndoRedo() throws {
    var document = s4OwnershipDocument()
    for index in document.paths.indices { document.paths[index].trainNumbers = [] }
    let workspace = DiagramWorkspace(document: document)
    let id = document.trains[0].id
    workspace.toggleTrain(id: id, inPathAt: 1)
    workspace.toggleTrain(id: id, inPathAt: 0)
    let expected = [document.paths[1].id, document.paths[0].id]
    #expect(workspace.bindingResult.trains[id]?.runs.compactMap(\.pathID) == expected)
    workspace.undo()
    #expect(workspace.bindingResult.trains[id]?.runs.compactMap(\.pathID) == [document.paths[1].id])
    workspace.redo()
    #expect(workspace.bindingResult.trains[id]?.runs.compactMap(\.pathID) == expected)
    // Qt's wire format stores path-member lists, not each train's independent
    // runtime path sequence. Reload reconstructs it in file path order.
    let reopened = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document), fallbackName: "reopened")
    #expect(TrainRailwayBinding.bind(document: reopened).trains[reopened.trains[0].id]?.runs.compactMap(\.pathID) == reopened.paths.map(\.id))
}

@Test @MainActor func s4CopyRetainsSourceRuntimePathSequence() {
    var document = s4OwnershipDocument()
    for index in document.paths.indices { document.paths[index].trainNumbers = [] }
    let workspace = DiagramWorkspace(document: document)
    let id = document.trains[0].id
    workspace.toggleTrain(id: id, inPathAt: 1)
    workspace.toggleTrain(id: id, inPathAt: 0)
    workspace.selectedTrainID = id
    workspace.duplicateSelectedTrain(offset: 0)
    let copy = workspace.document.trains.last!
    #expect(workspace.bindingResult.trains[copy.id]?.runs.compactMap(\.pathID) == [document.paths[1].id, document.paths[0].id])
}

@Test @MainActor func s4ReassignmentAppendsWithoutCanonicalizingRenameOrSave() throws {
    var document = s4OwnershipDocument()
    for index in document.paths.indices { document.paths[index].trainNumbers = [] }
    let workspace = DiagramWorkspace(document: document), id = document.trains[0].id
    workspace.toggleTrain(id: id, inPathAt: 1)
    workspace.toggleTrain(id: id, inPathAt: 0)
    workspace.updateTrainPresentation(id: id, number: "renamed")
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == [document.paths[1].id, document.paths[0].id])
    _ = try QETRCFileEncoder.encode(workspace.document)
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == [document.paths[1].id, document.paths[0].id])
    workspace.toggleTrain(id: id, inPathAt: 1)
    workspace.toggleTrain(id: id, inPathAt: 1)
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == document.paths.map(\.id))
    workspace.undo()
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == [document.paths[0].id])
    workspace.undo()
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == [document.paths[1].id, document.paths[0].id])
}

@Test @MainActor func s4DuplicatingPathAppendsUniquePerTrainOrder() {
    let workspace = DiagramWorkspace(document: s4OwnershipDocument())
    let original = workspace.document.paths.map(\.id), id = workspace.document.trains[0].id
    workspace.duplicatePath(at: 0)
    let copy = workspace.document.paths[1].id
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == original + [copy])
    let ranks = workspace.document.paths.flatMap(\.trainReferences).filter { $0.resolvedID(in: workspace.document.trains) == id }.compactMap(\.pathOrder)
    #expect(Set(ranks).count == ranks.count)
    workspace.undo()
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == original)
    workspace.redo()
    #expect(workspace.bindingResult.trains[id]?.assignedPathIDs == original + [copy])
}

@Test @MainActor func s4CopyPreservesRepeatedMembershipOccurrencesAndTheirOrder() {
    var document = s4OwnershipDocument()
    document.paths[0].trainNumbers = ["G1", "G1"]
    document.paths[1].trainNumbers = []
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = document.trains[0].id
    workspace.duplicateSelectedTrain(offset: 0)
    let copy = workspace.document.trains.last!
    #expect(workspace.document.paths[0].trainNumbers == ["G1", "G1", copy.number, copy.number])
    #expect(workspace.bindingResult.trains[copy.id]?.assignedPathIDs == [document.paths[0].id, document.paths[0].id])
}

@Test @MainActor func s4PathAssignmentOrderOverflowRefusesWithoutHistory() {
    var document = s4OwnershipDocument()
    let id = document.trains[0].id
    document.paths[0].trainReferences = [.resolved(trainID: id, originalName: "G1", pathOrder: Int.max)]
    document.paths[1].trainReferences = []
    let workspace = DiagramWorkspace(document: document)
    let revision = workspace.session.revision
    workspace.toggleTrain(id: id, inPathAt: 1)
    #expect(workspace.session.revision == revision && !workspace.session.canUndo)
    #expect(workspace.document.paths[1].trainReferences.isEmpty)
}
