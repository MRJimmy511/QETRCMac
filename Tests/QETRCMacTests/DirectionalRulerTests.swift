import Foundation
import Testing
@testable import QETRCMac
private func sample(_ up:Bool, x:Bool=true,z:Bool=true)->DiagramDocument{
    let names=["甲","乙","丙","丁"]
    let a=up ? Array(names.reversed()) : names
    let r=Ruler(name:"试验",intervals:zip(a,a.dropFirst()).enumerated().map { i, p in
        RulerInterval(from:p.0,to:p.1,runtime:[100,200,400][i],startAllowance:120,stopAllowance:60)
    })
    let rail=Railway(name:"方向测试",stations:names.enumerated().map{Station(name:$0.element,kilometer:Double($0.offset*$0.offset))},rulers:[r])
    let t=Train(number:"T1",category:"快速",origin:x ? a[0] : "",destination:z ? a[2] : "",color:.blue,stops:[
        .init(station:a[0],arrival:1435,departure:1435,track:"1",note:"开始"),.init(station:a[2],arrival:5,departure:5)])
    return DiagramDocument(title:"方向",railways:[rail],pages:[],trains:[t])
}

@MainActor private func plan(_ session:DocumentSession, _ rule:RulerDistribution = .qt(1)) -> RulerInterpolation {
    let rail=session.document.railway, id=rail.rulers[0].id
    return .prepare(session,trainID:session.document.trains[0].id,railwayID:rail.id,rulers:[0:id,1:id],rule:rule)
}

// Values captured from the frozen TrainAdapter::timetableInterpolation probe.
@MainActor @Test func directedQtClockPrecision() throws {
    for up in [true,false] {
        for (precision,offsets) in [(1,[201,281,181,261]),(5,[200,280,180,260]),(10,[200,280,180,260]),
                                    (30,[210,270,180,270]),(60,[180,300,180,240])] {
            for i in 0..<4 {
                let session=DocumentSession(document:sample(up,x:i&1 != 0,z:i&2 != 0))
                let p=plan(session,.qt(precision))
                try #require(p.instants.count==1)
                #expect(p.instants.first?.seconds==Int64((86100+offsets[i])%86400))
                #expect(p.instants.first?.station==(up ? "丙" : "乙"))
                #expect(!session.canUndo)
            }
        }
    }
}
@MainActor @Test func directedHistoryAndStorage() throws {
    let s=DocumentSession(document:sample(true)), original=s.document.trains[0]
    let p=plan(s,.weighted)
    // 600 * (100+120) / (100+120+200+60) = 275
    #expect(p.instants.first?.seconds==86375)
    try #require(p.apply(to:s))
    let stops=s.document.trains[0].stops
    #expect(stops[0]==original.stops[0] && stops[2]==original.stops[1])
    #expect(stops[1].arrivalTime==stops[1].departureTime && !stops[1].business)
    try #require(s.undo())
    #expect(s.document.trains[0].stops==original.stops && !s.isDirty)
    #expect(!p.apply(to:s) && s.canRedo)
    try #require(s.redo())
    #expect(!plan(s).apply(to:s))
    let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".pyetgr")
    defer {try? FileManager.default.removeItem(at:url)}
    s.saveService.save(to:url)
    let d=try QETRCFileDecoder.decode(Data(contentsOf:url),fallbackName:"测试")
    #expect(!s.isDirty && d.trains[0].stops.map(\.arrivalTime.seconds)==[86100,86375,300])
    #expect(d.trains[0].stops[0].track=="1" && d.railway.ordinateRulerName==nil)
}
@MainActor @Test func directedNoFallback() {
    for i in 0...6 {
        var d=sample(true)
        switch i {
        case 0:d.railways[0].rulers[0].intervals.remove(at:1)
        case 1:d.railways[0].rulers[0].intervals[0].startAllowance=540
        case 2:d.trains[0].stops[0].departureTime = .imported("bad")
        case 3:d.trains[0].stops[1].arrivalTime = .imported(nil)
        case 4:d.railways[0].rulers[0].intervals[0].runtime=Int.max
        case 5:d.options.periodHours=0
        default:d.railways[0].rulers=sample(false).railway.rulers
        }
        let s=DocumentSession(document:d),p=plan(s)
        #expect(!p.issues.isEmpty && p.instants.isEmpty)
        #expect(!p.apply(to:s) && !s.isDirty && s.generation==0)
    }
}
@MainActor @Test func directedOneWayAndPeriod() throws {
    var d=sample(false)
    d.railways[0].stations.insert(.init(name:"仅上行",kilometer:0.3,direction:2),at:1)
    d.options.periodHours=48
    d.trains[0].stops[0].departureTime = .imported("23:57:00")
    d.trains[0].stops[1].arrivalTime = .imported("24:07:00")
    d.trains[0].stops[1].departureTime = .imported("24:07:00")
    let s=DocumentSession(document:d)
    let p=plan(s,.qt(10))
    try #require(p.apply(to:s))
    #expect(s.document.trains[0].stops.map(\.station)==["甲","乙","丙"])
    #expect(s.document.trains[0].stops[1].arrivalTime.seconds==86480)
}
@Test func allowanceGridRounding() {
    #expect(AllowanceGrid.ten.seconds(114.54)==110)
    #expect(AllowanceGrid.ten.seconds(115)==120)
    #expect(AllowanceGrid.thirty.seconds(72.6)==60)
    #expect(AllowanceGrid.thirty.seconds(77.64)==90)
    #expect(AllowanceGrid.thirty.seconds(182.5)==180)
    #expect(AllowanceGrid.ten.seconds(0)==0)
}

@Test func allowanceGridIncludesFortyAndFifty() {
    for (value, expected) in [(4.9,0),(5,10),(15,20),(29,30),(35,40),(44.99,40),(45,50),(49,50),
                              (55,60),(68,70),(80,80),(92,90),(116,120),(181,180)] {
        #expect(AllowanceGrid.ten.seconds(value) == expected)
    }
    #expect(AllowanceGrid.ten.seconds(.nan) < 0)
}

@MainActor @Test func allowanceGridProtectsWriteAndKeepsRuntime() throws {
    let s = DocumentSession(document:sample(false))
    var d = SmartRulerDraft(documentID:s.documentID,revision:s.revision,railwayID:s.document.railway.id)
    d.periodSeconds=86400
    d.grid = .ten
    d.rows = [.init(grade:"试验",down:true,observations:[],
                    interval:.init(from:"甲",to:"乙",runtime:173,startAllowance:41,stopAllowance:50))]
    #expect(!d.apply(to:s) && !s.canUndo)
    d.rows[0].interval.startAllowance = 40
    try #require(d.apply(to:s))
    let t = try #require(s.document.railway.rulers.last?.intervals.first)
    #expect(t.runtime == 173 && t.startAllowance == 40 && t.stopAllowance == 50)
    #expect(d.rows[0].predicted == [173,213,223,263])
    try #require(s.undo())
    #expect(s.document.railway.rulers.count == 1)
}

@Test func automaticGradePlanRequiresComparableAndIdentifiableSamples() {
    let ids = (0..<8).map { _ in UUID() }
    let grades = Dictionary(uniqueKeysWithValues:ids.map { ($0,"客车") })
    func plan(_ n: Int, _ segments: Int, isolated: Bool = false, anomaly: Bool = false) -> AutomaticGradePlan {
        var rows = [SmartRulerDraft.Row]()
        for edge in 0..<segments {
            var obs = [SmartRulerFit.Observation]()
            for i in 0..<n {
                if isolated && (i < 4) != (edge < 4) { continue }
                let a=i%2==1, b=i%4>=2
                let run = i<4 || (anomaly && edge != 0) ? 500 : 630
                obs.append(.init(number:"重名",seconds:run+(a ? 40:0)+(b ? 50:0),start:a,stop:b,trainID:ids[i]))
            }
            rows.append(.init(grade:"客车",down:true,observations:obs,
                              interval:.init(from:"站\(edge)",to:"站\(edge+1)",runtime:500,startAllowance:40,stopAllowance:50)))
        }
        return .init(rows:rows,grades:grades,method:.shared,cutoff:60)
    }
    let split = plan(8,4)
    #expect(split.assignments.count == 8 && Set(split.assignments.values).count == 2)
    #expect(split.assignments[ids[0]] == split.assignments[ids[3]])
    #expect(split.assignments[ids[0]] != split.assignments[ids[7]])
    #expect(plan(8,3).assignments.isEmpty)
    #expect(plan(8,8,isolated:true).assignments.isEmpty)
    #expect(plan(8,6,anomaly:true).assignments.isEmpty)
    #expect(plan(5,4).sparse == [ids[4]])
    #expect(plan(5,4).assignments.isEmpty)
}

@MainActor @Test func allowanceGridTenSecondFitEndToEnd() throws {
    let rail = Railway(name:"校验", stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:3)])
    for (a,b,start,stop) in [(12,18,10,20),(39,51,40,50),(70,81,70,80),(90,120,90,120)] {
        var trains = [Train]()
        for i in 0..<4 {
            let x = i&1 != 0, z = i&2 != 0
            let seconds = 503 + (x ? a : 0) + (z ? b : 0)
            let time = RecordedTrainTime(TrainTimeValue(secondsSinceStart:Int64(seconds))!)
            trains.append(Train(number:"T\(i)",category:"试验",origin:x ? "甲":"",destination:z ? "乙":"",
                                color:.blue,stops:[.init(station:"甲",arrival:0,departure:0),
                                .init(station:"乙",arrivalTime:time,departureTime:time)]))
        }
        let d = DiagramDocument(title:"已知参数",railways:[rail],pages:[],trains:trains)
        let session = DocumentSession(document:d)
        let draft = SmartRulerDraft.prepare(session:session,railwayID:rail.id,
            grades:Dictionary(uniqueKeysWithValues:trains.map { ($0.id,$0.category) }),grid:.ten)
        try #require(draft.apply(to:session))
        let read = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(session.document,pretty:false),fallbackName:"校验")
        let node = try #require(read.railway.rulers.first?.intervals.first)
        #expect(node.runtime == 503 && node.startAllowance == start && node.stopAllowance == stop)
        #expect(session.document.trains.map(\.stops) == trains.map(\.stops))
    }
}
