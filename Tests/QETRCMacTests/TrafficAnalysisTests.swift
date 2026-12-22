import Foundation
import Testing
@testable import QETRCMac

private func trafficRail() -> Railway {
    Railway(name: "线路", stations: [.init(name:"甲",kilometer:0), .init(name:"乙",kilometer:10), .init(name:"丙",kilometer:20)])
}

private func service(_ name: String, _ stops: [String], dwell: Int = 1) -> Train {
    Train(number: name, category:"客", origin:stops.first!, destination:stops.last!, color:.blue,
          stops: stops.enumerated().map { i, station in
              let t = i * 10
              return TimetableStop(station:station, arrival:t, departure:t + (i == 1 && stops.count > 2 ? dwell : 0))
          })
}

@Test func trafficSectionIncludesReverseRun() {
    let trains = [service("同名",["甲","乙"]),service("同名",["乙","甲"])]
    let events = DiagramAnalysis.sectionEvents(on:trafficRail(),trains:trains,at:5)
    #expect(events.map { $0.from + $0.to } == ["甲乙","乙甲"])
}

@Test func trafficSectionDirectionAndSkippedStations() {
    let trains = [service("A",["丙","甲"]),service("B",["甲","丙"])]
    for km in [5.0,15.0] {
        let up = DiagramAnalysis.sectionEvents(on:trafficRail(),trains:trains,at:km,direction:.up)
        let down = DiagramAnalysis.sectionEvents(on:trafficRail(),trains:trains,at:km,direction:.down)
        #expect(up.map(\.train) == ["A"] && down.map(\.train) == ["B"])
        #expect(up.first?.from == "丙" && up.first?.to == "甲")
        #expect(up.first?.departureSeconds == 0 && up.first?.arrivalSeconds == 600)
    }
}

@Test func trafficStationDirectionAndActivity() {
    let trains = [service("A",["丙","乙","甲"]),service("B",["甲","乙","丙"]),service("C",["甲","乙","丙"],dwell:0)]
    func query(_ direction:EventDirection?, _ activity:StationActivity?, _ station:String="乙") -> [StationEvent] {
        DiagramAnalysis.stationEvents(on:trafficRail(),trains:trains,station:station,mode:.traffic,direction:direction,activity:activity)
    }
    #expect(query(nil,nil).count == 5)
    #expect(query(.down,nil).count == 3)
    #expect(query(.up,.arrival).map(\.train) == ["A"])
    #expect(query(.up,.departure).map(\.timeSeconds) == [660])
    #expect(query(.down,.arrival).map(\.train) == ["B"])
    #expect(query(.down,.departure).map(\.train) == ["B"])
    #expect(query(nil,.pass).map(\.train) == ["C"])
    #expect(query(.up,.pass).isEmpty)
    #expect(query(.up,.arrival,"甲").map(\.train) == ["A"])
    #expect(query(.down,.departure,"甲").count == 2)
}

@Test func trafficStationReversalUsesDifferentRuns() {
    let train = service("折返",["甲","乙","甲"])
    let events = DiagramAnalysis.stationEvents(on:trafficRail(),trains:[train],station:"乙",mode:.traffic)
    #expect(events.map(\.direction) == [.down,.up])
    #expect(events.map(\.activity) == [.arrival,.departure])
    #expect(events.map(\.timeSeconds) == [600,660])
}

private func trackDoc() -> DiagramDocument {
    DiagramDocument(title:"混合正线",railways:[trafficRail()],pages:[],trains:[
        service("甲车",["甲","乙","丙"]), service("乙车",["乙","甲"]), service("丙车",["丙","乙"])])
}

@MainActor @Test func trafficMixedTracksUndoReopenAndReverse() throws {
    let w = DiagramWorkspace(document:trackDoc())
    func counts() -> [Int?] { w.activeRailway.stations.dropFirst().map(\.previousTrackCount) }
    #expect(!w.setMainTracks(0) && !w.setMainTracks(7) && !w.setMainTracks(1,endingAt:0))
    #expect(!w.session.isDirty)
    #expect(w.setMainTracks(1) && counts() == [1,1])
    #expect(w.setMainTracks(2,endingAt:2) && counts() == [1,2])
    #expect(w.session.undo() && counts() == [1,1])
    let revision = w.session.revision
    #expect(!w.setMainTracks(1))
    #expect(w.session.revision == revision && w.session.redo())
    #expect(w.setMainTracks(6,endingAt:1))
    #expect(w.activeRailway.stations[1].prevSingle == false)
    let raw = try QETRCFileEncoder.encode(w.document)
    let d = try QETRCFileDecoder.decode(raw,fallbackName:"混合")
    #expect(d.railway.stations.map(\.previousTrackCount) == [nil,6,2])
    let copy = DiagramWorkspace(document:d)
    copy.reverseActiveRailway()
    #expect(copy.activeRailway.stations.dropFirst().map(\.previousTrackCount) == [2,6])
    #expect(copy.setMainTracks(2,endingAt:2))
    #expect(copy.setMainTracks(nil,endingAt:1))
    let again = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(copy.document),fallbackName:"再次")
    #expect(again.railway.stations.dropFirst().map(\.previousTrackCount) == [nil,2])
}

@MainActor @Test func trafficTracksSingleDoubleAndThreeToSix() {
    var doc = trackDoc()
    var fast = service("快",["甲","乙"])
    fast.stops[0].departureTime = .imported("00:03:00")
    fast.stops[1].arrivalTime = .imported("00:09:00")
    doc.trains = [doc.trains[0], doc.trains[1],fast]
    let w = DiagramWorkspace(document:doc)
    func report() -> RunningLineReport { DiagramAnalysis.runningLineConflicts(in:w.document,bindings:w.bindingResult) }
    #expect(report().sameDirection == 1 && report().uncertain == 2)
    #expect(w.setMainTracks(1))
    #expect(report().sameDirection == 1 && report().opposing == 2)
    #expect(w.setMainTracks(2,endingAt:1))
    #expect(report().count == 1 && report().uncertain == 0)
    for n in 3...6 {
        #expect(w.setMainTracks(n,endingAt:1))
        #expect(report().count == 0 && report().uncertain == 0)
    }
    #expect(w.setMainTracks(1,endingAt:1))
    #expect(report().count == 3)
}

@Test func trafficOverlapCountedOnceByDirection() {
    var doc = trackDoc()
    doc.trains = [service("A",["甲","乙"]),service("B",["甲","乙"])]
    let r = DiagramAnalysis.runningLineConflicts(in:doc)
    #expect(r.count == 1 && r.sameDirection == 1 && r.opposing == 0)
    #expect(r.details.first?.kind == .same && r.details.first?.isOverlap == true)
}
