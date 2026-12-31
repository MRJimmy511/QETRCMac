import Foundation
import Testing
@testable import QETRCMac

struct CPSATPaintPlannerTests {
    func rail(single:Bool=false)->Railway {
        var rail=Railway(name:"测试",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:single),.init(name:"丙",kilometer:2,prevSingle:single)],rulers:[.init(name:"K",intervals:[.init(from:"甲",to:"乙",runtime:120,startAllowance:0,stopAllowance:0),.init(from:"乙",to:"丙",runtime:120,startAllowance:0,stopAllowance:0)],different:false)])
        rail.headwayRules = .init(trackingSeconds:90,stationClearanceSeconds:30);return rail
    }
    func request(_ rail:Railway,_ trains:[Train]=[],start:Int64=25200,end:Int64=25200,budget:Int64=0,cap:Int=0,durations:[String:Int64]=[:])->RulerPaintPlanner.Request {
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:trains)
        return .init(document:doc,rail:rail,ruler:rail.rulers[0],documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:"甲",destination:"丙",departure:TrainTimeCalculations.display(start),latestDeparture:TrainTimeCalculations.display(end),clock:TrainTimeValue(secondsSinceStart:start)!,rangeMode:start != end,avoidConflicts:true,searchLimit:Int((end-start+86400)%86400),durations:durations,priority:.joint,technicalWaitLimit:budget,maximumAdjustedTrains:cap)
    }
    @Test(.enabled(if:CPSATProcess.helper() != nil)) func bothZeroAndWindowWithRealSolver() throws {
        let rail=rail(), req=request(rail,start:25200,end:25260)
        guard case .preview(let p)=CPSATPaintPlanner.compute(req) else{Issue.record("empty graph not feasible");return}
        #expect(p.departureShift==0 && p.technicalWaitSeconds==0 && p.adjustment==nil && p.duration==240 && p.totalAdjustment==0)
        #expect(p.advice.contains("CP-SAT"))
    }
    @Test(.enabled(if:CPSATProcess.helper() != nil)) func exactCapAndFrozenGraph() throws {
        let rail=rail();let table=try RulerDirectScheduler.generate(railway:rail,ruler:rail.rulers[0],origin:"甲",destination:"丙",departure:TrainTimeValue(secondsSinceStart:25200)!,dwell:[:],periodHours:24)
        let old=Train(number:"OLD",category:"K",origin:"甲",destination:"丙",color:.blue,stops:table)
        guard case .failure=CPSATPaintPlanner.compute(request(rail,[old])) else {Issue.record("cap0 must freeze conflicting existing train");return}
        guard case .preview(let p)=CPSATPaintPlanner.compute(request(rail,[old],cap:1)) else{Issue.record("cap1 should permit old whole shift");return}
        #expect(p.adjustment?.affectedCount==1 && p.totalAdjustment==90 && p.technicalWaitSeconds==0 && p.departureShift==0)
        let doc=request(rail,[old]).document
        #expect(p.adjustment.flatMap{ExistingTrainAdjustmentAdvice.applying($0,proposed:p.train,to:doc)} != nil)
        #expect(doc.trains[0].stops==old.stops)
    }
    @Test(.enabled(if:CPSATProcess.helper() != nil)) func fourClockTechnicalWaitExactAndBookedDwell() throws {
        var rail=rail(single:true)
        let e=try #require(FourClockEnvelope.manual(25300,25400,25420,25520,period:86400))
        let f=try #require(e.conservativeQt)
        rail.forbids=[.init(name:"综合维修",from:"乙",to:"丙",start:Int(f.begin/60),end:Int(f.end/60),fourClock:e)]
        guard case .failure=CPSATPaintPlanner.compute(request(rail,budget:79)) else{Issue.record("79 sec budget accepted illegally");return}
        guard case .preview(let p)=CPSATPaintPlanner.compute(request(rail,budget:80)) else{Issue.record("80 sec budget must be feasible");return}
        #expect(p.technicalWaitSeconds==80 && p.train.stops[1].departureTime.seconds==25400 && !p.train.stops[1].business)
        let req=request(rail,budget:100,durations:["乙":80])
        guard case .preview(let booked)=CPSATPaintPlanner.compute(req) else{Issue.record("booked dwell must remain feasible");return}
        #expect(booked.technicalWaitSeconds==0 && booked.train.stops[1].business && booked.train.stops[1].departureTime.seconds==25400)
    }
    @Test(.enabled(if:CPSATProcess.helper() != nil)) func cancelledWorkerDoesNotProducePreview() async {
        let req=request(rail())
        let task=Task.detached{try? await Task.sleep(for:.milliseconds(50));return CPSATPaintPlanner.compute(req)}
        task.cancel()
        guard case .cancelled=await task.value else{Issue.record("cancelled worker must not preview");return}
    }
}

extension CPSATPaintPlannerTests {
    @Test func mergedConflictDomainsPreserveExactSeparation() {
        let ranges:[ClosedRange<Int64>] = [4...8, -8 ... -6, 1...3, 2...5, 10...14]
        let domain=CPSATPaintPlanner.allowedOffsets(excluding:ranges,limit:12)
        #expect(domain == [-12,-9,-5,0,9,9])
        for d in Int64(-12)...12 {
            let allowed=stride(from:0,to:domain.count,by:2).contains{domain[$0]<=d && d<=domain[$0+1]}
            #expect(allowed == !ranges.contains{$0.contains(d)})
        }
        #expect(CPSATPaintPlanner.allowedOffsets(excluding:[-20...20],limit:12).isEmpty)
    }

    @Test func searchBudgetRespectsGlobalDeadline() {
        let small=CPSATPaintPlanner.searchSlice(remaining:100,constraints:100,expanded:false,hasPlan:false)
        let large=CPSATPaintPlanner.searchSlice(remaining:100,constraints:40000,expanded:true,hasPlan:false)
        #expect(large>small && large<=100)
        #expect(CPSATPaintPlanner.searchSlice(remaining:1,constraints:40000,expanded:true,hasPlan:true)<=1)
        #expect(CPSATPaintPlanner.searchSlice(remaining:100,constraints:40000,expanded:true,hasPlan:true)<large)
    }
}

extension CPSATPaintPlannerTests {
    @Test func independentTechnicalHaltRecheck() throws {
        var r=rail(single:true)
        r.rulers[0].intervals[0].stopAllowance=20
        r.rulers[0].intervals[1].startAllowance=30
        let ruler=r.rulers[0]
        func train(_ number:String,_ time:Int64,_ wait:Int64) throws -> Train {
            var stops=try RulerDirectScheduler.generate(railway:r,ruler:ruler,origin:"甲",destination:"丙",departure:TrainTimeValue(secondsSinceStart:time)!,dwell:["乙":wait],periodHours:24)
            stops[1].business=false
            return Train(number:number,category:"K",origin:"甲",destination:"丙",color:.blue,stops:stops)
        }
        let old=try train("old",86260,0), adjusted=try train("copy",86260,60)
        let new=try train("new",25200,0)
        let doc=request(r,[old]).document
        let suggestion=ExistingTrainAdjustmentAdvice.Suggestion(train:"old",trainID:old.id,originalStops:old.stops,adjustedStops:adjusted.stops,station:"乙",waitSeconds:110,prefixShiftSeconds:0,oldDeparture:86380,newDeparture:60,jointOffsets:[0,110],extraStops:[1:.init(start:30,stop:20)])
        var plan=ExistingTrainAdjustmentAdvice.Plan(adjustments:[suggestion])
        func adopt()->DiagramDocument? {ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:doc)}
        #expect(adopt()==nil)
        plan.stopContext = .init(railwayID:r.id,intervals:ruler.intervals,different:false,remaining:60)
        #expect(adopt()?.trains.first?.stops==adjusted.stops)
        #expect(plan.totalWait==110)
        plan.stopContext = .init(railwayID:r.id,intervals:ruler.intervals,different:false,remaining:59)
        #expect(adopt()==nil)
        r.stations[1].allowsMeeting=false
        r.stations[1].allowsOvertaking=false
        var cache=[ExistingTrainAdjustmentAdvice.LegKey:RulerInterval?]()
        let graph=TrainRailwayBinding.bind(document:doc)
        #expect(ExistingTrainAdjustmentAdvice.eligibleStops(old,graph.trains[old.id],r,ruler,cache:&cache).isEmpty)
    }
}

extension CPSATPaintPlannerTests {
    @Test(.enabled(if:CPSATProcess.helper() != nil)) func existingTrainCanMeetByAddingOneTechnicalStop() throws {
        var r=rail(single:true)
        r.rulers[0].intervals[1].stopAllowance=10
        r.rulers[0].intervals[0].startAllowance=10
        let stops=try RulerDirectScheduler.generate(railway:r,ruler:r.rulers[0],origin:"丙",destination:"甲",departure:TrainTimeValue(secondsSinceStart:25140)!,dwell:[:],periodHours:24)
        let old=Train(number:"old",category:"K",origin:"丙",destination:"甲",color:.blue,stops:stops)
        let req=request(r,[old],budget:150,cap:1)
        guard case .preview(let preview)=CPSATPaintPlanner.compute(req) else {Issue.record("expected verified meeting");return}
        let plan=try #require(preview.adjustment)
        let row=try #require(plan.adjustments.first?.adjustedStops[1])
        #expect(plan.affectedCount==1 && row.hasStop && !row.business)
        #expect(plan.adjustments.first?.extraStops[1] == .init(start:10,stop:10))
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:preview.train,to:req.document) != nil)
        #expect(req.document.trains[0].stops==stops)
    }
}

extension CPSATPaintPlannerTests {
    @Test func sharedClockAndUnlimitedSearch() {
        let now = ContinuousClock.now
        let finite = PaintSearchBudget(seconds:120,start:now)
        #expect(finite.remaining(at:now.advanced(by:.seconds(95))) == 25)
        #expect(finite.remaining(at:now.advanced(by:.seconds(121))) == 0)
        #expect(PaintSearchBudget(seconds:nil).remaining().isInfinite)
        #expect(PaintSearchBudget.parseMinutes("0.5")==30)
        #expect(PaintSearchBudget.parseMinutes("60000")==3600000)
        for input in ["0","-1","nan","inf",""] { #expect(PaintSearchBudget.parseMinutes(input)==nil) }
    }

    @Test func onlyCertifiedGapAndCumulativeProgress() {
        #expect(PaintSearchBudget.reachedGap(cost:100,globalLowerBound:95))
        #expect(!PaintSearchBudget.reachedGap(cost:100,globalLowerBound:94))
        #expect(!PaintSearchBudget.reachedGap(cost:100,globalLowerBound:nil))
        let now = ContinuousClock.now
        var t = PaintSearchBudget(seconds:nil,start:now)
        t.verified(1000,constraints:0,at:now)
        t.verified(995,constraints:0,at:now.advanced(by:.seconds(10)))
        #expect(t.remaining(at:now.advanced(by:.seconds(29)))==1)
        t.verified(990,constraints:0,at:now.advanced(by:.seconds(20)))
        #expect(t.remaining(at:now.advanced(by:.seconds(31)))==19)
        #expect(t.remaining(at:now.advanced(by:.seconds(50)))==0)
    }

    @Test func expiryNeverClaimsInfeasibility() {
        var req=request(rail())
        req.solveSeconds=1e-10
        guard case .failure(let message)=CPSATPaintPlanner.compute(req) else {Issue.record("deadline");return}
        #expect(message.contains("暂无结果"))
        #expect(message.contains("不等于全局无解"))
    }

    @Test func unlimitedMidnightDeparture() {
        var req=request(rail(),start:86399,end:60)
        req.solveSeconds=nil
        guard case .preview(let p)=CPSATPaintPlanner.compute(req) else {Issue.record("no verified preview");return}
        #expect(p.duration==240)
        #expect(p.totalAdjustment==0)
    }

    @Test func fileMenuPreservesTransferCommands() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf:root.appendingPathComponent("Sources/QETRCMac/App/QETRCMacApp.swift"),encoding:.utf8)
        let file = try #require(source.components(separatedBy:"CommandGroup(after: .saveItem)").last?.components(separatedBy:"CommandGroup(replacing: .undoRedo)").first)
        for cmd in ["isImporting","importRailways","importTrainsFromDiagram","importTimetableCSV","importTrainInfoCSV","importTRF","importStationCSV","importRulerCSV","exportTimetableCSV","exportTrainInfoCSV","exportStationCSV","exportEventCSV","exportIntervalCountCSV","exportRulerCSV","exportActivePage","exportActiveRailway","exportTRC","exportPagedDiagramPDF","printDiagram(pagination:.tileVertically)","printDiagram()","printDiagram(scope:.currentView)"] {
            #expect(file.contains("workspace?."+cmd))
        }
        for scope in ["fullPage","currentView"] {
            for format in ["PNG","PDF"] {
                #expect(file.contains("exportDiagram"+format+"(scope:."+scope+")"))
            }
        }
        #expect(!source.contains("CommandMenu(\"导入与导出\")"))
    }
}
