import Foundation
import Testing
@testable import QETRCMac

struct JointTechnicalWaitTests {
    @Test func oversizedBudgetKeepsAdmissibleSmallSeedPasses() throws {
        #expect(JointTechnicalWaitSearch.seedBudgets(0).isEmpty)
        #expect(JointTechnicalWaitSearch.seedBudgets(129)==[129])
        #expect(JointTechnicalWaitSearch.seedBudgets(1800)==[1800])
        #expect(JointTechnicalWaitSearch.seedBudgets(3600)==[1800,3600])
        #expect(JointTechnicalWaitSearch.seedBudgets(18000)==[1800,3600,18000])
        let names=(0..<70).map{"站"+String($0)}
        let ruler=Ruler(name:"长线",intervals:zip(names,names.dropFirst()).map {
            RulerInterval(from:$0,to:$1,runtime:120,startAllowance:10,stopAllowance:10)
        })
        var rail=Railway(name:"长线",stations:names.enumerated().map{
            Station(name:$0.element,kilometer:Double($0.offset),prevSingle:true)
        },rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        let clock=try #require(TrainTimeValue(secondsSinceStart:0))
        let doc=DiagramDocument(title:"全天",railways:[rail],pages:[],trains:[])
        let req=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:ruler,documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:names.first!,destination:names.last!,departure:"00:00:00",latestDeparture:"23:59:59",clock:clock,rangeMode:true,avoidConflicts:true,searchLimit:86399,durations:[:],priority:.joint,technicalWaitLimit:36000)
        let resolved=try RulerDirectScheduler.resolve(railway:rail,ruler:ruler,origin:req.origin,destination:req.destination)
        let table=try RulerDirectScheduler.generate(resolved,departure:clock,dwell:[:],periodHours:24)
        let train=Train(number:"FAST",category:"K",origin:req.origin,destination:req.destination,color:.blue,stops:table)
        let axis=try #require(GreedyEventAxis.build(document:doc,railway:rail,excluding:nil,defaultGap:30,constraints:[:],headwayRules:rail.headwayRules))
        let allowed=Set(1..<69)
        let end=try #require(table.last?.arrivalTime.clock)
        let baseline=try #require(clock.forwardWithinPeriod(to:end,periodHours:24))
        let large=SingleTrackSlots.seeds(req,resolved:resolved,train:train,axis:axis,allowed:allowed,budget:36000,baseline:baseline.seconds,goal:.feasible)
        #expect(large.isEmpty) // predecessor cap: 70 * (86400+36000+1360)
        let retained=JointTechnicalWaitSearch.seedBudgets(36000).flatMap {budget in
            SingleTrackSlots.seeds(req,resolved:resolved,train:train,axis:axis,allowed:allowed,budget:budget,baseline:baseline.seconds,goal:.feasible)
        }
        #expect(!retained.isEmpty)
        #expect(retained.contains(where:{$0.waits.values.reduce(0,+)<=1800}))
    }

    @Test func slotSearchRespectsDirectionalBypasses() {
        let rail=Railway(name:"分设",stations:[
            .init(name:"甲",kilometer:0), .init(name:"上行站",kilometer:1,direction:2),
            .init(name:"乙",kilometer:2,prevSingle:true), .init(name:"丙",kilometer:3,prevSingle:true)])
        #expect(!RulerDepartureAdvice.isSingle(rail,from:0,to:2))
        #expect(!RulerDepartureAdvice.isSingle(rail,from:2,to:1))
        #expect(!RulerDepartureAdvice.isSingle(rail,from:2,to:2))
        #expect(RulerDepartureAdvice.isSingle(rail,from:2,to:3))
        #expect(RulerDepartureAdvice.isSingle(rail,from:3,to:2))
    }

    @Test func stationOnlyPropagationFollowsActualTrainID() throws {
        let req=try input(limit:0,opposing:false)
        func service(_ name:String,_ a:String,_ b:String,_ first:Int64)->Train {
            func row(_ station:String,_ value:Int64)->TimetableStop {
                let t=TrainTimeValue(secondsSinceStart:value)!
                return .init(station:station,arrivalTime:.init(t),departureTime:.init(t))
            }
            return Train(number:name,category:"K",origin:a,destination:b,color:.blue,
                         stops:[row(a,first),row(b,first+120)])
        }
        let unrelated=service("重复","甲","乙",30000)
        let conflict=service("重复","甲","乙",25090)
        let proposed=service("FAST","乙","丙",25200)
        var doc=req.document
        doc.trains=[unrelated,conflict]
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:req.rail,
                                                                           proposed:proposed,maxAffected:1))
        #expect(plan.adjustments.map(\.trainID)==[conflict.id])
        #expect(plan.totalWait==20)
        let applied=try #require(ExistingTrainAdjustmentAdvice.applying(plan,proposed:proposed,to:doc))
        #expect(applied.trains[0].stops==unrelated.stops)
    }

    // In either direction, the opposing train passes station 1 at +240.
    // Our arrival is +140, so 130 seconds of non-business dwell gives
    // exactly the 30-second clearance. The booked stop is independent.
    @Test(arguments: [false,true])
    func longMeetAcrossMidnight(reverse:Bool) throws {
        let names=(0..<35).map { "站"+String($0) }
        let route=reverse ? Array(names.reversed()):names
        let legs=zip(names,names.dropFirst()).map {RulerInterval(from:$0,to:$1,runtime:120,startAllowance:10,stopAllowance:10)}
        let ruler=Ruler(name:"双向",intervals:legs,different:false)
        var rail=Railway(name:"单线",stations:names.enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:true)},rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        let clock=try #require(TrainTimeValue(hours:23,minutes:58))
        func row(_ i:Int,_ offset:Int64)->TimetableStop {
            let time=clock.shifted(bySeconds:offset,periodHours:24)!
            return .init(station:route[i],arrivalTime:.init(time),departureTime:.init(time))
        }
        let opposite=Train(number:"反向",category:"K",origin:route[2],destination:route[0],color:.blue,
                           stops:[row(2,100),row(1,240),row(0,380)])
        let doc=DiagramDocument(title:"单线",railways:[rail],pages:[],trains:[opposite])
        let request=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:ruler,documentID:UUID(),
            revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:route[0],destination:route[34],
            departure:"23:58:00",latestDeparture:"23:58:00",clock:clock,rangeMode:false,avoidConflicts:true,
            searchLimit:0,durations:[route[4]:77],priority:.joint,technicalWaitLimit:130)
        guard case .preview(let p)=RulerPaintPlanner.compute(request) else {Issue.record("missing exact-boundary meet");return}
        let stops=p.train.stops
        #expect(stops.map(\.station)==route)
        #expect(p.technicalWaitSeconds==130 && p.totalAdjustment==150 && p.adjustment==nil)
        #expect(stops[1].arrivalTime.seconds==20 && stops[1].departureTime.seconds==150 && !stops[1].business)
        #expect(stops[4].arrivalTime.seconds==530 && stops[4].departureTime.seconds==607 && stops[4].business)
        #expect(p.same+p.opposite+p.pending==0)

        // With one second less budget, an exact solution must adjust an
        // existing service as well. No rounding up or changing the booking.
        var frozen=request
        frozen.maximumAdjustedTrains=0
        guard case .preview(let noChanges)=RulerPaintPlanner.compute(frozen) else {Issue.record("cap zero should permit legal technical wait");return}
        #expect(noChanges.adjustment==nil && noChanges.technicalWaitSeconds==130)
        frozen.technicalWaitLimit=129
        guard case .failure = RulerPaintPlanner.compute(frozen) else {Issue.record("cap zero allowed an illegal plan");return}
        var tight=request
        tight.maximumAdjustedTrains=1
        tight.technicalWaitLimit=129
        guard case .preview(let mixed)=RulerPaintPlanner.compute(tight) else {Issue.record("missing mixed meet");return}
        #expect(mixed.technicalWaitSeconds<=129 && mixed.adjustment != nil)
        #expect(mixed.technicalWaitSeconds>0 && mixed.totalAdjustment==150)
        #expect(mixed.same+mixed.opposite+mixed.pending==0)
        let booked=mixed.train.stops[4]
        let a=try #require(booked.arrivalTime.clock), d=try #require(booked.departureTime.clock)
        #expect(booked.business && a.forwardWithinPeriod(to:d,periodHours:24)?.seconds==77)
        let plan=try #require(mixed.adjustment)
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:mixed.train,to:doc) != nil)
    }

    @Test func largeTechnicalWaitBudgetIsOptionalAndUnlimitedHours() throws {
        #expect(TechnicalWaitBudget.parse("05:00:00") == 18_000)
        #expect(TechnicalWaitBudget.parse("100:05:09") == 360_309)
        #expect(TechnicalWaitBudget.display(360_309) == "100:05:09")
        #expect(TechnicalWaitBudget.parse("00:60:00") == nil)
        #expect(TechnicalWaitBudget.parse("-1:00:00") == nil)
        #expect(TechnicalWaitBudget.parse("9223372036854775807:00:00") == nil)
        let req = try input(limit: 360_309, opposing: false)
        guard case .preview(let p) = RulerPaintPlanner.compute(req) else { Issue.record("unused large budget must not invalidate a feasible journey"); return }
        #expect(p.technicalWaitSeconds == 0 && p.totalAdjustment == 0)
    }

    func input(limit:Int64,opposing:Bool = true) throws -> RulerPaintPlanner.Request {
        let ruler=Ruler(name:"K",intervals:[.init(from:"甲",to:"乙",runtime:120,startAllowance:10,stopAllowance:10),.init(from:"乙",to:"丙",runtime:120,startAllowance:10,stopAllowance:10)])
        var rail=Railway(name:"测试",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:true),.init(name:"丙",kilometer:2,prevSingle:true)],rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        let clock=try #require(TrainTimeValue(hours:7,minutes:0))
        func row(_ name:String,_ value:Int64)->TimetableStop {
            let time=TrainTimeValue(secondsSinceStart:value)!
            return .init(station:name,arrivalTime:.init(time),departureTime:.init(time))
        }
        let local=Train(number:"OLD",category:"K",origin:"丙",destination:"甲",color:.blue,stops:[row("丙",25300),row("乙",25440),row("甲",25580)])
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:opposing ? [local]:[])
        return .init(document:doc,rail:rail,ruler:ruler,documentID:UUID(),revision:.init(stateID:.init(),generation:1),number:"FAST",category:"K",origin:"甲",destination:"丙",departure:"07:00:00",latestDeparture:"07:00:00",clock:clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:limit)
    }
    @Test func zeroBudgetNeverIntroducesTechnicalDwell() throws {
        let req=try input(limit:0)
        let result=RulerPaintPlanner.compute(req)
        if case .preview(let p)=result {
            #expect(p.technicalWaitSeconds==0)
            #expect(!p.train.stops[1].hasStop)
            #expect(p.adjustment != nil)
            #expect(p.same+p.opposite+p.pending==0)
        }
        #expect(req.document.trains.count==1)
    }
    @Test func opposingMeetCanUseBudgetAndNeverFabricatesPassengerStop() throws {
        let req=try input(limit:180)
        let result=RulerPaintPlanner.compute(req)
        guard case .preview(let p)=result else{Issue.record("joint should find compliant plan: \(result)");return}
        #expect(p.technicalWaitSeconds<=180)
        #expect(p.train.stops[1].business==false)
        #expect(p.same+p.opposite+p.pending==0)
        #expect(p.duration == 260+p.newTrainAdjustmentCost)
        #expect(p.technicalWaitSeconds>0)
        #expect(p.train.stops[1].hasStop)
        let direct=try RulerDirectScheduler.generate(railway:req.rail,ruler:req.ruler,origin:"甲",destination:"丙",departure:req.clock,dwell:["乙":p.technicalWaitSeconds],periodHours:24)
        #expect(p.train.stops.map(\.departureTime.seconds)==direct.map(\.departureTime.seconds))
        #expect(p.train.stops.map(\.arrivalTime.seconds)==direct.map(\.arrivalTime.seconds))
        let old=req.document.trains[0]
        #expect(req.document.trains.count==1 && req.document.trains[0].stops==old.stops)
    }
    @Test func emptyGraphDoesNotSpendWaitBudget() throws {
        let req=try input(limit:3600,opposing:false)
        guard case .preview(let p)=RulerPaintPlanner.compute(req) else{Issue.record("empty graph should be feasible");return}
        #expect(p.technicalWaitSeconds==0 && p.totalAdjustment==0 && p.duration==260)
    }
    @Test func combinedWaitingAndExistingTrainMovementShareOneObjective() throws {
        let input=try input(limit:180)
        var doc=input.document
        func row(_ name:String,_ sec:Int64)->TimetableStop {
            let time=TrainTimeValue(secondsSinceStart:sec)!
            return .init(station:name,arrivalTime:.init(time),departureTime:.init(time))
        }
        doc.trains.append(Train(number:"SHORT",category:"K",origin:"甲",destination:"乙",color:.blue,stops:[row("甲",25200),row("乙",25330)]))
        let request=RulerPaintPlanner.Request(document:doc,rail:input.rail,ruler:input.ruler,documentID:input.documentID,revision:input.revision,number:input.number,category:input.category,origin:input.origin,destination:input.destination,departure:input.departure,latestDeparture:input.latestDeparture,clock:input.clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:180)
        guard case .preview(let p)=RulerPaintPlanner.compute(request) else {Issue.record("mixed case must be feasible");return}
        #expect(p.technicalWaitSeconds>0 && p.technicalWaitSeconds<=180)
        #expect(p.adjustment != nil)
        #expect(p.totalAdjustment==p.newTrainAdjustmentCost+(p.adjustment?.totalWait ?? 0))
        let adopted=try #require(p.adjustment.flatMap{ExistingTrainAdjustmentAdvice.applying($0,proposed:p.train,to:doc)})
        #expect(adopted.trains.count==3)
        #expect(p.same+p.opposite+p.pending==0)
    }
    @Test func referenceSeedHasExplicitWorkBudget() throws {
        let req = try input(limit: 180, opposing: false)
        let engineRequest = GreedyPaintEngine.Request(railway:req.rail,ruler:req.ruler,direction:0,start:0,end:2,anchor:0,anchorTime:req.clock,localStarting:true,localTerminal:true,maxIterations:1)
        let engine = try #require(GreedyPaintEngine(document:req.document,request:engineRequest))
        let result = engine.paint()
        #expect(result.status == .noSpace && result.iterations == 1)
    }
    @Test func longSingleTrackUsesIterativeSearchWithoutStackOverflow() throws {
        let names=(0..<70).map{"站"+String($0)}
        let nodes=zip(names,names.dropFirst()).map {RulerInterval(from:$0.0,to:$0.1,runtime:120,startAllowance:10,stopAllowance:10)}
        let ruler=Ruler(name:"长线",intervals:nodes)
        var rail=Railway(name:"长线",stations:names.enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:true)},rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        let clock=try #require(TrainTimeValue(hours:7,minutes:0))
        func row(_ i:Int,_ sec:Int64)->TimetableStop {
            let time=TrainTimeValue(secondsSinceStart:sec)!
            return .init(station:names[i],arrivalTime:.init(time),departureTime:.init(time))
        }
        let t=25200+Int64(35*120)+10
        let opposite=Train(number:"OLD",category:"K",origin:names[36],destination:names[34],color:.blue,stops:[row(36,t-30),row(35,t+100),row(34,t+230)])
        let doc=DiagramDocument(title:"长线",railways:[rail],pages:[],trains:[opposite])
        let req=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:ruler,documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:names.first!,destination:names.last!,departure:"07:00:00",latestDeparture:"07:00:00",clock:clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:180)
        guard case .preview(let result)=RulerPaintPlanner.compute(req) else{Issue.record("long single-track case failed");return}
        #expect(result.train.stops.count==70)
        #expect(result.technicalWaitSeconds<=180 && result.same+result.opposite+result.pending==0)
        #expect(result.totalAdjustment>0)
    }
}
