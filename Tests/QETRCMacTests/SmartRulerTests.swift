import Foundation
import Testing
@testable import QETRCMac

private typealias Point = SmartRulerFit.Observation
private func point(_ y: Int, _ x: Bool = false, _ z: Bool = false) -> Point {
    .init(number: "sample", seconds: y, start: x, stop: z)
}

@Test func smartRulerSharesEffectsAcrossRankDeficientSections() throws {
    let a = [point(300), point(300), point(347, true)]
    let b = [point(410), point(410), point(443, false, true)]
    for method in SmartRulerFit.Method.allCases {
        let estimates = try #require(SmartRulerFit.estimate([a,b], method: method, cutoff: 60))
        #expect(abs(estimates[0].runtime - 300) < 0.001)
        #expect(abs(estimates[1].runtime - 410) < 0.001)
        for e in estimates {
            #expect(abs(e.start - 47) < 0.001)
            #expect(abs(e.stop - 33) < 0.001)
        }
    }
}

@Test func smartRulerRejectsConfoundingAndSparseData() {
    for method in SmartRulerFit.Method.allCases {
        let confounded = [point(250), point(310,true,true), point(250), point(310,true,true)]
        #expect(SmartRulerFit.estimate([confounded], method: method, cutoff: 60) == nil)
        #expect(SmartRulerFit.estimate([[point(100),point(200,true),point(220,false,true)]], method: method, cutoff: 60) == nil)
        #expect(SmartRulerFit.estimate([], method: method, cutoff: 60) == nil)
    }
}

@Test func smartRulerRobustLossRetainsLateObservation() throws {
    let base = [point(300),point(340,true),point(330,false,true),point(370,true,true)]
    let data = Array(repeating: base, count: 8).flatMap { $0 } + [point(1200)]
    let robust = try #require(SmartRulerFit.estimate([data], method: .shared, cutoff: 30)?.first)
    let least = try #require(SmartRulerFit.estimate([data], method: .leastSquares, cutoff: 30)?.first)
    #expect(abs(robust.runtime - 300) < 4)
    #expect(least.runtime > robust.runtime + 10)
    #expect(robust.residual(point(1200)) > 890)
    #expect(least.start >= 0 && least.stop >= 0)
}

private func smartFixture() -> DiagramDocument {
    let rail = Railway(name: "试验", stations: [
        .init(name:"甲",kilometer:0), .init(name:"乙",kilometer:3), .init(name:"丙",kilometer:18)])
    func stop(_ station: String, _ a: Int, _ d: Int) -> TimetableStop {
        .init(station: station, arrivalTime: .init(TrainTimeValue(secondsSinceStart: Int64(a%86400))!),
              departureTime: .init(TrainTimeValue(secondsSinceStart: Int64(d%86400))!))
    }
    var trains: [Train] = []
    for i in 0..<8 {
        let x = i & 1 != 0, z = i & 2 != 0
        let b = 86390 + 300 + (x ? 47 : 0) + (z ? 33 : 0)
        let d = b + (z ? 187 : 0)
        let c = d + 600 + (z ? 47 : 0) + (x ? 33 : 0)
        trains.append(Train(number:"T\(i)",category:i < 4 ? "A" : "B",origin:x ? "甲" : "",destination:x ? "丙" : "",color:.blue,
                            stops:[stop("甲",86390,86390),stop("乙",b,d),stop("丙",c,c)]))
    }
    return DiagramDocument(title:"test", railways:[rail], pages:[], trains:trains)
}

@MainActor private func infer(_ s: DocumentSession) -> SmartRulerDraft {
    .prepare(session: s, railwayID: s.document.railway.id,
             grades: Dictionary(uniqueKeysWithValues: s.document.trains.map { ($0.id, $0.category) }))
}

@MainActor @Test func smartRulerSnapshotHistoryAndRoundTrip() throws {
    let session = DocumentSession(document: smartFixture())
    let before = session.revision, timetable = session.document.trains.map(\.stops)
    var draft = infer(session)
    #expect(!session.isDirty && before == session.revision)
    try #require(draft.rows.count == 4)
    #expect(draft.rows[0].predicted == [300,347,333,380])
    #expect(draft.rows[1].predicted == [600,647,633,680])
    #expect(draft.rows[0].counts == [1,1,1,1])
    draft.rows[0].interval.runtime = 301
    #expect(draft.apply(to: session))
    #expect(session.document.railway.rulers.count == 2)
    #expect(session.document.trains.map(\.stops) == timetable)
    #expect(session.undo())
    #expect(session.document.railway.rulers.isEmpty && !session.isDirty)
    #expect(!draft.apply(to: session))
    #expect(session.redo())
    let original = session.document.railway.rulers
    let reopened = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(session.document), fallbackName:"test")
    #expect(reopened.railway.rulers.map(\.intervals) == original.map(\.intervals))
    #expect(reopened.railway.rulers.first?.intervals.first?.runtime == 301)
    #expect(infer(session).apply(to: session))
    #expect(Set(session.document.railway.rulers.map(\.name)).count == 4)
}

@MainActor @Test func smartRulerExcludesInvalidClockAndMissingRows() throws {
    var doc = smartFixture()
    doc.trains[0].stops[1].arrivalTime = .imported("BAD")
    doc.trains[1].stops.remove(at:1)
    let session = DocumentSession(document: doc)
    var draft = infer(session)
    #expect(draft.rows.allSatisfy { $0.grade != "A" || $0.interval.from != "甲" })
    #expect(draft.diagnostics.contains { $0.contains("T0") })
    #expect(draft.diagnostics.contains { $0.contains("T1") })
    try #require(!draft.rows.isEmpty)
    draft.rows[0].interval.startAllowance = -1
    #expect(!draft.apply(to: session))
    #expect(!session.isDirty && session.generation == 0)
}

@MainActor @Test func smartRulerFeedsInterpolationAndPlanning() throws {
    let session = DocumentSession(document: smartFixture())
    try #require(infer(session).apply(to: session))
    var rail = session.document.railway
    let ruler = try #require(rail.rulers.first)
    rail.ordinateRulerName = ruler.name
    var train = Train(number:"试",category:"",origin:"",destination:"",color:.blue,stops:[
        .init(station:"甲",arrival:480,departure:480), .init(station:"丙",arrival:495,departure:495)])
    #expect(TimetableInterpolation.interpolate(train: &train, on: rail) == 1)
    #expect(train.stops[1].arrivalTime.seconds == Int64(485 * 60))
    train.stops = [train.stops[0]]
    var doc = DiagramDocument(title:"",railways:[rail],pages:[],trains:[train])
    let result = GreedyPlanner.plan(trainID: train.id, ruler: ruler, in: &doc, earliestDeparture: 480)
    #expect(result != nil)
    #expect(doc.trains[0].stops.map(\.station) == ["甲","乙","丙"])
}

@MainActor @Test func smartRulerFiltersByIDDirectionAndGroup() throws {
    var doc = smartFixture()
    let originals = doc.trains
    for train in originals {
        var reverse = train.stops.reversed().map { stop -> TimetableStop in
            var moved = stop
            moved.arrivalTime = .init(TrainTimeValue(secondsSinceStart: 86399 - stop.departureTime.seconds!)!)
            moved.departureTime = .init(TrainTimeValue(secondsSinceStart: 86399 - stop.arrivalTime.seconds!)!)
            return moved
        }
        reverse[0].note = "反向"
        doc.trains.append(Train(number: train.number, category: "other", origin: train.destination,
                                destination: train.origin, color: .blue, stops: reverse))
    }
    let session = DocumentSession(document: doc)
    let selected = Dictionary(uniqueKeysWithValues: doc.trains.suffix(8).map { ($0.id, "人工等级") })
    let draft = SmartRulerDraft.prepare(session: session, railwayID: doc.railway.id, grades: selected, direction: 1)
    #expect(draft.rows.map(\.interval.runtime) == [600,300])
    #expect(draft.rows.allSatisfy { !$0.down && $0.observations.count == 8 && $0.grade == "人工等级" })
    #expect(!SmartRulerDraft.prepare(session: session, railwayID: doc.railway.id, grades: [:]).apply(to: session))
    #expect(!session.isDirty)
}

@MainActor @Test func smartRulerActualSaveAndReopen() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("smart.pyetgr")
    let source = DocumentSession(document: smartFixture())
    var draft = infer(source)
    try #require(draft.rows.count == 4)
    draft.rows[0].include = false
    try #require(draft.apply(to: source))
    source.saveService.save(to: url)
    #expect(!source.isDirty)
    let reopened = DocumentSession(document: try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "smart"))
    #expect(reopened.document.railway.rulers.map(\.intervals) == source.document.railway.rulers.map(\.intervals))
    #expect(reopened.document.railway.rulers.map(\.intervals.count) == [1,2])
    #expect(!draft.apply(to: reopened))
}

@MainActor @Test func smartRulerSeparatesOppositeEdgesForSingleAnchorPlanner() throws {
    let session = DocumentSession(document: smartFixture())
    var draft = infer(session)
    let forward = draft.rows.filter { $0.grade == "A" }
    draft.rows = forward + forward.reversed().map { row in
        var node = row.interval
        (node.from, node.to) = (node.to, node.from)
        return SmartRulerDraft.Row(grade: row.grade, down: false, observations: row.observations, interval: node)
    }
    try #require(draft.apply(to: session))
    let rail = session.document.railway
    try #require(rail.rulers.count == 2)
    for ruler in rail.rulers {
        let first = try #require(ruler.intervals.first?.from)
        let train = Train(number:"试", category:"试", origin:"", destination:"", color:.blue,
                          stops:[.init(station:first,arrival:360,departure:360)])
        var doc = DiagramDocument(title:"", railways:[rail], pages:[], trains:[train])
        #expect(GreedyPlanner.plan(trainID: train.id, ruler:ruler, in:&doc, earliestDeparture:360) != nil)
        #expect(doc.trains[0].stops.map(\.station) == (first == "甲" ? ["甲","乙","丙"] : ["丙","乙","甲"]))
    }
}

@MainActor @Test func smartRulerRejectsOverPeriodManualEdit() throws {
    let session = DocumentSession(document: smartFixture())
    var draft = infer(session)
    try #require(!draft.rows.isEmpty)
    draft.rows[0].interval.runtime = 86400 - 47 - 33
    #expect(!draft.apply(to: session))
    #expect(!session.isDirty)
}

@MainActor @Test func rulerMeasuredOffLinePassagesAreIncludedWithoutDwell() throws {
    var doc = smartFixture()
    for i in doc.trains.indices {
        let stamp = TrainTimeValue(secondsSinceStart: 75)!
        doc.trains[i].stops.insert(.init(station:"线路所",arrivalTime:.init(stamp),departureTime:.init(stamp)),at:1)
    }
    let session = DocumentSession(document:doc)
    let draft = infer(session)
    #expect(draft.rows.map(\.interval.runtime) == [300,600,300,600])
    #expect(draft.rows.allSatisfy { $0.observations.count == 4 })
    // The same safe line-adjacent measurement is allowed in cross-interval mode.
    let spans = SmartRulerDraft.prepare(session:session, railwayID:doc.railway.id,
        grades: Dictionary(uniqueKeysWithValues:doc.trains.map { ($0.id,$0.category) }), missingArePasses:true)
    #expect(spans.rows.map(\.interval.runtime) == [300,600,300,600])
    #expect(spans.spans.isEmpty)
    let train = doc.trains[0]
    let binding = try #require(session.bindingResult.trains[train.id])
    let run = try #require(binding.runs.first)
    let a = run.stops[0], b = run.stops[1]
    let bases: Set<String> = ["甲","乙","丙"]
    #expect(SmartRulerDraft.measuredAdjacent(train,a,b,binding:binding,knownStationBases:bases,period:24))
    for mode in ["dwell","unknown","predicted","outside","business","known","ambiguous"] {
        var bad = train
        var bound = binding
        var known = bases
        switch mode {
        case "dwell": bad.stops[1].departureTime = .imported("00:01:16")
        case "unknown": bad.stops[1].arrivalTime = .imported(nil)
        case "predicted": bad.stops[1].note = "推定"
        case "outside":
            bad.stops[1].arrivalTime = .imported("00:20:00")
            bad.stops[1].departureTime = bad.stops[1].arrivalTime
        case "business": bad.stops[1].business = true
        case "known": known.insert("线路所")
        case "ambiguous": bound.mode = .ambiguous
        default: break
        }
        #expect(!SmartRulerDraft.measuredAdjacent(bad,a,b,binding:bound,knownStationBases:known,period:24))
    }
}

@MainActor @Test func speedRulerRecoversMeasuredTechnicalPassageAndRepresentativeAllowance() throws {
    let rail = Railway(name:"实测", stations:(0...6).map { Station(name:"站\($0)",kilometer:Double($0)*10) })
    let trains = (0..<6).map { i -> Train in
        var stops = rail.stations.indices.map { j -> TimetableStop in
            let t = (1438 + j*4)%1440
            return .init(station:rail.stations[j].name,arrival:t,departure:t)
        }
        stops.insert(.init(station:"线路所",arrival:0,departure:0),at:1)
        return .init(number:"K\(i)",category:"快速",origin:"",destination:"",color:.blue,stops:stops)
    }
    let session = DocumentSession(document:.init(title:"跨天",railways:[rail],pages:[],trains:trains))
    let study = SpeedRulerStudy.prepare(session:session,railwayID:rail.id,selected:Set(trains.map(\.id)),direction:0,fixedStart:10,fixedStop:15)
    let ruler = try #require(study.rulers.first)
    #expect(ruler.seconds.count == 6)
    #expect(ruler.seconds[.init(from:0,to:1)] == 240)
    #expect(study.paintAllowances[ruler.id]?[true] == .init(start:10,stop:15))
    #expect(study.paintAllowances[ruler.id]?[false] == nil)
}
