import Foundation
import Testing
@testable import QETRCMac

private func s4ConsumerTrain(_ name: String = "T", stops: [String] = ["甲", "乙"]) -> Train {
    Train(number: name, category: "客", origin: "", destination: "", color: .blue,
          stops: stops.enumerated().map { .init(station: $0.element, arrival: 480 + $0.offset * 10, departure: 480 + $0.offset * 10) })
}

@Test func s4ConsumerFieldedStationsUseBoundCanonicalStation() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4ConsumerTrain(stops: ["甲::客场", "乙::客场"])
    #expect(DiagramAnalysis.intervalCounts(on: rail, trains: [train]).first?.total == 1)
    #expect(DiagramAnalysis.intervalPairCounts(on: rail, trains: [train], centerStation: "甲", asSource: true).last?.total == 1)
    #expect(DiagramAnalysis.stationEvents(on: rail, trains: [train], station: "甲").count == 1)
    #expect(TrainMetrics.intervals(for: train, railways: [rail]).first?.distance == 10)
}

@Test func s4ConsumerMetricDoesNotGuessAmongMultipleRailways() {
    let short = Railway(name: "短", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let long = Railway(name: "长", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 100)])
    let train = s4ConsumerTrain()
    #expect(TrainMetrics.intervals(for: train, railways: [short, long]).first?.distance == nil)
}

@Test func s4ConsumerDeletedExplicitSourceNeverFallsBack() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = s4ConsumerTrain()
    let broken = TrainPath(name: "坏", note: "", startStation: "甲", segments: [.init(railwayName: "不存在", endStation: "乙")], trainNumbers: [train.number], valid: false)
    #expect(DiagramAnalysis.intervalCounts(on: rail, trains: [train], paths: [broken]).allSatisfy { $0.total == 0 })
}

@Test func s4ConsumerUnknownTimeDoesNotBridgeBoundMetricRecords() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    var train = s4ConsumerTrain(stops: ["甲", "乙", "丙"])
    train.stops[1].arrivalTime = .imported("not-a-time")
    #expect(TrainMetrics.intervals(for: train, railways: [rail]).isEmpty)
    #expect(DiagramAnalysis.stationEvents(on: rail, trains: [train], station: "甲").isEmpty)
}

@Test func s4ConsumerSharedGraphQualifiesEventsAndConflictsByRailway() {
    let first = Railway(name: "一线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let second = Railway(name: "二线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20)])
    let a = s4ConsumerTrain("A"), b = s4ConsumerTrain("B")
    let pa = TrainPath(name: "PA", note: "", startStation: "甲", segments: [.init(railwayName: first.name, endStation: "乙")], trainNumbers: [a.number], valid: true)
    let pb = TrainPath(name: "PB", note: "", startStation: "甲", segments: [.init(railwayName: second.name, endStation: "乙")], trainNumbers: [b.number], valid: true)
    let document = DiagramDocument(title: "隔离", railways: [first, second], pages: [], trains: [a, b], paths: [pa, pb])
    let graph = TrainRailwayBinding.bind(document: document)
    #expect(DiagramAnalysis.conflicts(in: document, bindings: graph).isEmpty)
    #expect(DiagramAnalysis.stationEvents(on: first, trains: [a, b], station: "甲", bindings: graph).map(\.train) == ["A"])
    #expect(DiagramAnalysis.sectionEvents(on: second, trains: [a, b], at: 5, bindings: graph).map(\.train) == ["B"])
    #expect(TrainMetrics.intervals(for: b, railways: [first, second], bindings: graph).first?.distance == 20)
}

@Test func s4ConsumerSameNamedDistinctTrainsAreNotTheSameConflictObject() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let a = s4ConsumerTrain("同名"), b = s4ConsumerTrain("同名")
    let document = DiagramDocument(title: "身份", railways: [rail], pages: [], trains: [a, b])
    #expect(!DiagramAnalysis.conflicts(in: document).isEmpty)
}

@Test func s4ConsumerAllExplicitPathsContributeWithoutRebindingSubset() {
    let first = Railway(name: "一线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let second = Railway(name: "二线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20)])
    let train = s4ConsumerTrain()
    let paths = [first, second].map { TrainPath(name: $0.name, note: "", startStation: "甲", segments: [.init(railwayName: $0.name, endStation: "乙")], trainNumbers: [train.number], valid: true) }
    let graph = DiagramAnalysis.bindingGraph(trains: [train], paths: paths, railways: [first, second], maximum: -1)
    #expect(DiagramAnalysis.intervalCounts(on: second, trains: [train], paths: paths, allRailways: [first, second], maxPassedStations: -1, bindings: graph).first?.total == 1)
    #expect(TrainMetrics.intervals(for: train, railways: [first, second], bindings: graph).first?.distance == nil)
}
