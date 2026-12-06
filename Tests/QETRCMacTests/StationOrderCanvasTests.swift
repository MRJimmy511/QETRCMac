import Foundation
import Testing
@testable import QETRCMac

@MainActor
private func stationOrderRenderer(_ railways: [Railway]) -> DiagramRenderer {
    DiagramRenderer(railways: railways, trains: [], paths: [], selectedTrainID: nil, scale: 1,
                    startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
}

@Test @MainActor func stationOrderCanvasKeepsMileageAndEntireRailwayVisible() throws {
    var document = DiagramDocument.preview
    document.railways[0].stations[0].tracks = ["1道"]
    document.railways[0].stations[0].freight = true
    let workspace = DiagramWorkspace(document: document)
    let original = workspace.activeRailway
    let renderer = stationOrderRenderer([original])
    let initialY = try #require(renderer.stationCoordinates[original.id])
    let second = Railway(name: "第二条线路", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 21)])

    func check(_ order: [Int]) throws {
        let railway = workspace.activeRailway
        #expect(railway.stations.map(\.name) == order.map { original.stations[$0].name })
        #expect(railway.stations.map(\.kilometer) == order.map { original.stations[$0].kilometer })
        #expect(railway.stations.map(\.tracks) == order.map { original.stations[$0].tracks })
        #expect(railway.stations.map(\.freight) == order.map { original.stations[$0].freight })
        let reordered = stationOrderRenderer([railway])
        let y = try #require(reordered.stationCoordinates[railway.id])
        #expect(y == order.map { initialY[$0] })
        #expect(reordered.chartHeight == renderer.chartHeight)
        #expect(reordered.gridYRanges == renderer.gridYRanges)
        #expect(y.compactMap { $0 }.allSatisfy { $0 >= reordered.topMargin && $0 <= reordered.chartHeight - reordered.bottomMargin })
        let multi = stationOrderRenderer([railway, second])
        #expect(multi.gridYRanges == stationOrderRenderer([original, second]).gridYRanges)
    }

    func drop(_ from: Int, _ to: Int) {
        let owner = workspace.activeRailway.id
        let source = StationOrderPosition(workspace: workspace, ownerID: owner, list: .railway, index: from)
        let target = StationOrderPosition(workspace: workspace, ownerID: owner, list: .railway, index: to)
        #expect(source.move(to: target, in: workspace))
    }

    try check([0, 1, 2, 3, 4])
    drop(0, 4)
    try check([1, 2, 3, 4, 0])
    drop(4, 0)
    try check([0, 1, 2, 3, 4])
    drop(4, 0)
    try check([4, 0, 1, 2, 3])
    drop(2, 4)
    try check([4, 0, 2, 3, 1])
    workspace.undo()
    try check([4, 0, 1, 2, 3])
    workspace.redo()
    try check([4, 0, 2, 3, 1])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("station-order.pyetgr")
    workspace.sourceURL = url
    workspace.save()
    let reopened = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "重开")
    let saved = try #require(reopened.railways.first)
    #expect(saved.stations.map(\.name) == workspace.activeRailway.stations.map(\.name))
    #expect(saved.stations.map(\.kilometer) == workspace.activeRailway.stations.map(\.kilometer))
    #expect(saved.stations.map(\.tracks) == workspace.activeRailway.stations.map(\.tracks))
    let reopenedRenderer = stationOrderRenderer([saved])
    #expect(reopenedRenderer.chartHeight == renderer.chartHeight)
    #expect(reopenedRenderer.gridYRanges == renderer.gridYRanges)
}

@Test @MainActor func stationOrderCanvasCoversDescendingAndNegativeCoordinates() throws {
    let descending = Railway(name: "逆序线", stations: [
        .init(name: "甲", kilometer: 100), .init(name: "乙", kilometer: 50), .init(name: "丙", kilometer: 0)
    ], preservedPayload: ["start_milestone": 100])
    let renderer = stationOrderRenderer([descending])
    let y = try #require(renderer.stationCoordinates[descending.id]).compactMap { $0 }
    #expect(y == [renderer.topMargin + 400, renderer.topMargin + 200, renderer.topMargin])
    #expect(renderer.gridYRanges == [renderer.topMargin...(renderer.topMargin + 400)])
    #expect(renderer.chartHeight == renderer.topMargin + 400 + renderer.bottomMargin)
}

@Test @MainActor func stationOrderDropUsesTheDisplayedInsertionEdge() {
    let workspace = DiagramWorkspace(document: .preview)
    let railway = workspace.activeRailway.id
    func row(_ index: Int) -> StationOrderPosition {
        .init(workspace: workspace, ownerID: railway, list: .railway, index: index)
    }
    #expect(row(0).insertionIndex(relativeTo: row(4), after: true) == 4)
    #expect(row(4).insertionIndex(relativeTo: row(0), after: false) == 0)
    #expect(row(1).insertionIndex(relativeTo: row(4), after: false) == 3)
    #expect(row(3).insertionIndex(relativeTo: row(0), after: true) == 1)
    #expect(row(0).insertionIndex(relativeTo: row(1), after: false) == nil)
    #expect(row(1).insertionIndex(relativeTo: row(0), after: true) == nil)
}

@Test func stationOrderAutoscrollOnlyMovesAtListEdges() {
    let viewport: ClosedRange<CGFloat> = 100...500
    #expect(StationOrderAutoscroll.step(pointer: 105, within: viewport) < 0)
    #expect(StationOrderAutoscroll.step(pointer: 495, within: viewport) > 0)
    #expect(StationOrderAutoscroll.step(pointer: 250, within: viewport) == 0)
    #expect(StationOrderAutoscroll.step(pointer: 501, within: viewport) == 0)
}
