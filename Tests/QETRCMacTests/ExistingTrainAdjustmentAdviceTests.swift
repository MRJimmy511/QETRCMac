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
        #expect(ExistingTrainAdjustmentAdvice.applying(advice,proposed:new,to:restricted)==nil)
        if let alternate=ExistingTrainAdjustmentAdvice.suggest(document:restricted,railway:rail,proposed:new) {
            #expect(ExistingTrainAdjustmentAdvice.applying(alternate,proposed:new,to:restricted) != nil)
            #expect(alternate.waitSeconds<0 || alternate.prefixShiftSeconds>0)
        }
    }

    @MainActor @Test func jointlyAdjustsTwoOldTrainsAndUndoesAsOneTransaction() throws {
        var rail=Railway(name:"测试联动",stations:["甲","乙","丙","丁","戊"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:false)})
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let a=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let b=Train(number:"S3",category:"S",origin:"丙",destination:"戊",color:.blue,
            stops:[stop("丙",24780,24780),stop("丁",24960,25760),stop("戊",25940,25940)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"戊",color:.blue,
            stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560),stop("丁",25740,25740),stop("戊",25920,25920)])
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[a,b])
        #expect(ExistingTrainAdjustmentAdvice.suggest(document:doc,railway:rail,proposed:new)==nil)
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new))
        #expect(Set(plan.adjustments.map(\.train))==Set(["S1","S3"]))
        #expect(plan.adjustments.count==2)
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:0)==nil)
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:1)==nil)
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:2)?.affectedCount==2)
        #expect(plan.adjustments.allSatisfy{abs($0.waitSeconds)>=70})
        let workspace=DiagramWorkspace(document:doc)
        let revision=workspace.session.revision, saved=workspace.session.savedStateID
        #expect(!workspace.commitRulerPaint(new,documentID:workspace.session.documentID,revision:revision,adjustmentPlan:plan,maximumAdjustedTrains:1))
        #expect(workspace.document.trains.count==2 && workspace.session.revision==revision)
        #expect(workspace.commitRulerPaint(new,documentID:workspace.session.documentID,revision:revision,adjustmentPlan:plan,maximumAdjustedTrains:2))
        #expect(workspace.document.trains.count==3)
        #expect(workspace.document.trains.last?.stops==new.stops)
        for change in plan.adjustments {
            #expect(workspace.document.trains.first(where:{$0.id==change.trainID})?.stops==change.adjustedStops)
        }
        #expect(workspace.session.savedStateID==saved && workspace.session.isDirty)
        workspace.undo()
        #expect(workspace.document.trains.count==2 && workspace.document.trains[0].stops==a.stops && workspace.document.trains[1].stops==b.stops)
        #expect(!workspace.session.isDirty)
        workspace.redo()
        #expect(workspace.document.trains.count==3)
        var restricted=doc;restricted.railways[0].stations[1].allowsOvertaking=false
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:restricted)==nil)
    }
    @Test func canAdvanceExistingEventsWithoutChangingNewTrain() throws {
        var rail=Railway(name:"提前测试",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false),Station(name:"丙",kilometer:2,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",24420,24420),stop("乙",25350,25360),stop("丙",25540,25540)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560)])
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[old])
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:1,maxWait:100,maxTrials:30))
        let item=try #require(plan.adjustments.first)
        #expect(item.waitSeconds<0)
        #expect(item.prefixShiftSeconds<0)
        #expect(item.adjustedStops[1].hasStop)
        #expect(item.adjustedStops[1].arrivalTime.seconds!<=item.adjustedStops[1].departureTime.seconds!)
        let adopted=try #require(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:doc))
        #expect(adopted.trains.last?.stops==new.stops)
    }

    @Test func impossibleAdjustmentNeverRemovesExistingTrain() throws {
        var rail=Railway(name:"无删车测试",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[.init(station:"甲",arrival:480,departure:480),.init(station:"乙",arrival:485,departure:485)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"乙",color:.blue,stops:old.stops)
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[old])
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxWait:1,maxTrials:30)==nil)
        #expect(doc.trains.count==1 && doc.trains[0].stops==old.stops)
    }

    @Test func permitsMoreThanFiveAffectedTrainsWhenBudgetAllows() throws {
        var rail=Railway(name:"长联动",stations:(0...12).map{Station(name:"站\($0)",kilometer:Double($0),prevSingle:false)})
        rail.headwayRules = .highDensityMetro
        func stop(_ i:Int,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:"站\(i)",arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let new=Train(number:"NEW",category:"S",origin:"站0",destination:"站12",color:.blue,
            stops:(0...12).map{let t=25200+180*Int64($0);return stop($0,t,t)})
        let olds=(0..<6).map{ i -> Train in
            let n=i*2,base=25200+360*Int64(i)
            return Train(number:"S\(i)",category:"S",origin:"站\(n)",destination:"站\(n+2)",color:.blue,
                stops:[stop(n,base-780,base-780),stop(n+1,base-600,base+200),stop(n+2,base+380,base+380)])
        }
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:olds)
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxTrials:240,beamWidth:5))
        #expect(plan.adjustments.count==6)
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:doc) != nil)
    }
    @Test func exactWholeTrainShiftIsNotCrowdedOutBySampledTimingActions() throws {
        var rail=Railway(name:"整体平移",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false)])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        func stop(_ name:String,_ t:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:t)!),departureTime:.init(TrainTimeValue(secondsSinceStart:t)!))
        }
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[stop("甲",25080),stop("乙",25680)])
        let express=Train(number:"S2",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[stop("甲",25200),stop("乙",25400)])
        let following=Train(number:"S3",category:"S",origin:"甲",destination:"乙",color:.blue,stops:[stop("甲",25542),stop("乙",26142)])
        let doc=DiagramDocument(title:"整体平移",railways:[rail],pages:[],trains:[old,following])
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:express,maxTrials:1,beamWidth:1))
        #expect(plan.adjustments.count==1)
        #expect(plan.adjustments.first?.train=="S1")
        #expect(plan.adjustments.first?.waitSeconds==150 && plan.adjustments.first?.prefixShiftSeconds==150)
        let result=try #require(ExistingTrainAdjustmentAdvice.applying(plan,proposed:express,to:doc))
        #expect(result.trains.count==3 && result.trains[1].stops==following.stops && result.trains.last?.stops==express.stops)
    }

    @Test func targetsPermittedOvertakeByLocalPassageTime() throws {
        var rail=Railway(name:"越行等待",stations:["甲","乙","海昌路","丁","戊"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:false)})
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        for i in rail.stations.indices {rail.stations[i].allowsOvertaking=(i==2)}
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let old=Train(number:"LOCAL",category:"S",origin:"甲",destination:"戊",color:.blue,stops:[stop("甲",24000,24000),stop("乙",24100,24100),stop("海昌路",24200,24215),stop("丁",24400,24400),stop("戊",24500,24500)])
        let fast=Train(number:"FAST",category:"S",origin:"甲",destination:"戊",color:.blue,stops:[stop("甲",24100,24100),stop("乙",24200,24200),stop("海昌路",24250,24250),stop("丁",24300,24300),stop("戊",24350,24350)])
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[old])
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:fast,maxWait:90,maxTrials:1,beamWidth:1))
        let change=try #require(plan.adjustments.first)
        #expect(change.station=="海昌路" && change.waitSeconds==65 && change.prefixShiftSeconds==0)
        let result=try #require(ExistingTrainAdjustmentAdvice.applying(plan,proposed:fast,to:doc))
        #expect(result.trains.count==2 && result.trains.last?.stops==fast.stops)
        rail.stations[2].allowsOvertaking=false
        var forbidden=doc;forbidden.railways=[rail]
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:fast,to:forbidden)==nil)
    }

    @Test func totalAdjustmentCanPreferTwoSmallChangesOverOneLargeChange() throws {
        var rail=Railway(name:"总调整量",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false),Station(name:"丙",kilometer:2,prevSingle:false)])
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let local=Train(number:"LOCAL",category:"S",origin:"甲",destination:"丙",color:.blue,stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let following=Train(number:"FOLLOW",category:"S",origin:"乙",destination:"丙",color:.blue,stops:[stop("乙",25550,25550),stop("丙",25730,25730)])
        let fast=Train(number:"FAST",category:"S",origin:"甲",destination:"丙",color:.blue,stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560)])
        let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[local,following])
        let single=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:fast,maxAffected:1,maxTrials:96))
        let joint=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:fast,maxTrials:96))
        #expect(joint.affectedCount==2)
        #expect(joint.totalWait<single.totalWait)
        #expect(ExistingTrainAdjustmentAdvice.applying(joint,proposed:fast,to:doc) != nil)
    }

}

@Test func opposingSingleTrackMeetingPropagatesToFollowingService() throws {
    var rail=Railway(name:"单线会让",stations:["甲","乙","丙"].enumerated().map {
        Station(name:$0.element,kilometer:Double($0.offset),prevSingle:$0.offset>0)
    })
    rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
    func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
        .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
    }
    let old=Train(number:"OLD",category:"K",origin:"丙",destination:"甲",color:.blue,
                  stops:[stop("丙",950,950),stop("乙",1250,1260),stop("甲",1560,1560)])
    let following=Train(number:"FOLLOW",category:"K",origin:"乙",destination:"甲",color:.blue,
                   stops:[stop("乙",1340,1340),stop("甲",1640,1640)])
    let new=Train(number:"NEW",category:"K",origin:"甲",destination:"丙",color:.blue,
                  stops:[stop("甲",1000,1000),stop("乙",1300,1300),stop("丙",1600,1600)])
    let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[old,following])
    let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxWait:100,maxTrials:96))
    #expect(Set(plan.adjustments.map(\.train))==["OLD","FOLLOW"])
    let meeting=try #require(plan.adjustments.first(where:{$0.train=="OLD"}))
    #expect(meeting.adjustedStops[1].arrivalTime.seconds==1250)
    #expect(meeting.adjustedStops[1].departureTime.seconds==1330)
    let accepted=try #require(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:doc))
    #expect(accepted.trains.count==3 && accepted.trains.last?.stops==new.stops)
    rail.stations[1].allowsMeeting=false
    var restricted=doc;restricted.railways=[rail]
    #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:restricted)==nil)
}

@Test func wholeShiftPreservesConfirmedOffLinePassageRows() throws {
    var rail=Railway(name:"表外通过点",stations:[Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:1,prevSingle:false)])
    rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
    func stop(_ name:String,_ t:Int64)->TimetableStop {
        .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:t)!),departureTime:.init(TrainTimeValue(secondsSinceStart:t)!))
    }
    let old=Train(number:"S1",category:"S",origin:"甲",destination:"乙",color:.blue,
                  stops:[stop("甲",25080),stop("线路外通过点",25380),stop("乙",25680)])
    let express=Train(number:"S2",category:"S",origin:"甲",destination:"乙",color:.blue,
                   stops:[stop("甲",25200),stop("乙",25400)])
    let following=Train(number:"S3",category:"S",origin:"甲",destination:"乙",color:.blue,
                     stops:[stop("甲",25542),stop("乙",26142)])
    let doc=DiagramDocument(title:"",railways:[rail],pages:[],trains:[old,following])
    let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:express,maxTrials:1,beamWidth:1))
    let change=try #require(plan.adjustments.first)
    #expect(change.train==old.number && change.waitSeconds==150)
    #expect(change.adjustedStops.map(\.station)==old.stops.map(\.station))
    #expect(change.adjustedStops[1].arrivalTime.seconds==25530 && change.adjustedStops[1].departureTime.seconds==25530)
    #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:express,to:doc) != nil)
}
