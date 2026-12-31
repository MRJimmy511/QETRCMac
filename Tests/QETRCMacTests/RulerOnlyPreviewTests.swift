import Foundation
import Testing
@testable import QETRCMac

struct RulerOnlyPreviewTests {
    let base = CPSATPaintPlannerTests()
    func show(_ req:RulerPaintPlanner.Request) throws -> RulerPaintPlanner.Preview {
        guard case .preview(let p)=CPSATPaintPlanner.preview(req) else {
            throw NSError(domain:"Expected ruler preview",code:1)
        }
        return p
    }

    @Test func directAndBlocked() throws {
        let r=base.rail()
        let first=try show(base.request(r))
        #expect(first.canAdopt && first.duration==240 && first.adjustment==nil)
        var old=first.train
        old.number="OLD"
        let blocked=try show(base.request(r,[old]))
        #expect(!blocked.canAdopt && blocked.adjustment==nil)
        #expect(blocked.reviewWarnings.contains{$0.contains("车站间隔")})
        #expect(blocked.reviewWarnings.contains{$0.contains("区间") && $0.contains("OLD")})
        #expect(blocked.train.stops.map(\.departureTime)==old.stops.map(\.departureTime))
    }

    @Test func fixedAndWindowForbid() throws {
        var r=base.rail()
        r.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:420,end:422)]
        for end:Int64 in [25200,25230] {
            let p=try show(base.request(r,end:end))
            #expect(!p.canAdopt && p.train.stops.first?.departureTime.seconds==25200)
            #expect(p.reviewWarnings.contains{$0.contains("综合维修") && $0.contains("甲 → 乙")})
        }
        guard case .failure = CPSATPaintPlanner.preview(base.request(r,budget:1)) else {
            Issue.record("nonzero budget cannot fall back"); return
        }
    }

    @Test(.enabled(if:CPSATProcess.helper() != nil)) func windowFindsClearDeparture() throws {
        var r=base.rail()
        r.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:1439,end:1)]
        let p=try show(base.request(r,start:86395,end:180))
        #expect(p.canAdopt && p.departureShift>=65 && p.departureShift<=185)
        #expect(p.totalAdjustment==0 && p.adjustment==nil)
    }

    @MainActor @Test func rejectedPreviewCannotCommitEvenWithCurrentRevision() throws {
        let r=base.rail()
        let req=base.request(r)
        let ws=DiagramWorkspace(document:req.document)
        let before=ws.session.revision
        let current=RulerPaintPlanner.Request(document:req.document,rail:r,ruler:req.ruler,
            documentID:ws.session.documentID,revision:before,number:"NEW",category:"K",origin:"甲",
            destination:"丙",departure:"07:00",latestDeparture:"07:00",clock:req.clock,rangeMode:false,
            avoidConflicts:true,searchLimit:0,durations:[:],maximumAdjustedTrains:0)
        var p=try show(current)
        let valid=p
        p.reviewWarnings=["待核"]
        #expect(!ws.commitRulerPaint(p,paintRules:nil))
        #expect(ws.session.revision==before && ws.document.trains.isEmpty)
        #expect(ws.commitRulerPaint(valid,paintRules:nil))
        ws.undo()
        #expect(ws.document.trains.isEmpty)
        ws.redo()
        #expect(ws.document.trains.count==1)
    }

    @Test func bindingAndOvertakeWarnings() throws {
        var r=base.rail()
        r.stations[1].allowsOvertaking=false
        var old=try show(base.request(r,start:25080,end:25080,durations:["乙":240])).train
        old.number="SLOW"
        let blocked=try show(base.request(r,[old]))
        #expect(!blocked.canAdopt)
        #expect(blocked.reviewWarnings.contains{$0.contains("乙") && $0.contains("禁止超越")})
        let req=base.request(r,[old])
        var doc=req.document
        doc.paths=[.init(name:"bad",note:"",startStation:"甲",segments:[.init(railwayName:"不存在",endStation:"丙")],trainNumbers:["SLOW"],valid:true)]
        let unresolved=try show(.init(document:doc,rail:r,ruler:req.ruler,documentID:req.documentID,
            revision:req.revision,number:"NEW",category:"K",origin:"甲",destination:"丙",
            departure:"07:00",latestDeparture:"07:00",clock:req.clock,rangeMode:false,
            avoidConflicts:true,searchLimit:0,durations:[:],maximumAdjustedTrains:0))
        #expect(!unresolved.canAdopt)
        #expect(unresolved.reviewWarnings.contains{$0.contains("绑定待核") && $0.contains("SLOW")})
    }

    @Test func cancelNeverFallsBack() async {
        for end:Int64 in [25200,25290] {
            let req=base.request(base.rail(),end:end)
            let task=Task.detached {
                while !Task.isCancelled {await Task.yield()}
                return CPSATPaintPlanner.preview(req)
            }
            task.cancel()
            guard case .cancelled=await task.value else {Issue.record("cancelled request produced preview");return}
        }
    }
}
