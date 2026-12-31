import Foundation
import Testing
@testable import QETRCMac

struct FourClockForbidTests {
    let period:Int64=86400
    func rail(single:Bool=false)->Railway {
        let r=Ruler(name:"K",intervals:[.init(from:"甲",to:"乙",runtime:120,startAllowance:0,stopAllowance:0),.init(from:"乙",to:"丙",runtime:120,startAllowance:0,stopAllowance:0)],different:false)
        var rail=Railway(name:"四时刻",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:single),.init(name:"丙",kilometer:2,prevSingle:single)],rulers:[r])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        return rail
    }
    func row(_ envelope:FourClockEnvelope, _ a:String="甲", _ b:String="乙") throws ->ForbidWindow {
        let legacy=try #require(envelope.conservativeQt)
        return .init(name:"综合维修",from:a,to:b,start:Int(legacy.begin/60),end:Int(legacy.end/60),fourClock:envelope)
    }
    func request(_ rail:Railway,_ start:Int64,_ end:Int64,_ budget:Int64=0,_ destination:String="乙") throws ->RulerPaintPlanner.Request {
        let clock=try #require(TrainTimeValue(secondsSinceStart:start))
        let doc=DiagramDocument(title:"四时刻",railways:[rail],pages:[],trains:[])
        return .init(document:doc,rail:rail,ruler:rail.rulers[0],documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:"甲",destination:destination,departure:TrainTimeCalculations.display(start),latestDeparture:TrainTimeCalculations.display(end),clock:clock,rangeMode:end != start,avoidConflicts:true,searchLimit:Int((end-start+period)%period),durations:[:],priority:.joint,technicalWaitLimit:budget,maximumAdjustedTrains:0)
    }
    @Test func openBoundariesAndIntegerShift() throws {
        let env=try #require(FourClockEnvelope.manual(1000,1100,2000,2100,period:period))
        let w=ForbidPolicy.Window(name:"综合维修",envelope:env)
        for (a,b,expected) in [(1000,2000,false),(1100,2100,false),(1001,2001,true),(1099,2099,true),(800,2200,true),(999,1999,false)] {
            #expect(w.overlaps(departure:Int64(a),arrival:Int64(b),period:period)==expected)
        }
        #expect(w.shiftedBand(departure:1000,arrival:2000,period:period)==1...99)
        #expect(w.matchingShift(departure:1020,arrival:2020,period:period,forward:true)==80)
        #expect(w.matchingShift(departure:1020,arrival:2020,period:period,forward:false)==(-20))
        #expect(w.overlaps(departure:period+1020,arrival:period+2020,period:period))
        let mid=try #require(FourClockEnvelope.manual(85800,86100,300,600,period:period))
        #expect(mid.toStart==86700 && mid.toEnd==87000)
        let overnight=ForbidPolicy.Window(name:"维修",envelope:mid)
        #expect(overnight.overlaps(departure:85900,arrival:400,period:period))
        #expect(!overnight.overlaps(departure:85800,arrival:300,period:period))
        #expect(!overnight.overlaps(departure:86100,arrival:600,period:period))
    }
    @Test func directionAndUnobservedIntermediateSafeProjection() throws {
        var r=rail()
        let env=try #require(FourClockEnvelope.manual(1000,1100,2000,2100,period:period))
        r.forbids=[try row(env)]
        r.forbidSettings["综合维修"] = .init(different:false)
        let idx=try #require(ForbidPolicy.index(on:r,period:period))
        #expect(idx.windows(from:1,to:0).isEmpty) // new explicit four clocks are directional on double track
        #expect(idx.windows(from:0,to:2).first?.rectangular==true) // no fabricated subleg train timing
        r.stations[1].prevSingle=true
        let single=try #require(ForbidPolicy.index(on:r,period:period))
        let reverse=try #require(single.windows(from:1,to:0).first)
        #expect(reverse.begin==2000 && reverse.toBegin==1000 && reverse.end==2100 && reverse.toEnd==1100)
        #expect(single.overlaps(from:1,to:0,departure:1000,arrival:2000))
        var bypass=Railway(name:"旁路",stations:[.init(name:"甲",kilometer:0),.init(name:"下行",kilometer:1,prevSingle:true,direction:1),.init(name:"乙",kilometer:2,prevSingle:true)])
        bypass.forbids=[try row(env,"甲","下行")]
        let bi=try #require(ForbidPolicy.index(on:bypass,period:period))
        #expect(bi.windows(from:2,to:0).isEmpty)
        #expect(ForbidPolicy.index(on:r,period:172800)==nil)
        r.forbids[0].unknownFourClockPayload=Data([1])
        #expect(ForbidPolicy.index(on:r,period:period)==nil)
        let invalid=DiagramDocument(title:"坏窗",railways:[r],pages:[],trains:[])
        #expect(DiagramAnalysis.conflicts(in:invalid).contains{$0.kind == .forbid})
    }
    @Test func exactBoundaryPlannerAndMask() throws {
        var rail=rail()
        rail.forbids=[try row(#require(FourClockEnvelope.manual(25200,25260,25320,25380,period:period)))]
        for seconds in [25200,25260] as [Int64] {
            guard case .preview(let p)=RulerPaintPlanner.compute(try request(rail,seconds,seconds)) else {Issue.record("defining line must remain allowed");return}
            #expect(p.train.stops[0].departureTime.seconds==seconds)
        }
        guard case .failure=RulerPaintPlanner.compute(try request(rail,25201,25201)) else {Issue.record("one second inside must fail");return}
        guard case .failure=RulerPaintPlanner.compute(try request(rail,25201,25259)) else {Issue.record("no valid slot inside");return}
        guard case .preview(let p)=RulerPaintPlanner.compute(try request(rail,25201,25260)) else {Issue.record("exact upper edge candidate missing");return}
        #expect(p.train.stops[0].departureTime.seconds==25260)
        // Independent verification must reject interior plan, not just search.
        let baseline=try request(rail,25201,25201)
        let direct=try RulerDirectScheduler.generate(railway:rail,ruler:rail.rulers[0],origin:"甲",destination:"乙",departure:baseline.clock,dwell:[:],periodHours:24)
        let train=Train(number:"BAD",category:"K",origin:"甲",destination:"乙",color:.blue,stops:direct)
        var doc=baseline.document;doc.trains.append(train)
        #expect(!ForbidPolicy.permits(document:doc,train:train))
        #expect(DiagramAnalysis.conflicts(in:doc).contains{$0.kind == .forbid})
    }
    @Test func exactTechnicalWaitAcrossSecondLeg() throws {
        var rail=rail(single:true)
        rail.forbids=[try row(#require(FourClockEnvelope.manual(25300,25400,25420,25520,period:period)),"乙","丙")]
        guard case .failure=RulerPaintPlanner.compute(try request(rail,25200,25200,79,"丙")) else {Issue.record("79 seconds cannot escape");return}
        guard case .preview(let p)=RulerPaintPlanner.compute(try request(rail,25200,25200,80,"丙")) else {Issue.record("exact 80 seconds must escape");return}
        #expect(p.technicalWaitSeconds==80)
        #expect(p.train.stops[1].departureTime.seconds==25400)
    }
    @Test func longSingleTrackSlotSearchUsesSlopedBand() throws {
        let names=(0..<35).map{"站"+String($0)}
        let ruler=Ruler(name:"长",intervals:zip(names,names.dropFirst()).map{.init(from:$0,to:$1,runtime:120,startAllowance:0,stopAllowance:0)},different:false)
        var rail=Railway(name:"长",stations:names.enumerated().map{.init(name:$0.element,kilometer:Double($0.offset),prevSingle:true)},rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        let fs:Int64=25200+120*20-20
        rail.forbids=[try row(#require(FourClockEnvelope.manual(fs,fs+100,fs+120,fs+220,period:period)),names[20],names[21])]
        let doc=DiagramDocument(title:"长",railways:[rail],pages:[],trains:[])
        let clock=try #require(TrainTimeValue(secondsSinceStart:25200))
        let request=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:ruler,documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:names.first!,destination:names.last!,departure:"07:00:00",latestDeparture:"07:00:00",clock:clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:80,maximumAdjustedTrains:0)
        guard case .preview(let p)=RulerPaintPlanner.compute(request) else{Issue.record("long-slot exact wait candidate missing");return}
        #expect(p.technicalWaitSeconds==80 && p.adjustment==nil)
        var occupied=doc;occupied.trains.append(p.train)
        #expect(ForbidPolicy.permits(document:occupied,train:p.train))
        var tight=request;tight.technicalWaitLimit=79
        guard case .failure=RulerPaintPlanner.compute(tight) else{Issue.record("long-slot accepted one second inside the envelope");return}
    }
    @Test func adjustedExistingRouteCannotEnterSlopedWindow() throws {
        var rail=rail();rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560)])
        let base=DiagramDocument(title:"调整",railways:[rail],pages:[],trains:[old])
        let change=try #require(ExistingTrainAdjustmentAdvice.suggest(document:base,railway:rail,proposed:new))
        #expect(change.waitSeconds==70)
        rail.forbids=[try row(#require(FourClockEnvelope.manual(25460,25480,25640,25660,period:period)),"乙","丙")]
        var blocked=base;blocked.railways=[rail]
        #expect(ForbidPolicy.permits(document:blocked,train:old))
        #expect(ExistingTrainAdjustmentAdvice.applying(change,proposed:new,to:blocked)==nil)
    }
    @Test func extendedGraphPeriodKeepsCycleLift() throws {
        let p:Int64=259200
        let envelope=try #require(FourClockEnvelope.manual(258000,258100,100,200,period:p))
        #expect(envelope.toStart==259300 && envelope.toEnd==259400)
        #expect(!envelope.conflicts(trainStart:258000,trainEnd:100))
        #expect(envelope.conflicts(trainStart:258001,trainEnd:101))
    }
}
