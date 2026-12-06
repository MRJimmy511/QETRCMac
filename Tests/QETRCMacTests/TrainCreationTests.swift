import Foundation
import Testing
@testable import QETRCMac

private func recordedStop(_ station: String, _ arrival: String?, _ departure: String?) -> TimetableStop {
    .init(station: station, arrivalTime: .imported(arrival), departureTime: .imported(departure),
          business: true, track: "2", note: "原始备注")
}

@Test func templateAnchorsCoverEverySavedClockAndQtPassThrough() throws {
    let stops = [
        recordedStop("A", nil, "23:45:00"),
        recordedStop("B", "23:55:00", "23:55:17"),
        recordedStop("C", "00:05:00", "00:05:00"),
        recordedStop("D", "?", "00:18:13"),
        recordedStop("E", "00:30:00", nil)
    ]
    let anchors = try TrainCopyTiming.anchors(stops, periodHours: 24)
    #expect(anchors.filter { $0.id.kind == .arrival }.map(\.station) == ["B", "C", "E"])
    #expect(anchors.filter { $0.id.kind == .departure }.map(\.station) == ["A", "B", "C", "D"])
    #expect(anchors.filter { $0.id.kind == .pass }.map(\.station) == ["C"])
    #expect(anchors.filter { $0.station == "B" }.map(\.seconds) == [86_100, 86_117])
    #expect(anchors.first { $0.id.kind == .pass }?.seconds == 86_700)
    #expect(TrainTimeCalculations.display(anchors.first { $0.id.kind == .pass }!.seconds) == "24:05:00")
}

@Test func templateCopyPreservesMultipleMidnightsAndMissingFields() throws {
    let source = [
        recordedStop("A", nil, "23:45:00"),
        recordedStop("B", "23:59:59", "00:00:04"),
        recordedStop("C", "12:00:00", "12:00:03"),
        recordedStop("D", "23:59:45", "00:05:00"),
        recordedStop("E", "bad", "01:00:00")
    ]
    let moved = try TrainCopyTiming.shift(source, by: 1, periodHours: 24)
    let before = try TrainCopyTiming.timeline(source, periodHours: 24)
    let after = try TrainCopyTiming.timeline(moved, periodHours: 24)
    #expect(after.map(\.arrival) == before.map { $0.arrival.map { $0 + 1 } })
    #expect(after.map(\.departure) == before.map { $0.departure.map { $0 + 1 } })
    #expect(moved[1].arrivalTime.displayText == "00:00:00")
    #expect(after[1].arrival == 86_400 && after[3].departure == 173_101)
    #expect(moved[0].arrivalTime == source[0].arrivalTime)
    #expect(moved[4].arrivalTime == source[4].arrivalTime)
    #expect(moved.map(\.track) == source.map(\.track))
}

@Test func templateCopyRejectsUnrepresentableFirstDayAndKeepsExplicit48HourClock() throws {
    let source = [recordedStop("A", "23:55:00", "23:55:00"), recordedStop("B", "23:58:00", "23:59:00")]
    #expect(throws: TrainCopyTiming.Failure.self) { try TrainCopyTiming.shift(source, by: 600, periodHours: 24) }
    #expect(throws: TrainCopyTiming.Failure.self) { try TrainCopyTiming.shift(source, by: 1, periodHours: 0) }
    let result = try TrainCopyTiming.shift(source, by: 600, periodHours: 48)
    #expect(result[0].arrivalTime.displayText == "24:05:00")
    #expect(try TrainCopyTiming.shift(result, by: -600, periodHours: 48) == source)
    #expect(throws: TrainCopyTiming.Failure.self) {
        try TrainCopyTiming.shift([recordedStop("A", "25:00:00", "25:00:00")], by: -5, periodHours: 24)
    }
}

@Test @MainActor func sidebarCreatesIndependentBlankTrain() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let originals = workspace.document.trains
    let revision = workspace.session.revision
    #expect(!workspace.createBlankTrain(number: originals[0].number, category: "地铁", origin: "甲", destination: "乙"))
    #expect(workspace.session.revision == revision)
    #expect(workspace.createBlankTrain(number: "M101", category: "地铁", origin: "甲", destination: "乙"))
    let train = try #require(workspace.selectedTrain)
    #expect(train.number == "M101" && train.category == "地铁" && train.origin == "甲" && train.destination == "乙")
    #expect(train.stops.isEmpty && train.tags.isEmpty)
    #expect(!originals.map(\.id).contains(train.id))
    #expect(workspace.document.orderedPathAssignments(for: train.id).isEmpty)
    workspace.undo()
    #expect(workspace.document.trains.map(\.id) == originals.map(\.id))
    workspace.redo()
    #expect(workspace.document.trains.last?.id == train.id)
}

@Test @MainActor func anchoredTemplateSharesCopyAndPreservesRoundTrip() throws {
    var document = DiagramDocument.preview
    let sourceStops = [
        recordedStop("重庆西", "23:44:59", "23:45:00"),
        recordedStop("璧山", "23:55:00", "23:55:00"),
        recordedStop("成都东", "00:08:01", "00:09:00")
    ]
    document.trains[0].stops = sourceStops
    document.trains[0].tags = ["测试标签"]
    let source = document.trains[0]
    let line = document.railways[0].name
    document.paths = [.init(name: "测试径路", note: "", startStation: "重庆西",
                            segments: [.init(railwayName: line, endStation: "成都东")],
                            trainNumbers: [source.number], valid: true)]
    let workspace = DiagramWorkspace(document: document)
    let initial = workspace.session.revision
    let target = try #require(TrainTimeValue(hours: 24, minutes: 5))
    let draft = try #require(workspace.prepareAnchoredTrainCopy(
        sourceID: source.id, anchor: .init(stopIndex: 1, kind: .pass),
        target: target, number: "M102"))
    #expect(draft.offsetSeconds == 600 && workspace.session.revision == initial)
    #expect(workspace.commitTrainCopies(draft) == 1)
    let copied = try #require(workspace.selectedTrain)
    #expect(copied.id != source.id && copied.number == "M102")
    #expect(copied.tags == source.tags && copied.stops.map(\.note) == source.stops.map(\.note))
    #expect(copied.stops.map(\.business) == source.stops.map(\.business))
    #expect(workspace.document.paths[0].trainNumbers == [source.number, "M102"])
    #expect(workspace.document.trains[0].stops == sourceStops)
    let exact = try TrainCopyTiming.timeline(copied.stops, periodHours: 24)
    #expect(exact[1].arrival == 86_700)
    workspace.undo()
    #expect(workspace.document.paths[0].trainNumbers == [source.number])
    let inspector = try #require(workspace.prepareTrainCopies(targets: [source.id], offset: 10))
    #expect(inspector.offsetSeconds == draft.offsetSeconds)
    workspace.redo()
    #expect(workspace.document.trains.last?.id == copied.id)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("template.pyetgr")
    workspace.sourceURL = url
    workspace.save()
    let reopened = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "模板测试")
    let reopenedCopy = try #require(reopened.trains.first { $0.number == "M102" })
    #expect(try TrainCopyTiming.timeline(reopenedCopy.stops, periodHours: 24).map(\.arrival) == exact.map(\.arrival))
    #expect(reopened.paths[0].trainNumbers == [source.number, "M102"])

    workspace.undo()
    let comparison = try #require(workspace.prepareTrainCopies(targets: [source.id], offset: 10))
    #expect(workspace.commitTrainCopies(comparison) == 1)
    #expect(workspace.document.trains.last?.stops == copied.stops)
}

@Test(arguments: [TrainCopyTiming.Kind.arrival, .departure, .pass])
@MainActor func templateCopyUsesChosenTrainAndExactSecondAnchor(_ kind: TrainCopyTiming.Kind) throws {
    var document = DiagramDocument.preview
    let source = document.trains[1].id
    let stop = kind == .pass ? recordedStop("中间", "08:30:00", "08:30:00") : recordedStop("中间", "08:30:00", "08:30:22")
    document.trains[1].stops = [recordedStop("始发", nil, "08:10:00"), stop, recordedStop("终到", "08:50:00", nil)]
    let workspace = DiagramWorkspace(document: document)
    let target = try #require(TrainTimeValue(hours: 8, minutes: 31, seconds: 7))
    let draft = try #require(workspace.prepareAnchoredTrainCopy(
        sourceID: source, anchor: .init(stopIndex: 1, kind: kind),
        target: target, number: "M103"))
    #expect(draft.rows[0].sourceID == source)
    #expect(draft.offsetSeconds == (kind == .departure ? 45 : 67))
    #expect(workspace.commitTrainCopies(draft) == 1)
    #expect(workspace.document.trains.last?.stops[0].arrivalTime.clock == nil)
    #expect(workspace.document.trains[1].stops == document.trains[1].stops)
}

@Test @MainActor func stationOrderDropInsertsWholeTimetableRowAndRejectsStaleDrag() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let train = try #require(workspace.document.trains.first)
    workspace.updateTrainPresentation(id: train.id)
    workspace.selectedTrainID = train.id
    let first = StationOrderPosition(workspace: workspace, ownerID: train.id, list: .timetable, index: 0)
    let last = StationOrderPosition(workspace: workspace, ownerID: train.id, list: .timetable, index: train.stops.count - 1)
    let revision = workspace.session.revision
    #expect(!first.move(to: first, in: workspace) && workspace.session.revision == revision)
    #expect(first.move(to: last, in: workspace))
    #expect(workspace.selectedTrain?.stops == Array(train.stops.dropFirst()) + [train.stops[0]])
    workspace.undo()
    #expect(workspace.selectedTrain?.stops == train.stops)
    #expect(!first.move(to: last, in: workspace) && workspace.session.canRedo)
    workspace.redo()
    #expect(workspace.selectedTrain?.stops.last == train.stops.first)
}

@Test @MainActor func stationOrderDropRefusesCrossListAndPreservesRailwayRows() {
    let workspace = DiagramWorkspace(document: .preview)
    let railway = workspace.activeRailway
    let stations = railway.stations
    let source = StationOrderPosition(workspace: workspace, ownerID: railway.id, list: .railway, index: 0)
    let target = StationOrderPosition(workspace: workspace, ownerID: railway.id, list: .railway, index: 3)
    let wrong = StationOrderPosition(workspace: workspace, ownerID: railway.id, list: .timetable, index: 3)
    #expect(!source.move(to: wrong, in: workspace) && !workspace.session.canUndo)
    #expect(source.move(to: target, in: workspace))
    #expect(workspace.activeRailway.stations.map(\.name) == Array(stations[1...3].map(\.name)) + [stations[0].name] + stations.dropFirst(4).map(\.name))
    #expect(workspace.activeRailway.stations[3].kilometer == stations[0].kilometer)
    workspace.undo()
    #expect(workspace.activeRailway.stations.map(\.name) == stations.map(\.name))
}
