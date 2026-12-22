import Foundation
import Testing
@testable import QETRCMac

private func lineTrain(_ name: String,_ times: [(String,Int)]) -> Train {
    Train(number:name,category:"测试",origin:"",destination:"",color:.blue,stops:times.map {
        let clock = RecordedTrainTime(TrainTimeValue(secondsSinceStart:Int64($0.1))!)
        return .init(station:$0.0,arrivalTime:clock,departureTime:clock)
    })
}

private func lineDoc(_ single: Bool?, _ trains: [Train]) -> DiagramDocument {
    let rail = Railway(name:"测试",stations:[
        .init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10,prevSingle:single),
        .init(name:"丙",kilometer:40,prevSingle:false)])
    return DiagramDocument(title:"相交",railways:[rail],pages:[],trains:trains)
}

private let downTimes = [("甲",0),("乙",600)]
private let upTimes = [("乙",0),("甲",600)]

@Test func runningLineConflictOpposingTrafficAndUnspecifiedTrack() throws {
    let trains = [lineTrain("慢",downTimes),lineTrain("快",upTimes)]
    let single = lineDoc(true,trains)
    #expect(DiagramAnalysis.conflicts(in:single).isEmpty)
    let r = DiagramAnalysis.runningLineConflicts(in:single)
    #expect(r.count == 1 && r.opposing == 1)
    let e = try #require(r.details.first)
    #expect(e.seconds == 300 && e.from == "甲" && e.to == "乙")
    let double = DiagramAnalysis.runningLineConflicts(in:lineDoc(false,trains))
    #expect(double.count == 0 && double.uncertain == 0)
    let unspecified = DiagramAnalysis.runningLineConflicts(in:lineDoc(nil,trains))
    #expect(unspecified.count == 0 && unspecified.uncertain == 1)
}

@Test func runningLineConflictSameDirectionEvenWithWideHeadway() {
    for single in [true,false] {
        for stations in [["甲","乙"],["乙","甲"]] {
            let a = lineTrain("同名",[(stations[0],0),(stations[1],900)])
            var b = lineTrain("同名",[(stations[0],300),(stations[1],600)])
            b.visible = false
            let r = DiagramAnalysis.runningLineConflicts(in:lineDoc(single,[a,b]))
            #expect(r.count == 1 && r.sameDirection == 1 && r.details.first?.seconds == 450)
            #expect(r.details.first?.firstID != r.details.first?.secondID)
        }
    }
}

@Test func runningLineConflictExcludesStationContactsAndParallelLines() {
    let a = lineTrain("A",downTimes)
    for times in [[("乙",600),("甲",1200)],[("甲",0),("乙",400)],[("甲",300),("乙",600)],[("甲",10),("乙",610)]] {
        #expect(DiagramAnalysis.runningLineConflicts(in:lineDoc(true,[a,lineTrain("B",times)])).count == 0)
    }
    let r = DiagramAnalysis.runningLineConflicts(in:lineDoc(false,[a,lineTrain("B",downTimes)]))
    #expect(r.count == 1 && r.coincident == 1)
}

@Test func runningLineConflictAcrossPeriodsAndMidnight() {
    for hours in [24,48] {
        let p = hours*3600
        var d = lineDoc(true,[lineTrain("A",[("甲",p-120),("乙",240)]),lineTrain("B",[("乙",0),("甲",120)])])
        d.options.periodHours = hours
        let r = DiagramAnalysis.runningLineConflicts(in:d)
        #expect(r.count == 1 && r.details.first?.seconds == 60)
        d.trains[1] = lineTrain("B",[("乙",p-120),("甲",240)])
        #expect(DiagramAnalysis.runningLineConflicts(in:d).count == 1)
        d.trains[1] = lineTrain("B",[("甲",1),("乙",119)])
        #expect(DiagramAnalysis.runningLineConflicts(in:d).count == 1)
    }
}

@Test func runningLineConflictUsesCorrectSectionAndOrdinateForSkippedStations() throws {
    let a = lineTrain("A",[("甲",0),("丙",800)])
    let b = lineTrain("B",[("乙",0),("甲",200)])
    let c = lineTrain("C",[("丙",200),("乙",800)])
    var doc = lineDoc(true,[a,b,c])
    let r = DiagramAnalysis.runningLineConflicts(in:doc)
    #expect(r.count == 1 && r.details.first?.seconds == 100)
    #expect(r.details.first?.interpolated == true)
    doc.railways[0].stations[2].prevSingle = true
    #expect(DiagramAnalysis.runningLineConflicts(in:doc).opposing == 2)
    doc.railways[0].rulers = [Ruler(name:"等时",intervals:[
        .init(from:"甲",to:"乙",runtime:300,startAllowance:0,stopAllowance:0),.init(from:"乙",to:"丙",runtime:300,startAllowance:0,stopAllowance:0)])]
    doc.railways[0].ordinateRulerName = "等时"
    let result = DiagramAnalysis.runningLineConflicts(in:doc)
    #expect(result.details.first { $0.from == "甲" }?.seconds == 133)
}

@Test func runningLineConflictUsesSharedBindingsAndOnlyValidClocks() {
    var doc = lineDoc(true,[lineTrain("A",downTimes),lineTrain("B",upTimes)])
    var graph = TrainRailwayBinding.bind(document:doc)
    let id = doc.trains[0].id
    let dup = graph.trains[id]!.runs
    graph.trains[id]!.runs += dup
    #expect(DiagramAnalysis.runningLineConflicts(in:doc,bindings:graph).count == 1)
    graph.trains[id]!.runs.removeAll()
    #expect(DiagramAnalysis.runningLineConflicts(in:doc,bindings:graph).count == 0)
    for raw in ["","错误","26:00:00"] {
        doc.trains[0].stops[0].departureTime = .imported(raw)
        let result = DiagramAnalysis.runningLineConflicts(in:doc)
        #expect(result.count == 0 && result.skipped > 0)
    }
    doc.options.periodHours = 0
    #expect(!DiagramAnalysis.runningLineConflicts(in:doc).validPeriod)
}

@MainActor @Test func runningLineConflictTracksUndoRedoAndReopen() throws {
    let session = DocumentSession(document:lineDoc(false,[lineTrain("A",downTimes),lineTrain("B",upTimes)]))
    func check() -> Int { DiagramAnalysis.runningLineConflicts(in:session.document,bindings:session.bindingResult).count }
    #expect(check() == 0 && !session.isDirty)
    #expect(session.performTransaction(.init("前单线")) { doc in
        doc.railways[0].stations[1].prevSingle = true
        return .changed
    })
    let revision = session.revision
    #expect(check() == 1 && session.revision == revision)
    #expect(session.undo() && check() == 0 && !session.isDirty)
    #expect(session.redo() && check() == 1)
    let reopened = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(session.document),fallbackName:"复核")
    #expect(DiagramAnalysis.runningLineConflicts(in:reopened).count == 1)
}

@Test func runningLineConflictSeparatesRailwaysAndRepeatedCrossings() {
    let a = lineTrain("甲车",[("甲",0),("乙",600),("丙",900)])
    let b = lineTrain("乙车",[("甲",200),("乙",400),("丙",1100)])
    var doc = lineDoc(true,[a,b])
    let both = DiagramAnalysis.runningLineConflicts(in:doc)
    #expect(both.sameDirection == 2)
    #expect(both.details.map(\.seconds) == [300,750])
    let other = Railway(name:"另一条线路",stations:doc.railway.stations)
    doc.railways.append(other)
    var graph = TrainRailwayBinding.bind(document:doc)
    graph.trains[a.id]!.runs.removeAll { $0.railwayID == other.id }
    graph.trains[b.id]!.runs.removeAll { $0.railwayID != other.id }
    let separate = DiagramAnalysis.runningLineConflicts(in:doc,bindings:graph)
    #expect(separate.evaluated == 4 && separate.count == 0)
}

@MainActor @Test func runningLineConflictAutomaticRefreshRejectsOldResults() async {
    let trains = [lineTrain("A",downTimes),lineTrain("B",upTimes)]
    let session = DocumentSession(document:lineDoc(true,trains))
    let monitor = RunningLineMonitor()
    let key = RunningLineMonitor.Key(session)
    await monitor.refresh(session,key:key)
    #expect(monitor.result(session)?.count == 1)
    #expect(!session.isDirty && !session.canUndo)
    #expect(session.performTransaction(.init("改为双线")) { doc in
        doc.railways[0].stations[1].prevSingle = false
        return .changed
    })
    #expect(monitor.result(session) == nil)
    await monitor.refresh(session,key:.init(session))
    #expect(monitor.result(session)?.count == 0)
    #expect(session.undo())
    #expect(session.revision.stateID == key.revision.stateID && session.revision != key.revision)
    await monitor.refresh(session,key:key)
    #expect(monitor.result(session) == nil)
    await monitor.refresh(session,key:.init(session))
    #expect(monitor.result(session)?.count == 1 && session.canRedo)
    session.replaceDocument(lineDoc(false,trains))
    #expect(monitor.result(session) == nil)
}
