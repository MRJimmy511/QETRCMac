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
    @MainActor @Test func railwayEditorBulkAndStationEventSharePermissionState() throws {
        let rail=Railway(name:"18号线测试",stations:[Station(name:"甲",kilometer:0),Station(name:"海昌路站",kilometer:1),Station(name:"三岔站",kilometer:2),Station(name:"乙",kilometer:3)])
        let workspace=DiagramWorkspace(document:.init(title:"",railways:[rail],pages:[],trains:[]))
        workspace.setStationOperationPolicies(railwayID:rail.id,meeting:nil,overtaking:false)
        #expect(workspace.activeRailway.stations.allSatisfy{ !$0.allowsOvertaking && $0.allowsMeeting })
        workspace.setStationOperationPolicy(railwayID:rail.id,stationName:"海昌路站",meeting:nil,overtaking:true)
        workspace.setStationOperationPolicy(railwayID:rail.id,stationName:"三岔站",meeting:nil,overtaking:true)
        #expect(workspace.activeRailway.stations.filter(\.allowsOvertaking).map(\.name)==["海昌路站","三岔站"])
        workspace.undo()
        #expect(workspace.activeRailway.stations.filter(\.allowsOvertaking).map(\.name)==["海昌路站"])
        workspace.redo()
        let decoded=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document),fallbackName:"测试")
        #expect(decoded.railways[0].stations.filter(\.allowsOvertaking).map(\.name)==["海昌路站","三岔站"])
        workspace.setStationOperationPolicies(railwayID:rail.id,meeting:nil,overtaking:false)
        workspace.undo()
        #expect(workspace.activeRailway.stations.filter(\.allowsOvertaking).map(\.name)==["海昌路站","三岔站"])
    }
    @Test func halfDayApartIsNotAnOvertakeButMidnightOverlapIs() throws {
        var railway=rail;railway.stations[1].allowsOvertaking=false
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        var axis=GreedyEventAxis(period:86400,defaultGap:0)
        let table=[stop("甲",25100,25100),stop("乙",25200,25200),stop("丙",25300,25300)]
        axis.events[1]=[.init(line:1,time:68390,direction:0,position:1,append:true),.init(line:1,time:68410,direction:0,position:2,append:true)]
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:table).isEmpty)
        let midnight=[stop("甲",86300,86300),stop("乙",10,10),stop("丙",100,100)]
        axis.events[1]=[.init(line:1,time:86390,direction:0,position:1,append:true),.init(line:1,time:40,direction:0,position:2,append:true)]
        #expect(StationOperationPolicy.violations(axis:axis,railway:railway,table:midnight)==["乙：禁止超越"])
    }

    @Test func projectedServiceIgnoresUnrelatedLineButNotActualRestriction() throws {
        var railway=Railway(name:"测试",stations:[.init(name:"甲",kilometer:0),.init(name:"反向站",kilometer:1,direction:2),.init(name:"乙",kilometer:2),.init(name:"丙",kilometer:3)])
        railway.stations[1].allowsOvertaking=false
        func stop(_ name:String,_ t:Int64)->TimetableStop {
            let clock=TrainTimeValue(secondsSinceStart:t)!
            return .init(station:name,arrivalTime:.init(clock),departureTime:.init(clock))
        }
        let train=Train(number:"跨线",category:"K",origin:"外站",destination:"外站2",color:.blue,
                        stops:[stop("外站",25100),stop("甲",25200),stop("乙",25380),stop("丙",25560),stop("外站2",25700)])
        let doc=DiagramDocument(title:"测试",railways:[railway],pages:[],trains:[train])
        let binding=try #require(TrainRailwayBinding.bind(document:doc).trains[train.id])
        var axis=GreedyEventAxis(period:86400,defaultGap:0)
        axis.events[2]=[.init(line:1,time:25260,direction:0,position:1,append:true), .init(line:1,time:25500,direction:0,position:2,append:true)]
        let bases=StationOperationPolicy.stationBases(doc)
        #expect(StationOperationPolicy.boundEvaluation(axis:axis,railway:railway,train:train,binding:binding,knownStationBases:bases,periodHours:24).messages.isEmpty)
        railway.stations[2].allowsOvertaking=false
        #expect(StationOperationPolicy.boundEvaluation(axis:axis,railway:railway,train:train,binding:binding,knownStationBases:bases,periodHours:24).messages==["乙：禁止超越"])
        #expect(!StationOperationPolicy.boundEvaluation(axis:axis,railway:railway,train:train,binding:nil,knownStationBases:bases,periodHours:24).messages.isEmpty)
    }
}
