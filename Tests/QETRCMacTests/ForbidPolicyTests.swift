import Foundation
import Testing
@testable import QETRCMac

struct ForbidPolicyTests {
    func line(single:Bool=false)->Railway {
        let ruler=Ruler(name:"K",intervals:[.init(from:"甲",to:"乙",runtime:120,startAllowance:10,stopAllowance:10),.init(from:"乙",to:"丙",runtime:120,startAllowance:10,stopAllowance:10)],different:false)
        var rail=Railway(name:"天窗",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:1,prevSingle:single),.init(name:"丙",kilometer:2,prevSingle:single)],rulers:[ruler])
        rail.headwayRules = .init(trackingSeconds:30,stationClearanceSeconds:30)
        return rail
    }
    func request(_ doc:DiagramDocument,rail:Railway,clock:TrainTimeValue,origin:String="甲",destination:String="丙",budget:Int64=0,selection:ForbidPolicy.Selection = .all,cap:Int?=0)->RulerPaintPlanner.Request {
        .init(document:doc,rail:rail,ruler:rail.rulers[0],documentID:UUID(),revision:.init(stateID:.init(),generation:0),number:"FAST",category:"K",origin:origin,destination:destination,departure:TrainTimeCalculations.display(clock.secondsSinceStart!),latestDeparture:TrainTimeCalculations.display(clock.secondsSinceStart!),clock:clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:budget,maximumAdjustedTrains:cap,forbidSelection:selection)
    }
    @Test func halfOpenOvernightAndDirectedWindows() throws {
        var rail=line()
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"丙",start:1439,end:30)]
        let index=try #require(ForbidPolicy.index(on:rail,period:86400))
        // Cross-interval closure applies to both consecutive down legs.
        #expect(index.windows(from:0,to:1).count==1 && index.windows(from:1,to:2).count==1)
        #expect(index.windows(from:2,to:1).isEmpty)
        #expect(index.overlaps(from:0,to:1,departure:86300,arrival:60))
        #expect(index.overlaps(from:1,to:2,departure:5,arrival:120))
        #expect(!index.overlaps(from:0,to:1,departure:86200,arrival:86340)) // reaches window start
        #expect(!index.overlaps(from:1,to:2,departure:1800,arrival:1900)) // enters at end
        #expect(!index.overlaps(from:1,to:2,departure:1800,arrival:1800)) // empty
        #expect(index.overlaps(from:0,to:1,departure:86405,arrival:86520))
        // Shared single track always closes the physical inverse.
        rail.stations[1].prevSingle=true
        let single=try #require(ForbidPolicy.index(on:rail,period:86400))
        #expect(single.overlaps(from:1,to:0,departure:5,arrival:120))
        #expect(single.windows(from:2,to:1).isEmpty)
        // On a double line, Qt common setting mirrors down data; stale up
        // data cannot override a down value when common.
        rail.stations[1].prevSingle=false
        rail.forbidSettings["综合维修"] = .init(different:false,downShow:false,upShow:false)
        rail.forbids.append(.init(name:"综合维修",from:"乙",to:"甲",start:60,end:90))
        let both=try #require(ForbidPolicy.index(on:rail,period:86400))
        #expect(both.overlaps(from:1,to:0,departure:5,arrival:120))
        #expect(!both.overlaps(from:1,to:0,departure:3600,arrival:3700))
        // Direction-specific bypasses have no physical inverse; do not
        // invent a closure on the other branch.
        var split=Railway(name:"分设",stations:[.init(name:"甲",kilometer:0),.init(name:"下行站",kilometer:1,prevSingle:true,direction:1),.init(name:"乙",kilometer:2,prevSingle:true)])
        split.forbids=[.init(name:"综合维修",from:"甲",to:"下行站",start:1,end:3)]
        split.forbidSettings["综合维修"] = .init(different:false)
        let splitIndex=try #require(ForbidPolicy.index(on:split,period:86400))
        #expect(splitIndex.windows(from:0,to:1).count==1)
        #expect(splitIndex.windows(from:2,to:0).isEmpty)
    }
    @Test @MainActor func selectionAndAtomicAdoptionNeverRewriteWindows() throws {
        var rail=line()
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:419,end:424),
                      .init(name:"综合施工",from:"甲",to:"乙",start:420,end:425)]
        rail.forbidSettings=["综合维修":.init(different:true,downShow:false,upShow:false),"综合施工":.init(different:true,downShow:false,upShow:false)]
        let doc=DiagramDocument(title:"选择",railways:[rail],pages:[],trains:[])
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        for sel in [ForbidPolicy.Selection.all,.init(maintenance:true,construction:false),.init(maintenance:false,construction:true)] {
            guard case .failure=RulerPaintPlanner.compute(request(doc,rail:rail,clock:start,selection:sel)) else{Issue.record("selected hidden closure was ignored");return}
        }
        let none=ForbidPolicy.Selection(maintenance:false,construction:false)
        var req=request(doc,rail:rail,clock:start,selection:none)
        guard case .preview(let p)=RulerPaintPlanner.compute(req) else{Issue.record("unselected windows should not block this trial");return}
        #expect(p.maximumAdjustedTrains==0 && p.forbidSelection==none)
        let ws=DiagramWorkspace(document:doc)
        let rev=ws.session.revision,id=ws.session.documentID,saved=ws.session.savedStateID
        #expect(!ws.commitRulerPaint(p.train,documentID:id,revision:rev,maximumAdjustedTrains:0,forbidRailwayID:rail.id,forbidSelection:.all))
        #expect(ws.document.trains.isEmpty && ws.session.revision==rev)
        #expect(ws.commitRulerPaint(p.train,documentID:id,revision:rev,maximumAdjustedTrains:0,forbidRailwayID:rail.id,forbidSelection:none))
        #expect(ws.document.railway.forbids==rail.forbids && ws.document.railway.forbidSettings==rail.forbidSettings)
        #expect(ws.session.savedStateID==saved && ws.session.isDirty)
        ws.undo();#expect(ws.document.trains.isEmpty && !ws.session.isDirty)
        ws.redo();#expect(ws.document.trains.count==1 && ws.document.railway.forbids==rail.forbids)
        req.forbidSelection = .all
        #expect(doc.trains.isEmpty && doc.railway.forbids==rail.forbids)
    }
    @Test func shortLineWaitsForOvernightClosureWithExactBudget() throws {
        var rail=line(single:true)
        rail.rulers[0].intervals[0].runtime=600
        rail.forbids=[.init(name:"综合维修",from:"乙",to:"丙",start:1439,end:30)]
        let doc=DiagramDocument(title:"跨日",railways:[rail],pages:[],trains:[])
        let clock=try #require(TrainTimeValue(hours:23,minutes:50))
        // Arrives at 00:00:20 after a new technical stop; wait 29:40.
        let required:Int64=1780
        guard case .failure=RulerPaintPlanner.compute(request(doc,rail:rail,clock:clock,budget:required-1)) else{Issue.record("short-line budget underrun");return}
        let req=request(doc,rail:rail,clock:clock,budget:required)
        guard case .preview(let p)=RulerPaintPlanner.compute(req) else{Issue.record("exact overnight wait candidate missing");return}
        #expect(p.technicalWaitSeconds==required && p.adjustment==nil)
        #expect(p.train.stops[1].departureTime.seconds==1800)
        #expect(!p.train.stops[1].business && p.same+p.opposite+p.pending==0)
        var occupied=doc;occupied.trains.append(p.train)
        #expect(ForbidPolicy.permits(document:occupied,train:p.train))
    }
    @Test func existingAdjustmentCannotCrossSelectedWindow() throws {
        var rail=line()
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let old=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
             stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"丙",color:.blue,
             stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560)])
        let base=DiagramDocument(title:"调整",railways:[rail],pages:[],trains:[old])
        let change=try #require(ExistingTrainAdjustmentAdvice.suggest(document:base,railway:rail,proposed:new))
        #expect(change.waitSeconds==70)
        rail.forbids=[.init(name:"综合施工",from:"乙",to:"丙",start:427,end:428)]
        var blocked=base;blocked.railways=[rail]
        #expect(ExistingTrainAdjustmentAdvice.applying(change,proposed:new,to:blocked)==nil)
        let validation=ForbidPolicy.filtering(blocked,railwayID:rail.id,selection:.init(maintenance:true,construction:false))
        #expect(ExistingTrainAdjustmentAdvice.applying(change,proposed:new,to:validation) != nil)
        #expect(blocked.trains[0].stops==old.stops && blocked.railway.forbids.count==1)
    }
    @Test @MainActor func onlyActiveLineIsFilteredAndNewEditorStartsAtActualLeg() throws {
        var rail=line()
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:1,end:10)]
        var other=Railway(name:"其他",stations:[.init(name:"丁",kilometer:0),.init(name:"戊",kilometer:1)])
        other.forbids=[.init(name:"综合维修",from:"丁",to:"戊",start:1,end:10)]
        let doc=DiagramDocument(title:"其他线",railways:[rail,other],pages:[],trains:[])
        let filtered=ForbidPolicy.filtering(doc,railwayID:rail.id,selection:.init(maintenance:false,construction:false))
        #expect(filtered.railways[0].forbids.isEmpty && filtered.railways[1].forbids==other.forbids)
        let ws=DiagramWorkspace(document:doc)
        ws.addForbid()
        #expect(ws.activeRailway.forbids.last?.from=="甲" && ws.activeRailway.forbids.last?.to=="乙")
    }
}
