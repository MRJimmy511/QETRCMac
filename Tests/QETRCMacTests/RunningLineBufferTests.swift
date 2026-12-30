import Foundation
import Testing
@testable import QETRCMac

struct RunningLineBufferTests {
    func doc(_ times:[(String,[(String,Int64)])],track:Int=2,clearance:Int64=30)->DiagramDocument {
        var rail=Railway(name:"测试",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:10,prevSingle:track==1)])
        rail.stations[1].previousTrackCount=track
        rail.headwayRules=RailwayHeadwayRules(trackingSeconds:90,stationClearanceSeconds:clearance)
        let trains=times.map { name,stops in
            Train(number:name,category:"测试",origin:stops.first!.0,destination:stops.last!.0,color:.blue,stops:stops.map{ station,seconds in
                let t=RecordedTrainTime(TrainTimeValue(secondsSinceStart:seconds)!)
                return .init(station:station,arrivalTime:t,departureTime:t)
            })
        }
        return DiagramDocument(title:"测试",railways:[rail],pages:[],trains:trains)
    }
    @Test func bufferChecksParallelLinesAndDynamicClearance() {
        func report(_ gap:Int64,clearance:Int64=30)->RunningLineReport {
            DiagramAnalysis.runningLineConflicts(in:doc([("A",[("甲",1000),("乙",1300)]),("B",[("甲",1000+gap),("乙",1300+gap)])],clearance:clearance))
        }
        #expect(report(29).bufferAlarms==1)
        #expect(report(30).bufferAlarms==0)
        #expect(report(30).bufferViolations==1)
        #expect(report(40,clearance:45).bufferAlarms==1)
        #expect(report(90).bufferViolations==0)
        #expect(report(29).count==0)
    }
    @Test func buffersAreContinuousAndIdentifyMidnightAndOpposingTracks() {
        let near=doc([("A",[("甲",86380),("乙",280)]),("B",[("甲",0),("乙",300)])])
        let r=DiagramAnalysis.runningLineConflicts(in:near)
        #expect(r.bufferAlarms==1)
        #expect(r.bufferDetails.first?.gapSeconds==20)
        let double=doc([("A",[("甲",1000),("乙",1300)]),("B",[("乙",1000),("甲",1300)])])
        #expect(DiagramAnalysis.runningLineConflicts(in:double).bufferAlarms==0)
        let single=doc([("A",[("甲",1000),("乙",1300)]),("B",[("乙",1000),("甲",1300)])],track:1)
        #expect(DiagramAnalysis.runningLineConflicts(in:single).bufferAlarms==1)
        let converging=doc([("A",[("甲",1000),("乙",1300)]),("B",[("甲",1100),("乙",1320)])])
        #expect(DiagramAnalysis.runningLineConflicts(in:converging).bufferDetails.first?.gapSeconds==20)
    }
    @Test func greedilyGeneratedRunRespectsConfiguredBufferAndTracking() throws {
        var rail=Railway(name:"测试地铁",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:10,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        let ruler=Ruler(name:"标尺",intervals:[.init(from:"甲",to:"乙",runtime:600,startAllowance:0,stopAllowance:0)])
        let established=Train(number:"固定",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[.init(station:"甲",arrival:480,departure:480),.init(station:"乙",arrival:490,departure:490)])
        let draft=Train(number:"待排",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[.init(station:"甲",arrival:480,departure:480,arrivalSecond:17,departureSecond:17)])
        var document=DiagramDocument(title:"",railways:[rail],pages:[],trains:[established,draft])
        let result=try #require(GreedyPlanner.plan(trainID:draft.id,ruler:ruler,in:&document,earliestDeparture:480,headwayRules:.highDensityMetro))
        #expect(result.departureSeconds==28890)
        #expect(DiagramAnalysis.runningLineConflicts(in:document,focusing:draft.id).bufferViolations==0)
        #expect(DiagramAnalysis.configuredHeadwayConflicts(in:document,railway:rail,focusing:draft.id)?.isEmpty == true)
    }

}
