import Foundation
import Testing
@testable import QETRCMac

struct ExistingTrainAdjustmentAdviceTests {
    @MainActor @Test func suggestsOnlyVerifiedExtensionWithoutMutatingExistingTrain() throws {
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
        let workspace=DiagramWorkspace(document:doc)
        let revision=workspace.session.revision,docID=workspace.session.documentID,saved=workspace.session.savedStateID
        #expect(workspace.commitRulerPaint(new,documentID:docID,revision:revision,adjustment:advice))
        #expect(workspace.document.trains.count==2)
        #expect(workspace.document.trains.first?.stops[1].departureTime.seconds==25470)
        #expect(workspace.document.trains.last?.stops==new.stops)
        #expect(workspace.selectedTrainID==new.id)
        #expect(workspace.session.canUndo && workspace.session.savedStateID==saved && workspace.session.isDirty)
        workspace.undo()
        #expect(workspace.document.trains.count==1 && workspace.document.trains.first?.stops==old.stops)
        #expect(workspace.session.savedStateID==saved && !workspace.session.isDirty)
        workspace.redo()
        #expect(workspace.document.trains.count==2 && workspace.document.trains.first?.stops[1].departureTime.seconds==25470)
        #expect(!workspace.commitRulerPaint(new,documentID:docID,revision:revision,adjustment:advice))

        rail.stations[1].allowsOvertaking=false
        let restricted=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[old])
        #expect(ExistingTrainAdjustmentAdvice.suggest(document:restricted,railway:rail,proposed:new)==nil)
    }
}
