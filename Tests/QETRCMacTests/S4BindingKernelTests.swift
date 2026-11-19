import Foundation
import Testing
import SwiftUI
@testable import QETRCMac

private func s4Train(_ names: [String], number: String = "G1") -> Train {
    Train(number: number, category: "高速", origin: "", destination: "", color: .blue,
          stops: names.enumerated().map { .init(station: $0.element, arrival: 480 + $0.offset * 10, departure: 480 + $0.offset * 10) })
}

@Test func s4AutomaticBindingKeepsBothRailwaysWithSharedStationNames() {
    let a = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let b = Railway(name: "乙线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20)])
    let train = s4Train(["甲", "乙"])
    let document = DiagramDocument(title: "测试", railways: [a, b], pages: [], trains: [train])
    let result = TrainRailwayBinding.bind(document: document)
    #expect(Set(result.trains[train.id]!.runs.map(\.railwayID)) == Set([a.id, b.id]))
    #expect(result.trains[train.id]!.runs.allSatisfy { $0.stops.map(\.timetableIndex) == [0, 1] })
}

@Test func s4AllExplicitPathsParticipateInBinding() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    let train = s4Train(["甲", "乙", "丙"])
    let first = TrainPath(name: "前", note: "", startStation: "甲", segments: [.init(railwayName: "线", endStation: "乙")], trainNumbers: ["G1"], valid: true)
    let second = TrainPath(name: "后", note: "", startStation: "乙", segments: [.init(railwayName: "线", endStation: "丙")], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train], paths: [first, second])
    let result = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(result.mode == .explicit)
    #expect(result.runs.map(\.pathID) == [first.id, second.id])
}

@Test func s4InvalidExplicitPathNeverFallsBackToAutomatic() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4Train(["甲", "乙"])
    let path = TrainPath(name: "坏径路", note: "", startStation: "甲", segments: [.init(railwayName: "不存在", endStation: "乙")], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train], paths: [path])
    let result = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(result.mode == .explicit)
    #expect(result.runs.isEmpty)
    #expect(!result.diagnostics.isEmpty)
}

@Test func s4GeneralStationNamesUseExactThenBareRailwayName() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4Train(["甲::客场", "乙::客场"])
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train])
    let run = TrainRailwayBinding.bind(document: document).trains[train.id]!.runs.first
    #expect(run?.stops.map(\.stationIndex) == [0, 1])
}

@Test func s4SingleStationPathSegmentRetainsDiagnosticTopology() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    let train = s4Train(["乙", "丙"])
    let path = TrainPath(name: "两段", note: "", startStation: "甲", segments: [.init(railwayName: "线", endStation: "乙"), .init(railwayName: "线", endStation: "丙")], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train], paths: [path])
    let result = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(result.segments.count == 2)
    #expect(result.segments[0].stops.map(\.timetableIndex) == [0])
    #expect(result.runs.first?.stops.map(\.timetableIndex) == [0, 1])
}

@Test func s4AmbiguousTrainNamesRefusePathResolutionWithoutDroppingTrains() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let trains = [s4Train(["甲", "乙"]), s4Train(["甲", "乙"])]
    let path = TrainPath(name: "径路", note: "", startStation: "甲", segments: [.init(railwayName: "线", endStation: "乙")], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: trains, paths: [path])
    let result = TrainRailwayBinding.bind(document: document)
    #expect(result.trains.count == 2)
    #expect(trains.allSatisfy { result.trains[$0.id]?.mode == .ambiguous && result.trains[$0.id]?.runs.isEmpty == true })
}

@Test func s4AutomaticBindingTurnbackSharesRecordAndSuppressesLabels() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    let train = s4Train(["甲", "乙", "丙", "乙"])
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train])
    let runs = TrainRailwayBinding.bind(document: document).trains[train.id]!.runs
    #expect(runs.map(\.direction) == [0, 1])
    #expect(runs.map { $0.stops.map(\.timetableIndex) } == [[0, 1, 2], [2, 3]])
    #expect(runs[0].endLabel == false && runs[1].startLabel == false)
}

@Test func s4BindingDoesNotRewriteUnknownTimesOrUndeclaredTerminals() {
    let a = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    var train = s4Train(["甲", "乙"])
    train.stops[0].arrivalTime = RecordedTrainTime(.unknown)
    let document = DiagramDocument(title: "测试", railways: [a], pages: [], trains: [train])
    #expect(TrainRailwayBinding.bind(document: document).trains[train.id]?.runs.count == 1)
    #expect(document.trains[0].origin.isEmpty && document.trains[0].destination.isEmpty)
    #expect(document.trains[0].stops[0].arrivalTime == train.stops[0].arrivalTime)
}

@Test func s4AutomaticBindingUsesDirectionalChainsForGapThreshold() {
    let railway = Railway(name: "分向线", stations: [
        .init(name: "甲", kilometer: 0),
        .init(name: "仅上行", kilometer: 5, direction: 2),
        .init(name: "乙", kilometer: 10)])
    let train = s4Train(["甲", "乙"])
    var document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    document.options.maxPassedStations = 0
    let runs = TrainRailwayBinding.bind(document: document).trains[train.id]!.runs
    #expect(runs.count == 1)
    #expect(runs[0].stops.map(\.stationIndex) == [0, 2])
}

@Test func s4AutomaticBindingWithdrawsRepeatedFirstRecord() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4Train(["甲", "甲", "乙"])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    let bound = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(bound.runs.first?.stops.map(\.timetableIndex) == [1, 2])
    #expect(bound.diagnostics.contains { $0.code == .withdrawFirstBinding })
}

@Test func s4InvalidPersistedPathFlagAndDirectionAreRecomputedLikeQt() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4Train(["乙", "甲"])
    let path = TrainPath(name: "反向", note: "", startStation: "乙", segments: [.init(railwayName: "线", endStation: "甲", direction: 0, mileage: 999)], trainNumbers: ["G1"], valid: false)
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train], paths: [path])
    let bound = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(bound.mode == .explicit && bound.runs.first?.direction == 1)
    #expect(bound.segments.first?.mileage == 10)
    #expect(document.paths[0].segments[0].direction == 0)
    #expect(document.paths[0].segments[0].mileage == 999)
}

@Test func s4NegativeAutoThresholdPreservesExplicitPathAndEmptyDeclaration() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4Train(["甲", "乙"])
    var document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    document.options.maxPassedStations = -1
    #expect(TrainRailwayBinding.bind(document: document).trains[train.id]!.runs.isEmpty)
    document.paths = [TrainPath(name: "空", note: "", trainNumbers: ["G1"], valid: true)]
    #expect(TrainRailwayBinding.bind(document: document).trains[train.id]!.mode == .explicit)
    #expect(TrainRailwayBinding.bind(document: document).trains[train.id]!.runs.isEmpty)
    document.paths[0].startStation = "甲"
    document.paths[0].segments = [.init(railwayName: "线", endStation: "乙")]
    #expect(TrainRailwayBinding.bind(document: document).trains[train.id]!.runs.count == 1)
}

@Test func s4FieldMatchingIsDirectionalAndExactNameTakesPriority() {
    let railway = Railway(name: "站场", stations: [.init(name: "甲::客场", kilometer: 0), .init(name: "甲", kilometer: 1), .init(name: "乙", kilometer: 10)])
    #expect(TrainRailwayBinding.stationIndex(named: "甲::客场", on: railway) == 0)
    #expect(TrainRailwayBinding.stationIndex(named: "甲::货场", on: railway) == 1)
    let fieldOnly = Railway(name: "站场", stations: [.init(name: "甲::客场", kilometer: 0)])
    #expect(TrainRailwayBinding.stationIndex(named: "甲", on: fieldOnly) == nil)
}

@Test func s4AmbiguousRailwayReferenceSafelyRefusesExplicitBinding() {
    let a = Railway(name: "同名线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let b = Railway(name: "同名线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20)])
    let train = s4Train(["甲", "乙"])
    let path = TrainPath(name: "径路", note: "", startStation: "甲", segments: [.init(railwayName: "同名线", endStation: "乙")], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [a, b], pages: [], trains: [train], paths: [path])
    let bound = TrainRailwayBinding.bind(document: document).trains[train.id]!
    #expect(bound.mode == .explicit && bound.runs.isEmpty)
    #expect(bound.diagnostics.contains { $0.code == .ambiguousRailway })
}
