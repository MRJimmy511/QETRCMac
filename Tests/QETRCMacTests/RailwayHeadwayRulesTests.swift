import Foundation
import Testing
@testable import QETRCMac

struct RailwayHeadwayRulesTests {
    @Test func metroRuleUsesIndependentClearanceAndTracking() {
        let rule=RailwayHeadwayRules.highDensityMetro
        let departure=GreedyEventAxis.Event(line:1,time:0,direction:0,position:2,append:true)
        let arrival=GreedyEventAxis.Event(line:2,time:30,direction:0,position:1,append:true)
        var follow=departure;follow.line=2
        #expect(rule.minimum(departure,arrival,single:false)==30)
        #expect(rule.minimum(departure,follow,single:false)==90)
        follow.direction=1
        #expect(rule.minimum(departure,follow,single:false)==nil)
        #expect(rule.minimum(departure,follow,single:true)==30)
        let axis=GreedyEventAxis(period:86400,defaultGap:360,headwayRules:rule)
        #expect(axis.minimum(departure,arrival,single:false)==30)
    }

    @Test func configuredRuleRoundTripsAndWarnsOnlySameDirection() throws {
        var rail=Railway(name:"测试地铁",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:false),.init(name:"丙",kilometer:2,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        let r=Ruler(name:"标尺",intervals:[
            .init(from:"甲",to:"乙",runtime:240,startAllowance:0,stopAllowance:0),
            .init(from:"乙",to:"丙",runtime:240,startAllowance:0,stopAllowance:0),
            .init(from:"丙",to:"乙",runtime:240,startAllowance:0,stopAllowance:0),
            .init(from:"乙",to:"甲",runtime:240,startAllowance:0,stopAllowance:0)])
        let a=try #require(TrainTimeValue(hours:7,minutes:0)),b=try #require(a.shifted(bySeconds:60,periodHours:24))
        func train(_ name:String,_ start:String,_ end:String,_ time:TrainTimeValue) throws->Train {
            Train(number:name,category:"S",origin:start,destination:end,color:.blue,stops:try RulerDirectScheduler.generate(railway:rail,ruler:r,origin:start,destination:end,departure:time,dwell:[:],periodHours:24))
        }
        let d=try DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[train("S1","甲","丙",a),train("S2","甲","丙",b),train("S3","丙","甲",a)])
        let warnings=try #require(DiagramAnalysis.configuredHeadwayConflicts(in:d,railway:rail))
        #expect(!warnings.isEmpty)
        #expect(warnings.allSatisfy{$0.firstTrain != "S3" && $0.secondTrain != "S3" && $0.requiredGapSeconds==90 && $0.gapSeconds==60})
        let reopened=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(d),fallbackName:"测试")
        #expect(reopened.railways[0].headwayRules == .highDensityMetro)
    }
    @Test func stationAlarmFollowsConfiguredClearance() {
        let a=Conflict(kind:.station,location:"甲",firstTrain:"S1",secondTrain:"S2",gapSeconds:29,requiredGapSeconds:30)
        let b=Conflict(kind:.station,location:"甲",firstTrain:"S1",secondTrain:"S2",gapSeconds:30,requiredGapSeconds:30)
        let custom=Conflict(kind:.station,location:"甲",firstTrain:"S1",secondTrain:"S2",gapSeconds:40,requiredGapSeconds:45)
        let c=Conflict(kind:.interval,location:"甲",firstTrain:"S1",secondTrain:"S2",gapSeconds:29,requiredGapSeconds:90)
        #expect(a.stationGapAlarm)
        #expect(!b.stationGapAlarm)
        #expect(custom.stationGapAlarm)
        #expect(!c.stationGapAlarm)
    }

    @MainActor @Test func paintAndDiagnosisSharePersistedRules() throws {
        let workspace=DiagramWorkspace(document:.preview)
        let rail=workspace.activeRailway
        let custom=RailwayHeadwayRules(trackingSeconds:30,stationClearanceSeconds:30)
        let initialRevision=workspace.session.revision
        #expect(workspace.synchronizePaintHeadwayRules(railwayID:rail.id,rules:custom))
        #expect(workspace.activeRailway.headwayRules==custom)
        #expect(workspace.session.revision != initialRevision)
        let revised=workspace.session.revision
        #expect(workspace.synchronizePaintHeadwayRules(railwayID:rail.id,rules:custom))
        #expect(workspace.session.revision==revised)
        #expect(!workspace.synchronizePaintHeadwayRules(railwayID:rail.id,rules:.init(trackingSeconds:20,stationClearanceSeconds:30)))
        #expect(workspace.activeRailway.headwayRules==custom)
        let restored=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document),fallbackName:"测试")
        #expect(restored.railways.first(where:{$0.id==rail.id})?.headwayRules==custom || restored.railways.first?.headwayRules==custom)
        workspace.setRailwayHeadwayRules(railwayID:rail.id,rules:.highDensityMetro)
        #expect(workspace.activeRailway.headwayRules == .highDensityMetro)
    }
}
