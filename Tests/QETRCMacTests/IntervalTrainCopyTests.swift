import Foundation
import Testing
@testable import QETRCMac

@Test @MainActor func intervalCopiesUseOriginalEachTimeAndShareOneHistoryEntry() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let original = try #require(workspace.document.trains.first)
    let revision = workspace.session.revision
    let checkpoint = workspace.session.savedStateID
    let draft = try #require(workspace.prepareIntervalTrainCopies(targets: [original.id], intervalSeconds: 300, count: 6))
    #expect(draft.rows.map(\.offsetSeconds) == [300, 600, 900, 1200, 1500, 1800])
    #expect(draft.rows.map(\.number) == (1...6).map { "\(original.number)-副本\($0)" })
    #expect(workspace.session.revision == revision)
    #expect(workspace.commitTrainCopies(draft) == 6)
    #expect(workspace.session.savedStateID == checkpoint)
    let copies = Array(workspace.document.trains.suffix(6))
    let origin = try #require(original.stops.first?.arrivalTime.seconds)
    #expect(copies.map { $0.stops[0].arrivalTime.seconds } == draft.rows.map { origin + $0.offsetSeconds })
    #expect(Set(copies.map(\.id)).count == 6 && !copies.contains { $0.id == original.id })
    #expect(workspace.document.trains.first?.stops == original.stops)
    workspace.undo()
    #expect(workspace.document.trains.count == 2 && !workspace.session.isDirty)
    workspace.redo()
    #expect(Array(workspace.document.trains.suffix(6)).map(\.id) == copies.map(\.id))

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("copies.pyetgr")
    workspace.sourceURL = url
    workspace.save()
    let reopened = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "")
    #expect(Array(reopened.trains.suffix(6)).map(\.number) == copies.map(\.number))
    #expect(Array(reopened.trains.suffix(6)).map(\.stops) == copies.map(\.stops))
}

@Test @MainActor func intervalCopiesUseOnlyExplicitTargetsAndPreserveSeconds() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let ids = Set(workspace.document.trains.map(\.id))
    var draft = try #require(workspace.prepareIntervalTrainCopies(targets: ids, intervalSeconds: -30, count: 2))
    #expect(draft.rows.map(\.offsetSeconds) == [-30, -60, -30, -60])
    #expect(Set(draft.rows.map(\.sourceID)) == ids)
    draft.rows[1].number = draft.rows[0].number
    let revision = workspace.session.revision
    #expect(workspace.commitTrainCopies(draft) == 0 && workspace.session.revision == revision)
    draft.rows[1].number = "调整后的副本"
    #expect(workspace.commitTrainCopies(draft) == 4)
    #expect(workspace.document.trains[2].stops[0].arrivalTime.seconds == 26_970)
    #expect(workspace.document.trains[3].stops[0].arrivalTime.seconds == 26_940)
    #expect(workspace.document.trains[3].number == "调整后的副本")
    #expect(workspace.prepareIntervalTrainCopies(targets: [], intervalSeconds: 30, count: 1) == nil)
    #expect(workspace.commitTrainCopies(draft) == 0)
}

@Test @MainActor func intervalCopiesRespectHardDayLimitAndPreserveExpandedClocks() throws {
    var document = DiagramDocument.preview
    document.options.periodHours = 48
    func clock(_ seconds: Int64) throws -> RecordedTrainTime {
        RecordedTrainTime(try #require(TrainTimeValue(secondsSinceStart: seconds)))
    }
    document.trains[0].stops[0].arrivalTime = try clock(85_800)
    document.trains[0].stops[0].departureTime = try clock(85_800)
    document.trains[0].stops[1].arrivalTime = try clock(86_700)
    document.trains[0].stops[1].departureTime = try clock(86_721)
    document.trains[0].stops = Array(document.trains[0].stops.prefix(2))
    let workspace = DiagramWorkspace(document: document)
    let targets: Set<Train.ID> = [document.trains[0].id]
    #expect(workspace.maximumTrainCopyCount(targets: targets, intervalSeconds: 3600) == 23)
    let hours = try #require(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 3600, count: 23))
    #expect(hours.rows.last?.offsetSeconds == 82_800)
    #expect(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 3600, count: 24) == nil)
    #expect(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: -86_400, count: 1) == nil)
    let lastSecond = try #require(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 86_399, count: 1))
    #expect(lastSecond.rows.first?.offsetSeconds == 86_399)
    #expect(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 3600, count: 25) == nil)
    #expect(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: .min, count: 1) == nil)
    #expect(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 0, count: 2) == nil)
    let night = try #require(workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 300, count: 2))
    #expect(workspace.commitTrainCopies(night) == 2)
    let copies = workspace.document.trains.suffix(2)
    #expect(copies.map { $0.stops[0].arrivalTime.seconds } == [86_100, 86_400])
    #expect(copies.map { $0.stops[1].departureTime.seconds } == [87_021, 87_321])

    document.options.periodHours = 24
    document.trains[0].stops[1].arrivalTime = try clock(300)
    document.trains[0].stops[1].departureTime = try clock(321)
    let daily = DiagramWorkspace(document: document)
    let revision = daily.session.revision
    #expect(daily.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 300, count: 1) != nil)
    #expect(daily.prepareIntervalTrainCopies(targets: targets, intervalSeconds: 300, count: 2) == nil)
    #expect(daily.status.contains("+00:10:00"))
    #expect(daily.session.revision == revision && !daily.session.canUndo)
}

@Test @MainActor func intervalCopiesAtPreviewLimitBuildAndCommitOnce() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let id = try #require(workspace.document.trains.first?.id)
    let limit = workspace.maximumTrainCopyCount(targets: [id], intervalSeconds: 1)
    #expect(limit == 1440)
    #expect(workspace.prepareIntervalTrainCopies(targets: [id], intervalSeconds: 1, count: limit + 1) == nil)
    let clock = ContinuousClock()
    let start = clock.now
    let draft = try #require(workspace.prepareIntervalTrainCopies(targets: [id], intervalSeconds: 1, count: limit))
    let preview = clock.now
    #expect(workspace.commitTrainCopies(draft) == limit)
    print("interval-copy cap=\(limit) preview=\(start.duration(to: preview)) commit=\(preview.duration(to: clock.now))")
    workspace.undo()
    #expect(workspace.document.trains.count == 2)
}
