import Foundation
import Testing
@testable import QETRCMac

extension CPSATPaintPlannerTests {
    @Test func independentRuleBoundsAndPersistence() throws {
        for (t,c):(Int64,Int64) in [(90,120),(300,120),(120,300),(300,300),(1,3600),(3600,1)] {
            var r=rail()
            let rules=RailwayHeadwayRules(trackingSeconds:t,stationClearanceSeconds:c)
            #expect(rules.valid)
            r.headwayRules=rules
            let doc=request(r).document
            let restored=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(doc),fallbackName:"test")
            #expect(restored.railway.headwayRules==rules)
        }
        #expect(!RailwayHeadwayRules(trackingSeconds:0,stationClearanceSeconds:1).valid)
        #expect(!RailwayHeadwayRules(trackingSeconds:1,stationClearanceSeconds:3601).valid)
    }

    @Test func reverseClearanceAcrossMidnight() {
        var axis=GreedyEventAxis(period:86400,defaultGap:90)
        axis.headwayRules = .init(trackingSeconds:90,stationClearanceSeconds:300)
        axis.events[0]=[.init(line:1,time:86200,direction:0,position:1,append:false)]
        var other=GreedyEventAxis.Event(line:2,time:20,direction:0,position:2,append:false)
        #expect(axis.conflict(station:0,event:other,single:false) != nil)
        other.position=1
        #expect(axis.conflict(station:0,event:other,single:false) == nil)
        other.direction=1
        #expect(axis.conflict(station:0,event:other,single:true) != nil)
        #expect(axis.conflict(station:0,event:other,single:false) == nil)
    }

    @Test func passengerExtensionBudget() throws {
        var r=rail(single:true)
        let e=try #require(FourClockEnvelope.manual(25300,25400,25420,25520,period:86400))
        r.forbids=[.init(name:"综合维修",from:"乙",to:"丙",start:421,end:426,fourClock:e)]
        func solve(_ limit:Int64)->RulerPaintPlanner.Outcome {
            CPSATPaintPlanner.compute(request(r,budget:limit,durations:["乙":30]))
        }
        guard case .failure=solve(49),case .preview(let p)=solve(50) else {
            Issue.record("50 seconds extra required");return
        }
        #expect(p.train.stops[1].business)
        #expect(p.train.stops[1].departureTime.seconds==25400)
        #expect(p.technicalWaitSeconds==50 && p.totalAdjustment==50)
        #expect(p.newTrainChanges.first?.contains("+50") == true)
    }

    @Test func stoppedWithoutPlanAndZeroFallback() {
        let live=PaintProgress()
        var req=request(rail(),end:25300,budget:20)
        req.progress=live
        live.stop();live.stop()
        guard case .failure(let message)=CPSATPaintPlanner.preview(req) else{Issue.record("stopped");return}
        #expect(message.contains("暂无结果"))
        req.technicalWaitLimit=0
        guard case .preview(let red)=CPSATPaintPlanner.preview(req) else{Issue.record("missing warning");return}
        #expect(!red.canAdopt)
        #expect(live.verifiedCount==0)
    }

    @Test func verifiedCountAndStopping() async throws {
        let live=PaintProgress()
        var req=request(rail(),end:25400,budget:60)
        req.progress=live
        let worker=Task.detached { [req] in CPSATPaintPlanner.preview(req) }
        let deadline=ContinuousClock.now.advanced(by:.seconds(10))
        while live.verifiedCount==0 && ContinuousClock.now<deadline {
            try await Task.sleep(for:.milliseconds(2))
        }
        live.stop()
        guard case .preview(let p)=await worker.value else{Issue.record("lost incumbent");return}
        #expect(p.canAdopt && p.totalAdjustment==0)
        #expect(live.verifiedCount==1)
        live.finish()
        let final=live.summary
        try await Task.sleep(for:.milliseconds(1050))
        #expect(live.summary==final)
    }
}

extension CPSATPaintPlannerTests {
    @Test @MainActor func passengerExtensionAdoption() throws {
        var r=rail(single:true)
        let envelope=try #require(FourClockEnvelope.manual(25300,25400,25420,25520,period:86400))
        r.forbids=[.init(name:"综合维修",from:"乙",to:"丙",start:421,end:426,fourClock:envelope)]
        let w=DiagramWorkspace(document:request(r).document)
        let req=RulerPaintPlanner.Request(document:w.document,rail:r,ruler:r.rulers[0],documentID:w.session.documentID,revision:w.session.revision,number:"TEST",category:"快速",origin:"甲",destination:"丙",departure:"07:00:00",latestDeparture:"07:00:00",clock:try #require(TrainTimeValue(secondsSinceStart:25200)),rangeMode:false,avoidConflicts:true,searchLimit:0,durations:["乙":30],priority:.joint,technicalWaitLimit:50,maximumAdjustedTrains:0)
        guard case .preview(let p)=CPSATPaintPlanner.preview(req) else{Issue.record("no preview");return}
        #expect(w.document.trains.isEmpty)
        #expect(w.commitRulerPaint(p,paintRules:nil))
        w.undo()
        #expect(w.document.trains.isEmpty)
        #expect(!w.commitRulerPaint(p,paintRules:nil))
        w.redo()
        let doc=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(w.document),fallbackName:"test")
        let train=try #require(doc.trains.first)
        #expect(train.stops[1].business && train.stops[1].departureTime.seconds==25400)
    }

    @Test func timeoutDoesNotCertifyInfeasibility() {
        var req=request(rail(),budget:1)
        req.solveSeconds=1e-9
        guard case .failure(let reason)=CPSATPaintPlanner.preview(req) else{Issue.record("expired");return}
        #expect(reason.contains("暂无结果") && reason.contains("不等于全局无解"))
    }
}
