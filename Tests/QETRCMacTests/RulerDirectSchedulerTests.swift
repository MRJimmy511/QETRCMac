import Foundation
import Testing
@testable import QETRCMac

struct RulerDirectSchedulerTests {
    let railway = Railway(name:"测试线路",stations:["甲","乙","丙","丁"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset))})
    let ruler = Ruler(name:"双向",intervals:[
        .init(from:"甲",to:"乙",runtime:100,startAllowance:10,stopAllowance:20),
        .init(from:"乙",to:"丙",runtime:200,startAllowance:11,stopAllowance:21),
        .init(from:"丙",to:"丁",runtime:300,startAllowance:12,stopAllowance:22),
        .init(from:"丁",to:"丙",runtime:310,startAllowance:30,stopAllowance:40),
        .init(from:"丙",to:"乙",runtime:210,startAllowance:31,stopAllowance:41),
        .init(from:"乙",to:"甲",runtime:110,startAllowance:32,stopAllowance:42)
    ])
    @Test func directAndStopping() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let direct=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        #expect(direct.map(\.arrivalTime.seconds)==[25200,25310,25510,25832])
        #expect(direct.map(\.business)==[true,false,false,true])
        #expect(direct.allSatisfy{!$0.hasStop})
        let local=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:["乙":30],periodHours:24)
        #expect(local[1].arrivalTime.seconds==25330 && local[1].departureTime.seconds==25360)
        #expect(local.last?.arrivalTime.seconds==25893)
        #expect(local.map(\.business)==[true,true,false,true])
        let up=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"丁",destination:"甲",departure:start,dwell:[:],periodHours:24)
        #expect(up.map(\.station)==["丁","丙","乙","甲"])
        #expect(up.last?.arrivalTime.seconds==25902)
    }
    @Test func rejectsUnknownAndMissing() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        #expect(throws:RulerDirectScheduler.Failure.self) { try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"不存在",destination:"丁",departure:start,dwell:[:],periodHours:24) }
        #expect(throws:RulerDirectScheduler.Failure.self) { try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:["不存在":10],periodHours:24) }
        var missing=ruler;missing.intervals.removeFirst()
        #expect(throws:RulerDirectScheduler.Failure.self) { try RulerDirectScheduler.generate(railway:railway,ruler:missing,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24) }
    }
    @Test func midnightAndDirectionMask() throws {
        let start=try #require(TrainTimeValue(hours:23,minutes:58))
        let result=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        #expect(result.last?.arrivalTime.seconds==512)
        var rail=railway;rail.stations[1].direction=1
        #expect(RulerDirectScheduler.route(railway:rail,origin:"丁",destination:"甲")==[3,2,0])
    }
    @Test func advicePreservesScheduleAndFindsBothDirections() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let table=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        let empty=DiagramDocument(title:"",railways:[railway],pages:[],trains:[])
        let clear=try #require(RulerDepartureAdvice.suggest(document:empty,railway:railway,table:table,gapSeconds:60))
        #expect(clear.originalFeasible)
        let occupied=Train(number:"G1",category:"G",origin:"甲",destination:"丁",color:.accentColor,stops:table)
        let full=DiagramDocument(title:"",railways:[railway],pages:[],trains:[occupied])
        let alternatives=try #require(RulerDepartureAdvice.suggest(document:full,railway:railway,table:table,gapSeconds:60))
        #expect(!alternatives.originalFeasible)
        #expect(alternatives.before == -60)
        #expect(alternatives.after == 60)
        let stopped=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:["乙":30],periodHours:24)
        #expect(RulerDepartureAdvice.dwellChanges(planned:table,actual:stopped,periodHours:24)==["乙：新增技术停车 30 秒"])
        #expect(RulerDepartureAdvice.runningChanges(planned:table,actual:stopped,periodHours:24).count==2)
    }

    @Test func verifiedLockedPlanRejectsOverlapAndPreservesAllStops() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let table=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:["乙":35],periodHours:24)
        let old=Train(number:"G1",category:"G",origin:"甲",destination:"丁",color:.accentColor,stops:table)
        let new=Train(number:"G2",category:"G",origin:"甲",destination:"丁",color:.accentColor,stops:table)
        let doc=DiagramDocument(title:"",railways:[railway],pages:[],trains:[old])
        let rule=RailwayHeadwayRules(trackingSeconds:60,stationClearanceSeconds:30)
        let result=try #require(RulerDepartureAdvice.verifiedSuggestion(document:doc,railway:railway,proposed:new,rule:rule))
        #expect(!result.originalFeasible)
        for offset in [result.before,result.after] {
            let delta=try #require(offset)
            let shifted=try #require(RulerDepartureAdvice.shift(table:table,by:delta,periodHours:24))
            #expect(RulerDepartureAdvice.dwellChanges(planned:table,actual:shifted,periodHours:24).isEmpty)
            #expect(RulerDepartureAdvice.runningChanges(planned:table,actual:shifted,periodHours:24).isEmpty)
            #expect(shifted[1].hasStop)
            #expect(!shifted[2].hasStop)
            #expect(shifted.first?.departureTime.seconds==25200+delta)
        }
        let tooShort=try #require(RulerDepartureAdvice.verifiedSuggestion(document:doc,railway:railway,proposed:new,rule:rule,windowSeconds:10))
        #expect(!tooShort.originalFeasible && tooShort.before==nil && tooShort.after==nil)
        #expect(doc.trains.map(\.id)==[old.id])
        #expect(doc.trains.first?.stops.map{ $0.departureTime.seconds }==table.map{ $0.departureTime.seconds })
    }

    @Test func searchContinuesBeyondCandidateRejectedByIndependentAudit() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let table=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        let doc=DiagramDocument(title:"",railways:[railway],pages:[],trains:[])
        let result=try #require(RulerDepartureAdvice.suggest(document:doc,railway:railway,table:table,gapSeconds:30,windowSeconds:120) { shifted in
            abs((shifted.first?.departureTime.seconds ?? 25200)-25200)>=17
        })
        #expect(!result.originalFeasible)
        #expect(result.before == -17 && result.after == 17)
    }
    @Test func rangeSearchUsesEarliestFeasibleAndNeverPrecedesWindow() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let table=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        let old=Train(number:"G1",category:"G",origin:"甲",destination:"丁",color:.accentColor,stops:table)
        let candidate=Train(number:"G2",category:"G",origin:"甲",destination:"丁",color:.accentColor,stops:table)
        let doc=DiagramDocument(title:"",railways:[railway],pages:[],trains:[old])
        let rule=RailwayHeadwayRules(trackingSeconds:60,stationClearanceSeconds:30)
        let found=try #require(RulerDepartureAdvice.verifiedSuggestion(document:doc,railway:railway,proposed:candidate,rule:rule,windowSeconds:180,forwardOnly:true))
        #expect(!found.originalFeasible && found.before == nil && found.after == 60)
        let exact=try #require(RulerDepartureAdvice.verifiedSuggestion(document:doc,railway:railway,proposed:candidate,rule:rule,windowSeconds:0))
        #expect(!exact.originalFeasible && exact.before == nil && exact.after == nil)
        let vacant=DiagramDocument(title:"",railways:[railway],pages:[],trains:[])
        let validExact=try #require(RulerDepartureAdvice.verifiedSuggestion(document:vacant,railway:railway,proposed:candidate,rule:rule,windowSeconds:0))
        #expect(validExact.originalFeasible && validExact.before == nil && validExact.after == nil)
        let none=try #require(RulerDepartureAdvice.verifiedSuggestion(document:doc,railway:railway,proposed:candidate,rule:rule,windowSeconds:59,forwardOnly:true))
        #expect(!none.originalFeasible && none.before == nil && none.after == nil)
    }
    @MainActor @Test func existingTrainRulerUsesSameAllowancesWithoutInventingDwell() throws {
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let first=TimetableStop(station:"甲",arrivalTime:.init(start),departureTime:.init(start),business:true,track:"1")
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丁",color:.accentColor,stops:[first])
        let workspace=DiagramWorkspace(document:.init(title:"",railways:[railway],pages:[],trains:[old]))
        workspace.applyRuler(ruler,to:old.id)
        let expected=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丁",departure:start,dwell:[:],periodHours:24)
        let result=try #require(workspace.document.trains.first)
        #expect(result.stops.map(\.arrivalTime.seconds)==expected.map(\.arrivalTime.seconds))
        #expect(result.stops.map(\.departureTime.seconds)==expected.map(\.departureTime.seconds))
        #expect(result.stops.allSatisfy{!$0.hasStop})
        #expect(result.stops.first?.track=="1")
        workspace.selectedTrainID=old.id
        workspace.greedyPlanSelectedTrain(using:ruler)
        #expect(workspace.document.trains.first?.stops==result.stops)
    }
}
