import Foundation
import Testing
import SwiftUI
@testable import QETRCMac

private func s4AuditDocument() -> DiagramDocument {
    let rail = Railway(name: "R", stations: ["甲", "乙", "丙"].enumerated().map { .init(name: $0.element, kilometer: Double($0.offset * 10)) })
    let train = Train(number: "T", category: "客车", origin: "", destination: "", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "丙", arrival: 500, departure: 500)])
    let segments = [TrainPathSegment(railwayName: "R", endStation: "乙", mileage: 10, preservedPayload: ["custom": "first"]),
                    TrainPathSegment(railwayName: "R", endStation: "丙", mileage: 10, preservedPayload: ["custom": "second"])]
    let path = TrainPath(name: "P", note: "", startStation: "甲", segments: segments, trainNumbers: ["T"], valid: true)
    return .init(title: "S4 审计回归", railways: [rail], pages: [.init(name: "页", railwayNames: ["R"])], trains: [train], paths: [path])
}

private func s4AuditSegments(_ document: DiagramDocument, path: Int = 0) throws -> [[String: Any]] {
    let root = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document)) as? [String: Any])
    let paths = try #require(root["paths"] as? [[String: Any]])
    return try #require(paths[path]["segments"] as? [[String: Any]])
}

@Test @MainActor func s4AuditSegmentPayloadFollowsRemovalAndUndo() throws {
    let workspace = DiagramWorkspace(document: s4AuditDocument())
    workspace.removePathSegment(pathIndex: 0, segmentIndex: 0)
    #expect(try s4AuditSegments(workspace.document).first?["custom"] as? String == "second")
    workspace.undo()
    #expect(try s4AuditSegments(workspace.document).map { $0["custom"] as? String } == ["first", "second"])
    workspace.redo()
    #expect(try s4AuditSegments(workspace.document).first?["custom"] as? String == "second")
}

@Test @MainActor func s4AuditSegmentPayloadFollowsReversalAndCopy() throws {
    let workspace = DiagramWorkspace(document: s4AuditDocument())
    #expect(workspace.addReversePath(for: 0))
    #expect(try s4AuditSegments(workspace.document, path: 1).map { $0["custom"] as? String } == ["second", "first"])
    workspace.duplicatePath(at: 0)
    #expect(try s4AuditSegments(workspace.document, path: 1).map { $0["custom"] as? String } == ["first", "second"])
}

@Test @MainActor func s4AuditAmbiguousRailwayRenamePreservesRevisionAndRawReference() {
    var document = s4AuditDocument()
    document.railways.append(.init(name: "R", stations: document.railways[0].stations))
    let workspace = DiagramWorkspace(document: document)
    let revision = workspace.session.revision
    workspace.renameActiveRailway(to: "R2")
    #expect(workspace.session.revision == revision)
    #expect(workspace.document.railways.map(\.name) == ["R", "R"])
    #expect(workspace.document.paths[0].segments.map(\.railwayName) == ["R", "R"])
}

@Test @MainActor func s4AuditLocalInterpolationCannotBypassInvalidExplicitBinding() {
    var document = s4AuditDocument()
    document.paths[0].segments[0].railwayName = "不存在"
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = document.trains[0].id
    let revision = workspace.session.revision
    workspace.interpolateSelectedTrain()
    #expect(workspace.document.trains[0].stops == document.trains[0].stops)
    #expect(workspace.session.revision == revision)
    #expect(!workspace.session.canUndo)
}

@Test func s4AuditSidebarUsesWholeDocumentBindingOnPartialRailwayPage() throws {
    var document = s4AuditDocument()
    let second = Railway(name: "S", stations: [.init(name: "乙", kilometer: 0), .init(name: "丙", kilometer: 10)])
    document.railways.append(second)
    document.trains[0].stops.insert(.init(station: "乙", arrival: 490, departure: 490), at: 1)
    document.paths[0].segments[1].railwayName = "S"
    let graph = TrainRailwayBinding.bind(document: document)
    let renderer = DiagramRenderer(railways: [second], trains: document.trains, paths: document.paths,
        selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, bindings: graph)
    #expect(renderer.resolvedLineSegments(for: document.trains[0]).count == 1)
    #expect(try #require(renderer.intervalBarRows().first).passenger == 1)
}

@Test func s4AuditUpMileageNeverMixesCounterAndOrdinaryCoordinates() throws {
    let rail = Railway(name: "R", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10, counter: 110)])
    let train = Train(number: "T", category: "客车", origin: "乙", destination: "甲", color: .blue,
                      stops: [.init(station: "乙", arrival: 480, departure: 480), .init(station: "甲", arrival: 500, departure: 500)])
    #expect(try #require(TrainMetrics.intervals(for: train, railways: [rail]).first).distance == 10)
}

@Test func s4AuditDuplicateRailwayNamesKeepSeparateGeometryAndCounts() {
    var document = s4AuditDocument()
    document.paths = []
    document.railways.append(.init(name: "R", stations: document.railways[0].stations))
    let graph = TrainRailwayBinding.bind(document: document)
    let renderer = DiagramRenderer(railways: document.railways, trains: document.trains, paths: [], selectedTrainID: nil,
        scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, bindings: graph)
    let ranges = renderer.gridYRanges
    #expect(ranges.count == 2)
    #expect(ranges[0].upperBound < ranges[1].lowerBound)
    #expect(renderer.resolvedLineSegments(for: document.trains[0]).count == 2)
    #expect(Set(renderer.intervalBarRows().map(\.railwayID)).count == 2)
}

@Test @MainActor func s4AuditUnrepresentableReferenceSaveFailurePreservesFileAndCheckpoint() throws {
    var document = s4AuditDocument()
    document.paths[0].trainReferences = [.unresolved(name: "T", reason: .missing)]
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("protected.pyetgr")
    let original = Data("original file is intact".utf8)
    try original.write(to: url)
    let session = DocumentSession(document: document, fileRegistry: OpenDocumentRegistry())
    let revision = session.revision, saved = session.savedStateID
    var failed = false
    session.saveService.save(to: url) { result in if case .failure = result { failed = true } }
    #expect(failed)
    #expect(try Data(contentsOf: url) == original)
    #expect(session.revision == revision && session.savedStateID == saved)
    #expect(!session.canUndo && !session.canRedo)
    #expect(session.sourceURL == nil)
}

@Test @MainActor func s4AuditRailwayIdentitySurvivesLegacyRenameAndNewSameNamedRailway() throws {
    var document = s4AuditDocument()
    document.paths[0].segments = [.init(railwayName: "R", endStation: "丙")]
    let workspace = DiagramWorkspace(document: document)
    let railwayID = workspace.document.railways[0].id
    workspace.document.railways[0].name = "renamed"
    workspace.document.railways.append(.init(name: "R", stations: workspace.document.railways[0].stations))
    let runs = workspace.bindingResult.trains[workspace.document.trains[0].id]?.runs ?? []
    #expect(runs.allSatisfy { $0.railwayID == railwayID })
    #expect(!runs.isEmpty)
    let segments = try s4AuditSegments(workspace.document)
    #expect(segments.allSatisfy { $0["rail_name"] as? String == "renamed" })
    let reopened = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document), fallbackName: "reopened")
    let result = TrainRailwayBinding.bind(document: reopened)
    #expect(result.trains[reopened.trains[0].id]?.runs.allSatisfy { $0.railwayID == reopened.railways[0].id } == true)
}

@Test @MainActor func s4AuditRailwayReverseRetainsIdentityBindingAndHistory() throws {
    var document = s4AuditDocument()
    document.trains[0].stops.insert(.init(station: "乙", arrival: 490, departure: 490), at: 1)
    let workspace = DiagramWorkspace(document: document)
    let id = document.railways[0].id, trainID = document.trains[0].id
    workspace.reverseActiveRailway()
    #expect(workspace.activeRailway.id == id)
    #expect(workspace.bindingResult.trains[trainID]?.runs.allSatisfy { $0.railwayID == id && $0.direction == 1 } == true)
    #expect(workspace.bindingResult.trains[trainID]?.runs.count == 2)
    _ = try QETRCFileEncoder.encode(workspace.document)
    workspace.undo()
    #expect(workspace.activeRailway.id == id)
    #expect(workspace.bindingResult.trains[trainID]?.runs.allSatisfy { $0.direction == 0 } == true)
    workspace.redo()
    _ = try QETRCFileEncoder.encode(workspace.document)
}

@Test @MainActor func s4AuditRailwayJoinRetainsIdentityAndSaveableAssignments() throws {
    var document = s4AuditDocument()
    document.trains[0].stops.insert(.init(station: "乙", arrival: 490, departure: 490), at: 1)
    document.railways.append(.init(name: "S", stations: [.init(name: "丙", kilometer: 0), .init(name: "丁", kilometer: 10)]))
    let workspace = DiagramWorkspace(document: document)
    let id = document.railways[0].id
    #expect(workspace.joinActiveRailway(with: "S", placingSourceBefore: false, reverseCurrent: false))
    #expect(workspace.activeRailway.id == id)
    #expect(workspace.bindingResult.trains[document.trains[0].id]?.runs.count == 2)
    _ = try QETRCFileEncoder.encode(workspace.document)
    workspace.undo()
    #expect(workspace.activeRailway.stations.count == 3 && workspace.activeRailway.id == id)
    workspace.redo()
    #expect(workspace.activeRailway.stations.count == 4 && workspace.activeRailway.id == id)
}

@Test @MainActor func s4AuditRailwayDeletionPreservesInvalidDeclarationAndUndoRestoresIdentity() throws {
    var document = s4AuditDocument()
    document.railways.append(.init(name: "S", stations: []))
    let workspace = DiagramWorkspace(document: document)
    workspace.removeActiveRailway()
    #expect(workspace.document.paths[0].segments[0].railwayName == "R")
    #expect(workspace.bindingResult.trains[document.trains[0].id]?.runs.isEmpty == true)
    _ = try QETRCFileEncoder.encode(workspace.document)
    workspace.undo()
    #expect(workspace.document.railways[0].id == document.railways[0].id)
    workspace.redo()
    _ = try QETRCFileEncoder.encode(workspace.document)
    workspace.document.railways.append(document.railways[0])
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(workspace.document) }
}

@Test @MainActor func s4AuditNewPathSegmentFreezesRailwayIdentity() {
    let workspace = DiagramWorkspace(document: s4AuditDocument())
    workspace.addPathSegment(to: 0)
    let id = workspace.activeRailway.id
    guard case .resolved(let resolved, _) = workspace.document.paths[0].segments.last?.railwayReference else {
        Issue.record("New segment did not resolve its railway identity"); return
    }
    #expect(resolved == id)
    workspace.document.railways[0].name = "renamed"
    workspace.document.railways.append(.init(name: "R", stations: workspace.document.railways[0].stations))
    #expect(workspace.document.paths[0].segments.last?.railwayReference.resolvedID(in: workspace.document.railways) == id)
}

@Test @MainActor func s4AuditAmbiguousRailwayEditingRefusesWithoutHistory() {
    var document = s4AuditDocument()
    document.railways.append(.init(name: "R", stations: document.railways[0].stations))
    let workspace = DiagramWorkspace(document: document)
    let revision = workspace.session.revision
    workspace.addPathSegment(to: 0)
    workspace.reverseActiveRailway()
    workspace.duplicateActiveRailway()
    workspace.moveStation(from: 0, by: 1)
    #expect(!workspace.removeStation(at: 0))
    workspace.updatePathSegment(pathIndex: 0, segmentIndex: 0, railwayName: "R", endStation: "丙")
    #expect(workspace.session.revision == revision)
    #expect(!workspace.session.canUndo && !workspace.session.canRedo)
}

@Test @MainActor func s4AuditMissingRailwayReferenceDoesNotAttachNewSameNamedRailway() {
    var document = s4AuditDocument()
    document.paths[0].segments[0].railwayName = "missing"
    let workspace = DiagramWorkspace(document: document)
    workspace.document.railways.append(.init(name: "missing", stations: document.railways[0].stations))
    #expect(workspace.bindingResult.trains[document.trains[0].id]?.runs.isEmpty == true)
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(workspace.document) }
}

@Test @MainActor func s4AuditAmbiguousRailwayReferenceRemainsUnresolvedAfterDeletion() {
    var document = s4AuditDocument()
    document.railways.append(.init(name: "R", stations: document.railways[0].stations))
    let workspace = DiagramWorkspace(document: document)
    workspace.document.railways.removeLast()
    #expect(workspace.bindingResult.trains[document.trains[0].id]?.runs.isEmpty == true)
    #expect(throws: BindingWriteError.self) { try QETRCFileEncoder.encode(workspace.document) }
}
