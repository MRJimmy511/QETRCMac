import Foundation
import Testing
@testable import QETRCMac

struct JointExistingTrainTimingTests {
    @Test func jointlyChangesOriginAndMultipleStationDwells() throws {
        var rail=Railway(name:"联合时刻",stations:["甲","海昌路","乙","三岔","丙"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:false)})
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        for i in rail.stations.indices {rail.stations[i].allowsOvertaking=(i==1 || i==3)}
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let local=Train(number:"LOCAL",category:"S",origin:"甲",destination:"丙",color:.blue,stops:[stop("甲",1000,1000),stop("海昌路",1100,1140),stop("乙",1240,1280),stop("三岔",1380,1420),stop("丙",1520,1520)])
        let fast1=Train(number:"FAST1",category:"S",origin:"甲",destination:"丙",color:.blue,stops:[stop("甲",1020,1020),stop("海昌路",1120,1120),stop("乙",1190,1190),stop("三岔",1260,1260),stop("丙",1330,1330)])
        let fast2=Train(number:"FAST2",category:"S",origin:"乙",destination:"丙",color:.blue,stops:[stop("乙",1320,1320),stop("三岔",1415,1415),stop("丙",1490,1490)])
        let joint=try #require(JointExistingTrainTiming.candidates(source:local,focus:[fast1,fast2],railway:rail,periodHours:24,maxShift:60).first)
        #expect(joint.offsets[0] != 0)
        #expect(zip(joint.offsets,joint.offsets.dropFirst()).filter{$0.0 != $0.1}.count>=2)
        #expect(RulerDepartureAdvice.runningChanges(planned:local.stops,actual:joint.stops,periodHours:24).isEmpty)
        var changed=local;changed.stops=joint.stops
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[changed,fast1,fast2])
        let report=DiagramAnalysis.runningLineConflicts(in:doc,focusing:changed.id)
        #expect(report.count==0 && report.bufferViolations==0)
        #expect(DiagramAnalysis.configuredHeadwayConflicts(in:doc,railway:rail,focusing:changed.id)?.isEmpty==true)
        #expect(StationOperationPolicy.violations(document:doc,railway:rail,table:changed.stops,excluding:changed.id).isEmpty)
    }
}
