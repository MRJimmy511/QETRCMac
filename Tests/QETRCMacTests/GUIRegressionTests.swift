import SwiftUI
import Testing
@testable import QETRCMac

@Test @MainActor func inspectorRowsSurviveSelectedTrainUndoAndReplacement() throws {
    let workspace = DiagramWorkspace(document: .preview)
    workspace.addTrain()
    let train = try #require(workspace.selectedTrain)
    let rows = InspectorTimetableSnapshot(train: train).rows
    // SwiftUI may evaluate the old ForEach content after the source changed.
    let delayedRead = { rows.map { ($0.stop.station, $0.canMoveDown) } }
    workspace.undo()
    #expect(!workspace.document.trains.contains(where: { $0.id == train.id }))
    #expect(delayedRead().map(\.0) == train.stops.map(\.station))
    #expect(delayedRead().last?.1 == false)
    workspace.redo()
    #expect(workspace.document.trains.contains(where: { $0.id == train.id }))
    let oldDocumentID = workspace.session.documentID
    workspace.newDiagram()
    #expect(workspace.session.documentID != oldDocumentID)
    #expect(delayedRead().count == train.stops.count)
    let revision = workspace.session.revision
    // A late editor event must not recreate the removed train.
    if let row = rows.first { workspace.updateStop(in: train.id, at: row.index, to: row.stop) }
    #expect(workspace.session.revision == revision)
}

@Test @MainActor func inspectorRowsKeepStopValuesAfterTimetableShrinks() {
    var train = DiagramDocument.preview.trains[0]
    let rows = InspectorTimetableSnapshot(train: train).rows
    train.stops.removeAll()
    #expect(!rows.isEmpty)
    #expect(rows.map(\.index) == Array(rows.indices))
    #expect(rows.first?.canMoveUp == false)
    #expect(rows.last?.canMoveDown == false)
    #expect(InspectorTimetableSnapshot(train: train).rows.isEmpty)
}

@Test @MainActor func routingLinksAcceptDuplicateDefaultTrainNames() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let first = Train(number: "新建列车", category: "客运", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let duplicate = Train(number: first.number, category: first.category, origin: first.origin, destination: first.destination,
                          color: first.color, stops: first.stops)
    let following = Train(number: "G2", category: "客运", origin: "乙", destination: "甲", color: .red,
                          stops: [.init(station: "乙", arrival: 530, departure: 530), .init(station: "甲", arrival: 560, departure: 560)])
    let routing = TrainRouting(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: first.number, link: true, virtual: false), .init(trainNumber: following.number, link: true, virtual: false)])
    func renderer(_ trains: [Train], routings: [TrainRouting]) -> DiagramRenderer {
        DiagramRenderer(railways: [railway], trains: trains, paths: [], routings: routings, selectedTrainID: nil, scale: 1,
                        startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    }
    let normal = renderer([first, following], routings: [routing]).routingLinks()
    let repeated = renderer([first, duplicate, following], routings: [routing])
    #expect(repeated.routingLinks() == normal)
    #expect(repeated.isTrainDisplayed(first) && repeated.isTrainDisplayed(duplicate))
    #expect(renderer([first, duplicate], routings: []).routingLinks().isEmpty)
    #expect(renderer([duplicate, first, following], routings: [routing]).routingLinks().first?.fromTrainID == duplicate.id)
}
