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
}
