import Foundation
import Testing
@testable import QETRCMac

struct JointConstraintBoundaryTests {
    @Test func allJointBoundsAndUnboundedEquivalent() throws {
        let baseline=try JointTechnicalWaitTests().input(limit:180)
        let original=baseline.document.trains.map(\.stops)
        var results=[Int64]()
        for cap:Int? in [nil,0,1,2,Int.max] {
            var req=baseline; req.maximumAdjustedTrains=cap
            guard case .preview(let p)=RulerPaintPlanner.compute(req) else {
                Issue.record("180-second scenario unexpectedly failed at cap \(String(describing:cap))"); continue
            }
            #expect(cap.map{(p.adjustment?.affectedCount ?? 0)<=$0} ?? true)
            #expect(p.maximumAdjustedTrains==cap)
            #expect(p.technicalWaitSeconds<=180)
            #expect(p.train.stops.first?.departureTime.seconds==25200)
            #expect(p.train.stops[1].business==false)
            #expect(p.same+p.opposite+p.pending==0)
            #expect(req.document.trains.map(\.stops)==original)
            if cap==nil || cap==Int.max { results.append(p.totalAdjustment) }
        }
        #expect(results.count==2 && results.first==results.last)
        var bad=baseline; bad.maximumAdjustedTrains = -1
        guard case .failure=RulerPaintPlanner.compute(bad) else { Issue.record("negative cap accepted");return }
    }
    @Test @MainActor func planIdentityCapAndAtomicPersistence() throws {
        var rail=Railway(name:"同名联动",stations:["甲","乙","丙","丁","戊"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset),prevSingle:false)})
        rail.headwayRules = .highDensityMetro
        func stop(_ name:String,_ a:Int64,_ d:Int64)->TimetableStop {
            .init(station:name,arrivalTime:.init(TrainTimeValue(secondsSinceStart:a)!),departureTime:.init(TrainTimeValue(secondsSinceStart:d)!))
        }
        let a=Train(number:"S1",category:"S",origin:"甲",destination:"丙",color:.blue,
            stops:[stop("甲",24420,24420),stop("乙",24600,25400),stop("丙",25580,25580)])
        let b=Train(number:"S1",category:"S",origin:"丙",destination:"戊",color:.blue,
            stops:[stop("丙",24780,24780),stop("丁",24960,25760),stop("戊",25940,25940)])
        let new=Train(number:"S2",category:"S",origin:"甲",destination:"戊",color:.blue,
            stops:[stop("甲",25200,25200),stop("乙",25380,25380),stop("丙",25560,25560),stop("丁",25740,25740),stop("戊",25920,25920)])
        let doc=DiagramDocument(title:"测试",railways:[rail],pages:[],trains:[a,b])
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:1)==nil)
        let plan=try #require(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:rail,proposed:new,maxAffected:2))
        #expect(plan.affectedCount==2 && Set(plan.adjustments.map(\.trainID))==Set([a.id,b.id]))
        #expect(Set(plan.adjustments.map(\.train))==Set(["S1"]))
        let duplicate=ExistingTrainAdjustmentAdvice.Plan(adjustments:[plan.adjustments[0],plan.adjustments[0]])
        #expect(duplicate.affectedCount==1)
        #expect(ExistingTrainAdjustmentAdvice.applying(duplicate,proposed:new,to:doc)==nil)
        var malformed=doc;malformed.trains.append(a)
        #expect(ExistingTrainAdjustmentAdvice.applying(plan,proposed:new,to:malformed)==nil)
        let ws=DiagramWorkspace(document:doc)
        let rev=ws.session.revision, docID=ws.session.documentID, saved=ws.session.savedStateID
        let original=doc.trains.map(\.stops)
        #expect(!ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:duplicate,maximumAdjustedTrains:2))
        #expect(!ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:plan,maximumAdjustedTrains:0))
        #expect(!ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:plan,maximumAdjustedTrains:1))
        #expect(!ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:plan,maximumAdjustedTrains:-1))
        #expect(ws.document.trains.map(\.stops)==original && ws.session.revision==rev && ws.session.savedStateID==saved)
        #expect(ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:plan,maximumAdjustedTrains:2))
        #expect(ws.document.trains.count==3 && ws.session.savedStateID==saved && ws.session.isDirty)
        let applied=ws.document.trains.map(\.stops)
        ws.undo()
        #expect(ws.document.trains.map(\.stops)==original && !ws.session.isDirty)
        ws.redo()
        #expect(ws.document.trains.map(\.stops)==applied && ws.session.isDirty)
        #expect(!ws.commitRulerPaint(new,documentID:docID,revision:rev,adjustmentPlan:plan,maximumAdjustedTrains:2))
    }
    @Test func legacyPriorityActualWaitCapAudit() throws {
        let base=try JointTechnicalWaitTests().input(limit:0)
        for priority in RulerPaintPlanner.Priority.allCases {
            for cap in [0,1,2,999_999] {
                var req=base; req.priority=priority;req.maximumAdjustedTrains=cap
                if case .preview(let p)=RulerPaintPlanner.compute(req) {
                    #expect((p.adjustment?.affectedCount ?? 0)<=cap)
                    let real=p.train.stops.dropFirst().dropLast().filter{!$0.business}.reduce(Int64(0)){sum,row in
                        sum+(row.arrivalTime.clock.flatMap{ a in row.departureTime.clock.flatMap{a.forwardWithinPeriod(to:$0,periodHours:24)?.seconds} } ?? 0)
                    }
                    print("BUDGET AUDIT",priority.title,cap,"actual wait",real,"reported",p.technicalWaitSeconds)
                    #expect(real<=req.technicalWaitLimit,"priority \(priority.title) consumed \(real) despite budget zero")
                    #expect(real==p.technicalWaitSeconds,"priority \(priority.title) report mismatch")
                }
            }
        }
    }
    @Test func legacyOriginalGraphHonorsPreciseTechnicalBudget() throws {
        var req=try JointTechnicalWaitTests().input(limit:129)
        req.priority = .originalGraph
        req.maximumAdjustedTrains=0
        guard case .failure=RulerPaintPlanner.compute(req) else {Issue.record("129s budget wrongly accepted");return}
        req.technicalWaitLimit=130
        guard case .preview(let p)=RulerPaintPlanner.compute(req) else {Issue.record("exact130s budget wrongly rejected");return}
        #expect(p.adjustment==nil && p.technicalWaitSeconds==130 && p.newTrainAdjustmentCost>0)
        #expect(p.train.stops[1].business==false && p.same+p.opposite+p.pending==0)
    }
    @Test func duplicateInternalTrainIdentityIsRejectedBeforeBinding() throws {
        let base=try JointTechnicalWaitTests().input(limit:180)
        var doc=base.document
        doc.trains.append(doc.trains[0])
        let req=RulerPaintPlanner.Request(document:doc,rail:base.rail,ruler:base.ruler,documentID:base.documentID,revision:base.revision,number:base.number,category:base.category,origin:base.origin,destination:base.destination,departure:base.departure,latestDeparture:base.latestDeparture,clock:base.clock,rangeMode:false,avoidConflicts:true,searchLimit:0,durations:[:],priority:.joint,technicalWaitLimit:180)
        guard case .failure=RulerPaintPlanner.compute(req) else {Issue.record("duplicate identities must be rejected");return}
        let table=try RulerDirectScheduler.generate(railway:base.rail,ruler:base.ruler,origin:base.origin,destination:base.destination,departure:base.clock,dwell:[:],periodHours:24)
        let proposed=Train(number:"FAST",category:"K",origin:base.origin,destination:base.destination,color:.blue,stops:table)
        #expect(ExistingTrainAdjustmentAdvice.suggestCombined(document:doc,railway:base.rail,proposed:proposed)==nil)
        let encoded=try QETRCFileEncoder.encode(doc,pretty:false)
        let decoded=try QETRCFileDecoder.decode(encoded,fallbackName:"身份")
        #expect(decoded.trains.count==2)
        #expect(Set(decoded.trains.map(\.id)).count==2)
    }
    @Test func equalCostPrefersFewerTechnicalStopsNotFewerDwellSeconds() throws {
        let req=try JointTechnicalWaitTests().input(limit:500)
        let table=try RulerDirectScheduler.generate(railway:req.rail,ruler:req.ruler,origin:req.origin,destination:req.destination,departure:req.clock,dwell:[:],periodHours:24)
        let train=Train(number:"FAST",category:"K",origin:req.origin,destination:req.destination,color:.blue,stops:table)
        let many=JointTechnicalWaitSearch.Result(train:train,offset:0,waits:["乙":20,"丙":1],newCost:100,plan:nil)
        let few=JointTechnicalWaitSearch.Result(train:train,offset:0,waits:["乙":60],newCost:100,plan:nil)
        let cheaper=JointTechnicalWaitSearch.Result(train:train,offset:0,waits:["乙":20,"丙":1],newCost:99,plan:nil)
        #expect(few.rank < many.rank)
        #expect(cheaper.rank < few.rank)
    }

    @Test func negativeInternalBudgetCannotPassEvenWithoutConflict() throws {
        let req=try JointTechnicalWaitTests().input(limit:-1,opposing:false)
        guard case .failure=RulerPaintPlanner.compute(req) else {Issue.record("planner accepted negative technical budget on no-conflict path");return}
    }
}
