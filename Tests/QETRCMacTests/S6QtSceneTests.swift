import Testing
import SwiftUI
@testable import QETRCMac

private let s6SceneProbe = ProcessInfo.processInfo.environment["QETRC_QT_SCENE_PROBE"]

@Test(.enabled(if: s6SceneProbe != nil), arguments: Array(0...60))
@MainActor func s6FrozenQtVisiblePathGeometry(_ scenario: Int) throws {
    var railway = Railway(name: "S6参考", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    if scenario == 9 { for i in railway.stations.indices { railway.stations[i].kilometer += 10 } }
    if scenario == 10 || scenario == 11 || scenario == 12 || scenario == 13 {
        railway.rulers = [.init(name:"纵坐标",intervals:[
            .init(from:"甲",to:"乙",runtime:600,startAllowance:0,stopAllowance:0)
        ],different:false)]
        railway.ordinateRulerName="纵坐标"
        if scenario != 10 { railway.rulers[0].intervals.append(.init(from:"乙",to:"丙",runtime:300,startAllowance:0,stopAllowance:0)) }
        if scenario == 12 { railway.stations[1].direction=2 }
        if scenario == 13 { railway.rulers[0].intervals[0].runtime=0;railway.rulers[0].intervals[0].startAllowance=30 }
    }
    if scenario == 14 { railway.preservedPayload["start_milestone"] = 10;for i in railway.stations.indices { railway.stations[i].kilometer += 10 } }
    let period = scenario == 2 ? 48 : 24
    let times: [(Int,Int)] = switch scenario {
    case 0: [(480,480),(490,500),(510,510)]
    case 1: [(1430,1430),(10,20),(30,30)]
    case 2: [(2870,2870),(10,20),(30,30)]
    case 3: [(470,470),(490,500),(610,610)]
    case 4: [(480,480),(490,500),(510,510)]
    case 5: [(1430,10),(20,20),(30,30)]
    case 6: [(480,480),(480,480),(480,480)]
    case 8: [(480,480),(480,480),(480,480)]
    default: [(0,0),(1,1),(2,2)]
    }
    var train = Train(number: "S6G", category: "客车", origin: "", destination: "", color: .blue,
                      stops: zip(railway.stations,times).map { .init(station:$0.0.name,arrival:$0.1.0,departure:$0.1.1) })
    if scenario == 8 { train.stops[0].arrivalSecond=50;train.stops[0].departureSecond=50;train.stops[1].arrivalSecond=10;train.stops[1].departureSecond=10;train.stops[2].arrivalSecond=20;train.stops[2].departureSecond=20 }
    train.colorHex=train.color.hexString
    var page = DiagramPage(name:"参考",railwayNames:[railway.name])
    page.startHour = scenario == 3 || scenario == 8 ? 8 : 0;page.endHour = scenario == 3 ? 10 : scenario == 8 ? 32 : period
    page.showTimeMark = 0;page.avoidLabelOverlap = false;page.showLineInStation = scenario != 4
    if scenario == 11 { train.origin="甲";train.destination="丙" }
    if (15...20).contains(scenario) { train.lineStyle=scenario-15;train.lineWidth=1.5 }
    if scenario == 22 { train.visible=false }
    if scenario == 23 { page.hiddenCategories=[train.category] }
    var doc = DiagramDocument(title:"S6",railways:[railway],pages:[page],trains:[train],options:.init(periodHours:period))
    if scenario == 24 || scenario == 25 {
        let second=Railway(name:"第二线",stations:[.init(name:"丙",kilometer:0),.init(name:"丁",kilometer:10)])
        doc.railways.append(second);doc.pages[0].railwayNames=[second.name,railway.name]
        doc.trains[0].stops.append(.init(station:"丁",arrival:3,departure:3))
        if scenario == 24 {
            doc.paths=[.init(name:"两线",note:"",startStation:"甲",segments:[.init(railwayName:railway.name,endStation:"丙",direction:0,mileage:20),.init(railwayName:second.name,endStation:"丁",direction:0,mileage:10)],trainNumbers:[train.number],valid:true)]
        }
    }
    if scenario == 26 { doc.trains[0].stops=Array(train.stops.prefix(1)) }
    if scenario == 27 { doc.railways[0].forbids=[.init(name:"综合维修",from:"甲",to:"乙",start:1430,end:10)];doc.railways[0].forbidSettings["综合维修"] = .init(different:false,downShow:true,upShow:true) }
    if scenario == 28 { doc.pages[0].preservedPayload["config"]=["train_font":"Helvetica,12,-1,5,700,0,0,0,0,0"] }
    if scenario == 29 || scenario == 30 {
        var second=Train(number:"S6H",category:train.category,origin:"",destination:"",color:.red,stops:train.stops)
        second.colorHex=second.color.hexString;doc.trains.append(second)
        doc.pages[0].avoidLabelOverlap=true;doc.pages[0].baseLabelHeight=10;doc.pages[0].stepLabelHeight=scenario == 29 ? 12 : 1
    }
    if scenario == 31 { doc.pages[0].railwayNames=[] }
    if (32...39).contains(scenario) || scenario == 44 || scenario == 45 || scenario == 53 {
        // New documents now use the official key after the separately
        // authorized minimal format correction. Qt must actually see routes.
        #expect(doc.routingStorageKey == "circuits")
        doc.trains[0].origin="甲";doc.trains[0].destination="丙"
        var following=Train(number:"S6H",category:train.category,origin:"丙",destination:"甲",color:.red,
                            stops:[.init(station:"丙",arrival:3,departure:3),.init(station:"乙",arrival:4,departure:4),.init(station:"甲",arrival:5,departure:5)])
        following.colorHex=following.color.hexString
        if scenario == 33 {
            doc.trains[0].stops[0].arrival=1430;doc.trains[0].stops[0].departure=1430
            doc.trains[0].stops[1].arrival=1435;doc.trains[0].stops[1].departure=1435
            doc.trains[0].stops[2].arrival=1438;doc.trains[0].stops[2].departure=1438
        }
        if scenario == 35 {
            let second=Railway(name:"连接线",stations:[.init(name:"丙",kilometer:0),.init(name:"丁",kilometer:10)])
            doc.railways.append(second);doc.pages[0].railwayNames.append(second.name)
            following.destination="丁";following.stops=[.init(station:"丙",arrival:3,departure:3),.init(station:"丁",arrival:5,departure:5)]
        }
        if scenario == 37 { for i in following.stops.indices { following.stops[i].arrival+=2;following.stops[i].departure+=2 } }
        if scenario == 44 || scenario == 45 { doc.pages[0].hideEndLabelLink=true }
        if scenario == 45 { following.origin="外站" }
        if scenario == 53 {
            for i in following.stops.indices { following.stops[i].arrival+=117;following.stops[i].departure+=117 }
            doc.pages[0].linkLineLabelType=0
        }
        doc.trains.append(following)
        doc.routings=[.init(name:"交路S6",model:"",owner:"",note:"",entries:[.init(trainNumber:train.number,link:true,virtual:false),.init(trainNumber:following.number,link:true,virtual:false)])]
        if scenario != 53 { doc.pages[0].linkLineLabelType=2 }
        if scenario == 34 || scenario == 35 { doc.pages[0].trainNameMarkStyle=1 }
        if scenario == 36 || scenario == 37 { doc.pages[0].maxLinkLineDuration=1 }
        if scenario == 38 || scenario == 39 { doc.pages[0].showLinkLines=1 }
    }
    if scenario == 40 {
        doc.trains[0].stops=[.init(station:"甲",arrival:0,departure:0),.init(station:"乙",arrival:1,departure:1),.init(station:"甲",arrival:2,departure:2),.init(station:"丙",arrival:3,departure:3)]
    }
    if scenario == 41 {
        doc.paths=[.init(name:"甲径路",note:"",startStation:"甲",segments:[.init(railwayName:railway.name,endStation:"丙",direction:0,mileage:20)],trainNumbers:[train.number],valid:true),.init(name:"乙径路",note:"",startStation:"甲",segments:[.init(railwayName:railway.name,endStation:"丙",direction:0,mileage:20)],trainNumbers:[train.number],valid:true)]
    }
    if scenario == 42 { doc.options.periodHours=48;doc.pages[0].startHour=46;doc.pages[0].endHour=2;doc.trains[0].stops=[.init(station:"甲",arrival:2870,departure:2870),.init(station:"乙",arrival:10,departure:20),.init(station:"丙",arrival:30,departure:30)] }
    if scenario == 46 {
        let second=Railway(name:"接续第二线",stations:[.init(name:"丙",kilometer:0),.init(name:"丁",kilometer:10)])
        doc.railways.append(second);doc.pages[0].railwayNames.append(second.name)
        doc.trains[0].origin="丙";doc.trains[0].destination="甲"
        doc.trains[0].stops=[.init(station:"丙",arrival:0,departure:0),.init(station:"甲",arrival:1,departure:1)]
        var following=Train(number:"S6H",category:train.category,origin:"甲",destination:"丁",color:.red,stops:[.init(station:"甲",arrival:2,departure:2),.init(station:"乙",arrival:3,departure:3),.init(station:"丙",arrival:4,departure:4),.init(station:"丁",arrival:5,departure:5)])
        following.colorHex=following.color.hexString;doc.trains.append(following)
        doc.paths=[.init(name:"跨线接续",note:"",startStation:"甲",segments:[.init(railwayName:railway.name,endStation:"丙",direction:0,mileage:20),.init(railwayName:second.name,endStation:"丁",direction:0,mileage:10)],trainNumbers:[following.number],valid:true)]
        doc.routings=[.init(name:"跨线交路",model:"",owner:"",note:"",entries:[.init(trainNumber:train.number,link:true,virtual:false),.init(trainNumber:following.number,link:true,virtual:false)])]
        doc.pages[0].trainNameMarkStyle=1;doc.pages[0].linkLineLabelType=2
    }
    if scenario == 47 || scenario == 48 || scenario == 57 {
        doc.trains[0].lineStyle=2;doc.trains[0].lineWidth=scenario == 47 ? 4 : 0.5
        doc.trains[0].stops=[.init(station:"甲",arrival:0,departure:0),.init(station:"乙",arrival:120,departure:120),.init(station:"丙",arrival:240,departure:240)]
    }
    if (49...51).contains(scenario) {
        var second=Train(number:"S6H",category:train.category,origin:train.origin,destination:train.destination,color:.red,stops:train.stops)
        second.colorHex=second.color.hexString;doc.trains.append(second)
    }
    if scenario == 52 {
        doc.pages[0].preservedPayload["config"]=["train_font":"QETRCUnavailableFontS6,9,-1,5,400,0,0,0,0,0,0,0,0,0,100,1"]
    }
    if scenario == 54 {
        doc.typeRules=[.init(category:train.category,pattern:"S6",passenger:false),.init(category:"另一类",pattern:"H",passenger:false)]
        doc.typeStyles=[train.category:.init(colorHex:train.colorHex!,lineStyle:1,lineWidth:0),"另一类":.init(colorHex:"#008000",lineStyle:1,lineWidth:1)]
    }
    if scenario == 55 { doc.trains[0].category="高速";doc.pages[0].validWidth=12 }
    if scenario == 58 { doc.trains[0].category="高速" }
    if scenario == 59 || scenario == 60 {
        doc.trains[0].lineStyle=0;doc.trains[0].lineWidth=2
        doc.pages[0].validWidth=scenario == 59 ? 5 : 1
    }
    // Exercise the actual page presentation adapter, including label policy,
    // rather than a hand-maintained subset of renderer defaults.
    let workspace=DiagramWorkspace(document:doc)
    if scenario == 21 { workspace.selectedTrainID=doc.trains[0].id }
    if scenario == 38 { workspace.selectedTrainID=doc.trains[1].id }
    if scenario == 50 { workspace.selectedTrainID=doc.trains[0].id }
    if scenario == 51 { workspace.selectedTrainID=doc.trains[1].id }
    let renderer=workspace.diagramRenderer(scope:scenario == 21 || scenario == 38 || scenario == 50 || scenario == 51 ? .currentView : .fullPage)
    var input: [String:Any] = ["document":try JSONSerialization.jsonObject(with:QETRCFileEncoder.encode(doc,pretty:false))]
    let rasterDPR:CGFloat=(56...58).contains(scenario) ? 2 : 1
    input["raster_dpr"]=rasterDPR
    if scenario == 21 { input["selected_train"]=0 }
    if scenario == 38 { input["selected_train"]=1 }
    if scenario == 50 { input["selected_train"]=0 }
    if scenario == 51 { input["selected_train"]=1 }
    var hitQueries:[CGPoint]=[]
    if (49...51).contains(scenario) || scenario == 54 || scenario == 55 || scenario == 59 || scenario == 60 {
        let stroke=try #require(renderer.makeScene().strokes.first)
        let point=try #require(renderer.makeScene().points.first { $0.index == 1 })
        hitQueries=[.init(x:(stroke.from.x+stroke.to.x)/2,y:(stroke.from.y+stroke.to.y)/2),point.position,.init(x:renderer.leftMargin-10,y:(stroke.from.y+stroke.to.y)/2)]
        input["hit_queries"]=hitQueries.map { [$0.x,$0.y] }
        if scenario == 54 {
            hitQueries.append(.init(x:hitQueries[0].x+0.4,y:hitQueries[0].y))
            input["hit_queries"]=hitQueries.map { [$0.x,$0.y] }
        }
        if scenario == 55 {
            hitQueries.append(.init(x:hitQueries[0].x+7,y:hitQueries[0].y))
            input["hit_queries"]=hitQueries.map { [$0.x,$0.y] }
        }
        if scenario == 59 || scenario == 60 {
            let dx=stroke.to.x-stroke.from.x,dy=stroke.to.y-stroke.from.y
            let length=hypot(dx,dy)
            for offset:CGFloat in [0.4,1.2] {
                hitQueries.append(.init(x:hitQueries[0].x-dy/length*offset,y:hitQueries[0].y+dx/length*offset))
            }
            input["hit_queries"]=hitQueries.map { [$0.x,$0.y] }
        }
    }
    if scenario == 53 {
        let scene=renderer.makeScene(),annotation=renderer.annotations(in:scene)
        let connection=try #require(renderer.connectionGeometry(in:scene,annotations:annotation).first)
        let lane=try #require(connection.polylines.first)
        let horizontal=try #require(zip(lane,lane.dropFirst()).first { $0.0.y == $0.1.y && abs($0.0.x-$0.1.x)>20 })
        hitQueries=[.init(x:(horizontal.0.x+horizontal.1.x)/2,y:horizontal.0.y)]
        input["hit_queries"]=hitQueries.map { [$0.x,$0.y] }
    }
    var evidence:URL?
    if let directory=ProcessInfo.processInfo.environment["QETRC_S6_SCENE_EVIDENCE"] {
        let path=URL(fileURLWithPath:directory).appendingPathComponent("case-\(scenario)")
        try FileManager.default.createDirectory(at:path,withIntermediateDirectories:false)
        try QETRCFileEncoder.encode(doc,pretty:true).write(to:path.appendingPathComponent("input.pyetgr"))
        input["png"]=path.appendingPathComponent("qt.png").path;input["pdf"]=path.appendingPathComponent("qt.pdf").path;evidence=path
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:folder) }
    let stdout = folder.appendingPathComponent("out.json"),stderr = folder.appendingPathComponent("err.log")
    FileManager.default.createFile(atPath:stdout.path,contents:nil);FileManager.default.createFile(atPath:stderr.path,contents:nil)
    let p=Process(),pipe=Pipe();p.executableURL=URL(fileURLWithPath:try #require(s6SceneProbe))
    p.standardInput=pipe;p.standardOutput=try FileHandle(forWritingTo:stdout);p.standardError=try FileHandle(forWritingTo:stderr)
    try p.run();try pipe.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:input));try pipe.fileHandleForWriting.close();p.waitUntilExit()
    if let evidence {
        try Data(contentsOf:stdout).write(to:evidence.appendingPathComponent("qt-stdout.json"))
        try Data(contentsOf:stderr).write(to:evidence.appendingPathComponent("qt-stderr.log"))
    }
    if scenario == 31 {
        // Swift's bounded empty-page policy is independently asserted. The
        // official widget has an uninitialized pointer on this input; the
        // harness refuses it explicitly, not as claimed Qt equivalence.
        #expect(renderer.railways.isEmpty && renderer.makeScene().strokes.isEmpty)
        #expect(renderer.makeScene().diagnostics.isEmpty && renderer.chartHeight == 30)
        #expect(p.terminationStatus == 0)
        let refusal=try #require(JSONSerialization.jsonObject(with:Data(contentsOf:stdout)) as? [String:Any])
        #expect(refusal["reference_status"] as? String == "unsafe_empty_page")
        #expect(refusal["official_render_executed"] as? Bool == false)
        return
    }
    #expect(p.terminationStatus == 0,"Qt stderr: \((try? String(contentsOf:stderr,encoding:.utf8)) ?? "")")
    let result=try #require(JSONSerialization.jsonObject(with:Data(contentsOf:stdout)) as? [String:Any])
    // Public Qt native-key output independently confirms the Cocoa convention
    // used by the Swift gesture adapter, alongside the frozen mapper source.
    #expect((result["mac_ctrl_native_shortcut"] as? String)?.contains("⌘") == true)
    #expect((result["mac_meta_native_shortcut"] as? String)?.contains("⌃") == true)
    #expect(result["qt_mac_dont_swap_ctrl_meta"] as? Bool == false)
    if scenario == 52 {
        #expect(!renderer.typography.substitutions.isEmpty)
        #expect(renderer.typography.substitutions.contains { $0.contains("QETRCUnavailableFontS6") })
    }
    if !hitQueries.isEmpty {
        let hits=try #require(result["hit_results"] as? [[String:Any]])
        #expect(hits.count == hitQueries.count)
        for (point,hit) in zip(hitQueries,hits) {
            let nativeIndex=try #require(hit["train_index"] as? Int)
            let nativeID=doc.trains.indices.contains(nativeIndex) ? doc.trains[nativeIndex].id : nil
            let view=renderer.viewPoint(fromScene:point)
            #expect(renderer.nearestTrain(to:view) == nativeID)
            let kind=try #require(hit["point_kind"] as? Int)
            #expect(renderer.nearestScenePoint(to:view)?.trainID == (kind >= 0 ? nativeID : nil))
        }
    }
    if let evidence {
        try Data(contentsOf:stdout).write(to:evidence.appendingPathComponent("qt-scene.json"))
        try #require(DiagramExport.png(renderer:renderer,scale:rasterDPR)).write(to:evidence.appendingPathComponent("swift.png"))
        try #require(DiagramExport.pdf(renderer:renderer)).write(to:evidence.appendingPathComponent("swift.pdf"))
    }
    #expect(abs(renderer.chartWidth - (try #require(result["width"] as? Double))) < 0.01)
    #expect(abs(renderer.chartHeight - (try #require(result["height"] as? Double))) < 0.01)
    let sceneObjects=try #require(result["scene_objects"] as? [[String:Any]])
    let runs=try #require(result["runs"] as? [[String:Any]])
    let grid=sceneObjects.filter { $0["kind"] as? String == "line" }
    if scenario == 27 {
        let rects=sceneObjects.filter { $0["kind"] as? String == "rect" && $0["brush_style"] as? Int == 14 }
        let regions=renderer.forbidRegions()
        #expect(regions.count == rects.count && regions.count == 2)
        for region in regions {
            #expect(region.hatch == .cross && !region.construction)
            #expect(rects.contains { row in
                guard let frame=row["frame"] as? [Double],frame.count == 4 else { return false }
                return abs(frame[0]-region.frame.minX)<0.01 && abs(frame[1]-region.frame.minY)<0.01 && abs(frame[2]-region.frame.width)<0.01 && abs(frame[3]-region.frame.height)<0.01 && row["brush_color"] as? String == "#c8555555"
            })
        }
    }
    let qtAllText=sceneObjects.filter { $0["kind"] as? String == "text" && ($0["text"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty == false }
    let qtStatic=qtAllText.filter { $0["train_owned"] as? Bool != true }
    var decorations=renderer.decorations().filter { $0.kind == .text && !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    #expect(decorations.map(\.text).sorted() == qtStatic.compactMap { $0["text"] as? String }.sorted())
    for object in qtStatic {
        let value=try #require(object["text"] as? String),frame=try #require(object["frame"] as? [Double])
        let index=try #require(decorations.indices.filter { decorations[$0].text == value }.min {
            hypot(decorations[$0].frame.minX-frame[0],decorations[$0].frame.minY-frame[1]) < hypot(decorations[$1].frame.minX-frame[0],decorations[$1].frame.minY-frame[1])
        })
        let actual=decorations.remove(at:index).frame
        #expect(abs(actual.minX-frame[0])<=0.5 && abs(actual.minY-frame[1])<=0.5,"static \(value) Swift \(actual) Qt \(frame)")
        #expect(abs(actual.width-frame[2])<=0.5 && abs(actual.height-frame[3])<=0.5,"static bounds \(value) Swift \(actual) Qt \(frame)")
    }

    func hasGridSegment(_ a:CGPoint,_ b:CGPoint,_ width:Double) -> Bool {
        grid.contains { line in
            guard let p=line["from"] as? [Double],let q=line["to"] as? [Double],p.count == 2,q.count == 2,
                  let w=line["width"] as? Double else { return false }
            return abs(p[0]-a.x)<0.01 && abs(p[1]-a.y)<0.01 && abs(q[0]-b.x)<0.01 && abs(q[1]-b.y)<0.01 && abs(w-width)<0.01
        }
    }
    for line in renderer.verticalGridLines() {
        let x=renderer.timePosition(minute:Int(line.minute))
        for range in renderer.gridYRanges {
            // Boundary hour lines can be represented by the page rectangle;
            // interior grid lines must be real Qt scene line objects.
            if x > renderer.leftMargin && x < renderer.chartWidth-renderer.rightMargin {
                #expect(hasGridSegment(.init(x:x,y:range.lowerBound),.init(x:x,y:range.upperBound),Double(renderer.gridLineWidth(for:line))))
            }
        }
    }
    let rails=try #require(result["railways"] as? [[String:Any]])
    for rail in rails {
        let referenceStations=try #require(rail["stations"] as? [[String:Any]])
        let actualRail=try #require(renderer.railways.first { $0.name == rail["name"] as? String })
        for station in referenceStations {
            let index=try #require(actualRail.stations.firstIndex { $0.name == station["name"] as? String })
            let y=try #require(renderer.stationCoordinates[actualRail.id]?[index])
            #expect(abs(y - (try #require(station["y"] as? Double))) < 0.01)
        }
    }
    let qtText=runs.flatMap { $0["objects"] as? [[String:Any]] ?? [] }.filter { $0["kind"] as? String == "text" }.compactMap { $0["text"] as? String }.sorted()
    #expect(renderer.labels(in:renderer.makeScene()).map(\.text).sorted() == qtText)
    var labels=renderer.labels(in:renderer.makeScene())
    for object in runs.flatMap({ $0["objects"] as? [[String:Any]] ?? [] }) where object["kind"] as? String == "text" {
        let text=try #require(object["text"] as? String)
        let origin=CGPoint(x:try #require(object["x"] as? Double),y:try #require(object["y"] as? Double))
        let index=try #require(labels.indices.filter { labels[$0].text == text }.min {
            hypot(labels[$0].frame.minX-origin.x,labels[$0].frame.minY-origin.y) < hypot(labels[$1].frame.minX-origin.x,labels[$1].frame.minY-origin.y)
        })
        let label=labels.remove(at:index)
        #expect(abs(label.frame.minX-origin.x)<=0.5 && abs(label.frame.minY-origin.y)<=0.5,"scenario \(scenario) \(label.kind) Swift \(label.frame) Qt \(origin)")
        #expect(abs(label.frame.width-(try #require(object["width"] as? Double)))<=0.5)
        #expect(abs(label.frame.height-(try #require(object["height"] as? Double)))<=0.5)
    }


    var expected: [String:[(CGPoint,CGPoint)]] = [:]
    for run in runs {
        let key="\(try #require(run["train_index"] as? Int))|\(try #require(run["railway"] as? String))"
        let objects=try #require(run["objects"] as? [[String:Any]])
        let elements=try #require(objects.first { $0["kind"] as? String == "line" }?["elements"] as? [[String:Any]])
        var last: CGPoint?
        for e in elements {
            let point=CGPoint(x:try #require(e["x"] as? Double),y:try #require(e["y"] as? Double))
            if e["type"] as? Int == 1,let previous=last,previous != point { expected[key,default:[]].append((previous,point)) }
            last=point
        }
    }
    var actual:[String:[DiagramScene.Stroke]]=[:]
    for stroke in renderer.makeScene().strokes {
        let ti=try #require(doc.trains.firstIndex { $0.id == stroke.trainID })
        let run=try #require(renderer.bindings.trains[stroke.trainID]?.runs[stroke.runIndex])
        let rail=try #require(doc.railways.first { $0.id == run.railwayID })
        actual["\(ti)|\(rail.name)",default:[]].append(stroke)
    }
    #expect(Set(actual.keys) == Set(expected.keys))
    for (key,segments) in expected {
        let strokes=actual[key] ?? []
        #expect(strokes.count == segments.count)
        for (a,b) in zip(strokes,segments) {
            #expect(abs(a.from.x-b.0.x)<0.01 && abs(a.from.y-b.0.y)<0.01)
            #expect(abs(a.to.x-b.1.x)<0.01 && abs(a.to.y-b.1.y)<0.01)
        }
    }
}
