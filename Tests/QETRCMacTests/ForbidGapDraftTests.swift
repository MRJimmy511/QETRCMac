import AppKit
import Foundation
import Testing
@testable import QETRCMac

struct ForbidGapDraftTests {
    private func legTrain(_ number:String,_ a:Int64,_ b:Int64,down:Bool=true)->Train {
        let first=down ? "甲":"乙",last=down ? "乙":"甲"
        func row(_ name:String,_ seconds:Int64)->TimetableStop {
            let t=TrainTimeValue(secondsSinceStart:seconds)!
            return .init(station:name,arrivalTime:.init(t),departureTime:.init(t))
        }
        return Train(number:number,category:"K",origin:first,destination:last,color:.red,colorHex:"#FF0000",lineWidth:3,stops:[row(first,a),row(last,b)])
    }
    @Test @MainActor func manualWindowRoundingDirectionAndUndo() throws {
        var rail=Railway(name:"手动",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10,prevSingle:false)])
        let before=legTrain("A",86100,86295),after=legTrain("B",1845,1920)
        let other=legTrain("UP",60,120,down:false)
        let doc=DiagramDocument(title:"手动",railways:[rail],pages:[],trains:[before,after,other])
        let leg=RailwayLeg(from:0,to:1)
        let records=try ForbidGapDraft.passages(document:doc,railway:rail,leg:leg,category:"综合维修")
        #expect(records.map(\.number).sorted()==["A","B"])
        let a=try #require(records.first(where:{$0.trainID==before.id})),b=try #require(records.first(where:{$0.trainID==after.id}))
        let gap=try ForbidGapDraft.make(document:doc,railway:rail,leg:leg,category:"综合维修",beforeID:a.id,afterID:b.id)
        #expect(gap.exactBegin==86100 && gap.exactEnd==1845)
        #expect(gap.window.start==1435 && gap.window.end==32)
        #expect(gap.window.from=="甲" && gap.window.to=="乙")
        let ws=DiagramWorkspace(document:doc),rev=ws.session.revision
        #expect(ws.commitForbidGap(railwayID:rail.id,revision:rev,leg:leg,category:"综合维修",beforeID:a.id,afterID:b.id))
        #expect(ws.document.railway.forbids.count==1 && ws.document.railway.forbidSettings==rail.forbidSettings)
        #expect(ws.document.trains.map(\.stops)==doc.trains.map(\.stops))
        #expect(!ws.commitForbidGap(railwayID:rail.id,revision:rev,leg:leg,category:"综合维修",beforeID:a.id,afterID:b.id))
        ws.undo();#expect(ws.document.railway.forbids.isEmpty)
        ws.redo();#expect(ws.document.railway.forbids.first?.start==1435)
        rail.stations[1].prevSingle=true
        var single=doc;single.railways=[rail]
        #expect(throws:ForbidGapDraft.Problem.occupied) {
            try ForbidGapDraft.make(document:single,railway:rail,leg:leg,category:"综合维修",beforeID:a.id,afterID:b.id)
        }
        rail.stations[1].prevSingle=false
        rail.forbidSettings["综合维修"] = .init(different:false)
        single.railways=[rail]
        #expect(try ForbidGapDraft.make(document:single,railway:rail,leg:leg,category:"综合维修",beforeID:a.id,afterID:b.id).window.fourClock != nil)
    }
    @Test func rejectsSubminuteOverlappingOrInterveningTrain() throws {
        let rail=Railway(name:"窄",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10)])
        let leg=RailwayLeg(from:0,to:1)
        let prev=legTrain("A",30,75),next=legTrain("B",100,160)
        var doc=DiagramDocument(title:"窄",railways:[rail],pages:[],trains:[prev,next])
        let rows=try ForbidGapDraft.passages(document:doc,railway:rail,leg:leg,category:"综合施工")
        let a=try #require(rows.first(where:{$0.trainID==prev.id})),b=try #require(rows.first(where:{$0.trainID==next.id}))
        let envelope=try #require(ForbidGapDraft.make(document:doc,railway:rail,leg:leg,category:"综合施工",beforeID:a.id,afterID:b.id).window.fourClock)
        #expect(envelope.fromStart==30 && envelope.toStart==75 && envelope.fromEnd==100 && envelope.toEnd==160)
        doc.trains.append(legTrain("C",76,95))
        #expect(throws:ForbidGapDraft.Problem.occupied) {
            try ForbidGapDraft.make(document:doc,railway:rail,leg:leg,category:"综合施工",beforeID:a.id,afterID:b.id)
        }
        doc.trains.removeLast()
        var overlapping=doc.trains[1]
        overlapping.stops[0].arrivalTime = .init(TrainTimeValue(secondsSinceStart:60)!)
        overlapping.stops[0].departureTime = overlapping.stops[0].arrivalTime
        doc.trains[1]=overlapping
        #expect(try ForbidGapDraft.make(document:doc,railway:rail,leg:leg,category:"综合施工",beforeID:a.id,afterID:b.id).window.fourClock != nil)
    }
    @Test func fourClockPersistenceAndConservativeOldReader() throws {
        var rail=Railway(name:"保存",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10,prevSingle:true)])
        let e=try #require(FourClockEnvelope.manual(86390,90,15,115,period:86400))
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:0,end:1,fourClock:e),
                       .init(name:"综合维修",from:"甲",to:"乙",start:60,end:120)]
        rail.forbidSettings["综合维修"] = .init(different:false,downShow:true,upShow:false)
        let doc=DiagramDocument(title:"保存",railways:[rail],pages:[],trains:[])
        let data=try QETRCFileEncoder.encode(doc)
        let read=try QETRCFileDecoder.decode(data,fallbackName:"保存")
        #expect(read.railway.forbids.count==2)
        #expect(read.railway.forbids.first?.fourClock==e)
        #expect(read.railway.forbidSettings["综合维修"]==rail.forbidSettings["综合维修"])
        let root=try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let line=try #require(root["line"] as? [String:Any])
        let payload=try #require(line["forbid"] as? [String:Any])
        #expect(payload["different"] as? Bool==true)
        let rows=try #require(payload["nodes"] as? [[String:Any]])
        #expect(rows.count==2 && rows.allSatisfy{$0["begin"] as? String=="23:59:00" && $0["end"] as? String=="02:00:00"})
        let extensionData=try #require(payload["qetrc_mac_legacy_settings"] as? [String:Any])
        #expect((extensionData["exact_nodes"] as? [[String:Any]])?.count==2)
        #expect(extensionData["old_reader_unsupported"] as? Bool==false)
        var future=root,changed=line,changedPayload=payload,changedExt=extensionData
        changedExt["version"]=99;changedPayload["qetrc_mac_legacy_settings"]=changedExt
        changed["forbid"]=changedPayload;future["line"]=changed
        let futureData=try JSONSerialization.data(withJSONObject:future)
        #expect(throws:QETRCFileDecoder.DecodeError.unsupportedForbidSet) {
            try QETRCFileDecoder.decode(futureData,fallbackName:"新格式")
        }
        let unknown=Data("{\"version\":99,\"opaque\":42}".utf8)
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:0,end:1,unknownFourClockPayload:unknown)]
        let newDoc=DiagramDocument(title:"未知",railways:[rail],pages:[],trains:[])
        let raw=try QETRCFileEncoder.encode(newDoc)
        let result=try QETRCFileDecoder.decodeWithDiagnostics(raw,fallbackName:"未知")
        let preserved=try #require(result.document.railway.forbids.first?.unknownFourClockPayload)
        let payload2=try #require(JSONSerialization.jsonObject(with:preserved) as? [String:Int])
        #expect(payload2==["version":99,"opaque":42])
        #expect(result.diagnostics.contains{$0.code == .unsupportedForbidEnvelope})
    }

    @Test @MainActor func slopedGeometryUsesActualEndpointsAndClipping() throws {
        var rail=Railway(name:"斜窗",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10,prevSingle:false)])
        let e=try #require(FourClockEnvelope.manual(86100,120,300,720,period:86400))
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:1435,end:12,fourClock:e)]
        rail.forbidSettings["综合维修"] = .init(different:false,downShow:true,upShow:true)
        let r=DiagramRenderer(railways:[rail],trains:[],paths:[],selectedTrainID:nil,scale:1,startHour:23,endHour:1,maxPassedStations:3,secondsPerPixel:25,periodHours:24)
        let regions=r.forbidRegions()
        #expect(regions.count==1 && regions.first?.hatch == .forward)
        let vertices=try #require(regions.first?.polygon)
        #expect(vertices.count==4 && vertices.allSatisfy{$0.x>=r.leftMargin && $0.x<=r.chartWidth-r.rightMargin})
        #expect(vertices[0].x != vertices[3].x)
    }
    @Test @MainActor func sparseHatchBehindRedTrainStroke() throws {
        var rail=Railway(name:"阴影",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10,prevSingle:false)])
        rail.forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:420,end:430),.init(name:"综合施工",from:"乙",to:"甲",start:430,end:440)]
        rail.forbidSettings=["综合维修":.init(different:true,downShow:true,upShow:true),"综合施工":.init(different:true,downShow:true,upShow:true)]
        let train=legTrain("RED",25200,26400)
        func renderer(_ line:Railway)->DiagramRenderer {
            DiagramRenderer(railways:[line],trains:[train],paths:[],selectedTrainID:nil,scale:1,startHour:7,endHour:8,maxPassedStations:3,secondsPerPixel:25,periodHours:24)
        }
        let drawn=renderer(rail).forbidRegions()
        #expect(drawn.count==2 && drawn[0].hatch == .forward && drawn[1].hatch == .backward)
        #expect(DiagramForbidRegion.hatchSpacing>=16 && DiagramForbidRegion.hatchStrokeWidth<=0.5 && DiagramForbidRegion.hatchOpacity<=0.25)
        rail.stations[1].prevSingle=true
        #expect(renderer(rail).forbidRegions().allSatisfy{$0.hatch == .cross})
        rail.stations[1].prevSingle=false
        var noWindows=rail;noWindows.forbids=[]
        func countRed(_ line:Railway)throws->Int {
            let r=renderer(line)
            #expect(!(r.makeScene().strokesByTrain[train.id] ?? []).isEmpty)
            let data=try #require(DiagramExport.png(renderer:r))
            let bitmap=try #require(NSBitmapImageRep(data:data))
            var count=0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                       c.redComponent>0.7 && c.redComponent>c.greenComponent+0.3 && c.redComponent>c.blueComponent+0.3 {count+=1}
                }
            }
            return count
        }
        let baseline=try countRed(noWindows),withWindows=try countRed(rail)
        print("HATCH red pixels baseline",baseline,"with windows",withWindows)
        #expect(baseline>0 && withWindows>=baseline-2)
    }
}
