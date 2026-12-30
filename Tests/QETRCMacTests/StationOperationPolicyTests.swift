import Foundation
import Testing
@testable import QETRCMac

struct StationOperationPolicyTests {
    let rail=Railway(name:"测试",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1),Station(name:"丙",kilometer:2)])
    let ruler=Ruler(name:"测试标尺",intervals:[.init(from:"甲",to:"乙",runtime:180,startAllowance:0,stopAllowance:0),.init(from:"乙",to:"丙",runtime:180,startAllowance:0,stopAllowance:0)])

    @Test func independentPermissionsAndPersistence() throws {
        var railway=rail
        #expect(railway.stations[1].allowsMeeting && railway.stations[1].allowsOvertaking)
        railway.stations[1].allowsMeeting=false
        #expect(!railway.stations[1].allowsMeeting && railway.stations[1].allowsOvertaking)
        let document=DiagramDocument(title:"测试",railways:[railway],pages:[],trains:[])
        let reopened=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document),fallbackName:"测试")
        #expect(!reopened.railways[0].stations[1].allowsMeeting)
        #expect(reopened.railways[0].stations[1].allowsOvertaking)
        #expect(reopened.railways[0].stations[0].allowsMeeting)
    }

    @Test func overtakingAndDoubleTrackMeeting() throws {
        var railway=rail
        let clock=try #require(TrainTimeValue(hours:7,minutes:0))
        let stops=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丙",departure:clock,dwell:[:],periodHours:24)
        var axis=GreedyEventAxis(period:86400,defaultGap:0)
        axis.events[1]=[
            .init(line:1,time:25260,direction:0,position:1,append:true),
            .init(line:1,time:25500,direction:0,position:2,append:true),
            .init(line:2,time:25260,direction:1,position:2,append:true),
            .init(line:2,time:25500,direction:1,position:1,append:true)
        ]
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:stops).isEmpty)
        railway.stations[1].allowsOvertaking=false
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:stops)==["乙：禁止超越"])
        railway.stations[1].allowsMeeting=false
        railway.stations[1].previousTrackCount=2
        railway.stations[2].previousTrackCount=2
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:stops)==["乙：禁止超越"])
        railway.stations[1].previousTrackCount=1
        #expect(Set(StationOperationPolicy.violations(axis:axis,railway:railway,table:stops))==Set(["乙：禁止超越","乙：禁止会让"]))
        railway.stations[1].allowsOvertaking=true
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:stops)==["乙：禁止会让"])
    }
}
