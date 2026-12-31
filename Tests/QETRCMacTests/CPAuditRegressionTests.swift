import Foundation
import Testing
@testable import QETRCMac

struct CPAuditRegressionTests {
    let base = CPSATPaintPlannerTests()

    @Test func legacySecondsAndDirection() throws {
        var r = base.rail()
        r.forbidSettings["综合维修"] = .init(different:false)
        r.forbids = [.init(name:"综合维修",from:"甲",to:"乙",start:420,end:480)]
        var root = try #require(JSONSerialization.jsonObject(with:QETRCFileEncoder.encode(base.request(r).document)) as? [String:Any])
        var line = try #require(root["line"] as? [String:Any])
        line["forbid"] = ["different":false,"nodes":[["fazhan":"甲","daozhan":"乙","begin":"07:00:10","end":"07:00:55"]]]
        root["line"] = line
        var doc = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject:root),fallbackName:"test")
        for _ in 0..<2 {
            let idx = try #require(ForbidPolicy.index(on:doc.railway,period:86400))
            for i in 0...1 {
                #expect(idx.overlaps(from:i,to:1-i,departure:25212,arrival:25250))
                #expect(!idx.overlaps(from:i,to:1-i,departure:25255,arrival:25260))
            }
            doc = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(doc),fallbackName:"test")
        }
    }

    @Test func fullDayProjectionCannotSilentlyDisappear() throws {
        var r = base.rail()
        let f = FourClockForbidTests()
        r.forbids = try [0,43200].map { (a:Int64) in
            let b = 43200-a
            return try f.row(#require(FourClockEnvelope.manual(a,b,a,b,period:86400)))
        }
        #expect(throws:EncodingError.self) { try QETRCFileEncoder.encode(base.request(r).document) }
    }

    @Test func responseBounds() {
        var model = CPSATModel()
        _ = model.variable("a",-1,1)
        #expect(model.accepts(["1"]))
        for values in [[],["1","0"],["2"],["-2"],["9223372036854775808"]] {
            #expect(!model.accepts(values))
        }
    }

    @MainActor @Test func adoptionIsAtomic() throws {
        let r = base.rail(), req = base.request(r)
        let ws = DiagramWorkspace(document:req.document)
        let rows = try RulerDirectScheduler.generate(railway:r,ruler:r.rulers[0],origin:"甲",destination:"丙",departure:req.clock,dwell:[:],periodHours:24)
        func adopt(_ name:String)->Bool {
            let t = Train(number:name,category:"K",origin:"甲",destination:"丙",color:.blue,stops:rows)
            return ws.commitRulerPaint(t,documentID:ws.session.documentID,revision:ws.session.revision,forbidRailwayID:r.id,paintRules:.legacyDiagnostic)
        }
        #expect(adopt("new"))
        #expect(ws.activeRailway.headwayRules == .legacyDiagnostic)
        let rev = ws.session.revision
        #expect(!adopt("collision"))
        #expect(ws.session.revision == rev)
        ws.undo()
        #expect(ws.document.trains.isEmpty && ws.activeRailway.headwayRules == r.headwayRules)
        ws.redo()
        #expect(ws.document.trains.count == 1)
    }

    @Test func unresolvedResource() {
        let r = base.rail(single:true)
        func row(_ name:String,_ minute:Int)->TimetableStop {
            .init(station:name,arrival:minute,departure:minute)
        }
        let old = Train(number:"EXP",category:"K",origin:"丙",destination:"甲",color:.blue,stops:[row("丙",420),row("甲",424)])
        let new = Train(number:"NEW",category:"K",origin:"甲",destination:"丙",color:.blue,stops:[row("甲",420),row("丙",424)])
        var doc = base.request(r,[old]).document
        doc.paths = [.init(name:"bad",note:"",startStation:"丙",segments:[.init(railwayName:"不存在",endStation:"甲")],trainNumbers:["EXP"],valid:true)]
        #expect(ExistingTrainAdjustmentAdvice.applying(.init(adjustments:[]),proposed:new,to:doc) == nil)
        doc.trains[0].stops = [row("X",420),row("Y",424)]
        #expect(ExistingTrainAdjustmentAdvice.applying(.init(adjustments:[]),proposed:new,to:doc) != nil)
    }

    @Test(.enabled(if:CPSATProcess.helper() != nil)) func widerWindowRetainsSolution() throws {
        var r = base.rail()
        r.forbids = [.init(name:"综合维修",from:"甲",to:"乙",start:1439,end:1)]
        for end:Int64 in [65,7200] {
            guard case .preview(let p) = CPSATPaintPlanner.compute(base.request(r,start:86395,end:end,cap:1)) else {
                Issue.record("missing midnight solution")
                return
            }
            #expect(p.departureShift == 65)
        }
    }
}
