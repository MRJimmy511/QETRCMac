import Foundation
import Testing
@testable import QETRCMac

struct ExistingTrainAdjustmentAdviceTests {
    @Test func suggestsOnlyVerifiedExtensionWithoutMutatingExistingTrain() throws {
        var rail=Railway(name:"测试",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false),Station(name:"丙",kilometer:2,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560)])
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[old])
        let advice=try #require(ExistingTrainAdjustmentAdvice.suggest(document:doc,railway:rail,proposed:new))
        #expect(advice.train=="S1")
        #expect(advice.station=="乙")
        #expect(advice.waitSeconds==70)
        #expect(advice.oldDeparture==25400)
        #expect(advice.newDeparture==25470)
        #expect(doc.trains.first?.stops[1].departureTime.seconds==25400)
        rail.stations[1].allowsOvertaking=false
        let restricted=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[old])
        #expect(ExistingTrainAdjustmentAdvice.suggest(document:restricted,railway:rail,proposed:new)==nil)
    }
}
