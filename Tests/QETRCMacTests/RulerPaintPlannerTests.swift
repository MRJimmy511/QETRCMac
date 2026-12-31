import Foundation
import Testing
@testable import QETRCMac

struct RulerPaintPlannerTests {
    private func request() throws -> RulerPaintPlanner.Request {
        let ruler=Ruler(name:"标尺",intervals:[.init(from:"甲",to:"乙",runtime:120,startAllowance:10,stopAllowance:10),.init(from:"乙",to:"丙",runtime:120,startAllowance:10,stopAllowance:10)])
        var rail=Railway(name:"测试",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:false),.init(name:"丙",kilometer:2,prevSingle:false)],rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        rail.stations[1].allowsOvertaking=false
        let clock=try #require(TrainTimeValue(hours:7,minutes:0))
        let stops=try RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:"甲",destination:"丙",departure:clock,dwell:[:],periodHours:24)
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,stops:stops)
        let document=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[old])
        return .init(document:document,rail:rail,ruler:ruler,documentID:UUID(),revision:.init(stateID:.init(),generation:1),number:"S2",category:"S",origin:"甲",destination:"丙",departure:"07:00:00",latestDeparture:"07:02:00",clock:clock,rangeMode:true,avoidConflicts:true,searchLimit:120,durations:[:])
    }
    @Test func workerUsesSnapshotAndPreservesAllExistingTrains() async throws {
        let input=try request()
        let original=input.document.trains[0].stops
        let result=await Task.detached {RulerPaintPlanner.compute(input)}.value
        guard case .preview(let p)=result else {Issue.record("expected conflict-free preview");return}
        #expect(p.train.stops.first?.departureTime.seconds==25230)
        #expect(p.duration==260 && p.adjustment==nil)
        #expect(p.same==0 && p.opposite==0 && p.pending==0)
        #expect(input.document.trains.count==1 && input.document.trains[0].stops==original)
        #expect(p.revision==input.revision && p.docID==input.documentID)
    }
    @Test func cancelledWorkerDoesNotProduceAdoptablePreview() async throws {
        let input=try request()
        let task=Task.detached {try? await Task.sleep(for:.seconds(1));return RulerPaintPlanner.compute(input)}
        task.cancel()
        if case .cancelled=await task.value {} else {Issue.record("cancelled search must discard results")}
    }
    @Test func cachedAxisAndFullBindingProduceSameDiagnostics() throws {
        let input=try request()
        let rail=input.rail,doc=input.document,original=doc.trains[0]
        var second=Train(number:"S2",category:"S",origin:"甲",destination:"丙",color:.blue,stops:original.stops)
        second.stops=RulerDepartureAdvice.shift(table:second.stops,by:10,periodHours:24)!
        var trial=doc;trial.trains.append(second)
        let bindings=TrainRailwayBinding.bind(document:trial)
        let fresh=try #require(DiagramAnalysis.configuredHeadwayConflicts(in:trial,railway:rail,focusing:second.id))
        let axis=try #require(GreedyEventAxis.build(document:trial,railway:rail,excluding:nil,defaultGap:30,constraints:[:],headwayRules:rail.headwayRules,bindings:bindings))
        let cached=DiagramAnalysis.configuredHeadwayConflicts(axis:axis,railway:rail,focusing:second.id)
        #expect(fresh.map(\.message).sorted()==cached.map(\.message).sorted())
        let direct=DiagramAnalysis.runningLineConflicts(in:trial,focusing:second.id)
        let memo=RunningLineInput(trial,bindings:bindings).analyze(focusingIDs:[second.id])
        #expect(direct.count==memo.count && direct.bufferViolations==memo.bufferViolations)
        #expect(StationOperationPolicy.violations(document:trial,railway:rail,table:second.stops,excluding:second.id)==StationOperationPolicy.violations(axis:axis,railway:rail,table:second.stops,excluding:second.id))
    }
    @Test func priorityProtectsEitherExistingGraphOrNewTrain() throws {
        let input=try request()
        func fixed(_ p:RulerPaintPlanner.Priority)->RulerPaintPlanner.Request {
            .init(document:input.document,rail:input.rail,ruler:input.ruler,documentID:input.documentID,revision:input.revision,number:input.number,category:input.category,origin:input.origin,destination:input.destination,departure:input.departure,latestDeparture:input.departure,clock:input.clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:p)
        }
        if case .failure(let reason)=RulerPaintPlanner.compute(fixed(.originalGraph)) {#expect(reason.contains("原图优先"))} else {Issue.record("existing train should not be changed in original-graph mode")}
        let new=RulerPaintPlanner.compute(fixed(.newTrain))
        guard case .preview(let plan)=new else{Issue.record("new-train priority should adjust old train");return}
        #expect(plan.departureShift==0 && plan.duration==260 && plan.newTrainChanges.isEmpty && plan.adjustment != nil)
        #expect(input.document.trains.count==1)
        let adopted=try #require(plan.adjustment.flatMap{ExistingTrainAdjustmentAdvice.applying($0,proposed:plan.train,to:input.document)})
        #expect(adopted.trains.count==2)
        let original=RulerPaintPlanner.compute(input)
        guard case .preview(let protected)=original else{Issue.record("expected in-range shift with original graph preserved");return}
        #expect(protected.departureShift==30 && protected.adjustment==nil && protected.newTrainChanges.isEmpty)
    }

    @Test func originalGraphModeCanUseLegacyTechnicalWaiting() throws {
        let input=try request()
        var rail=input.rail;rail.stations[1].allowsOvertaking=true
        func stop(_ name:String,_ t:Int64)->TimetableStop {.init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:t)!),departureTime:.init(TrainTimeValue(secondsSinceStart:t)!))}
        let old=Train(number:"LOCAL",category:"S",origin:"甲",destination:"丙",color:.blue,stops:[stop("甲",25000),stop("乙",25230),stop("丙",25460)])
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[old])
        let fixed=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:input.ruler,documentID:input.documentID,revision:input.revision,number:"FAST",category:"S",origin:"甲",destination:"丙",departure:"07:00:00",latestDeparture:"07:00:00",clock:input.clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.originalGraph)
        guard case .failure=RulerPaintPlanner.compute(fixed) else{Issue.record("legacy waiting exceeded zero budget");return}
        var allowed=fixed
        allowed.technicalWaitLimit=3600
        let result=RulerPaintPlanner.compute(allowed)
        guard case .preview(let p)=result else{Issue.record("legacy waiting should be available: \(result)");return}
        #expect(p.technicalWaitSeconds>0 && p.technicalWaitSeconds<=3600)
        #expect(p.newTrainAdjustmentCost>0)
        #expect(p.adjustment==nil && p.departureShift==0)
        #expect(!p.newTrainChanges.isEmpty && p.train.stops[1].hasStop && !p.train.stops[1].business)
        #expect(p.same==0 && p.opposite==0 && p.pending==0)
        #expect(doc.trains[0].stops==old.stops)
    }

}
