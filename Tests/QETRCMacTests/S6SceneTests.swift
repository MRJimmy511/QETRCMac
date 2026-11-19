import Testing
import SwiftUI
import AppKit
import PDFKit
@testable import QETRCMac

@Test @MainActor func s6InheritedTrainPenAndExplicitZeroTypePenRemainDistinct() throws {
    var doc=DiagramDocument.preview
    doc.trains[0].lineWidth=0
    let workspace=DiagramWorkspace(document:doc)
    let initial=workspace.diagramRenderer(scope:.fullPage)
    // The frozen built-in 高速 type has a 1.5-point pen; do not collapse all
    // inherited widths to one point merely to make programmatic trains visible.
    #expect(initial.effectiveLineWidth(for:doc.trains[0]) == 1.5)
    doc.typeStyles[doc.trains[0].category] = .init(colorHex:"#008000",lineStyle:1,lineWidth:0)
    let cosmetic=DiagramWorkspace(document:doc).diagramRenderer(scope:.fullPage)
    #expect(cosmetic.effectiveLineWidth(for:doc.trains[0]) == 0)
    #expect(doc.trains[0].lineWidth == 0)
}

@Test @MainActor func s6ExplicitOutputPageUsesItsOwnRailwayOrder() throws {
    var doc=DiagramDocument.preview
    let second=Railway(name:"独立页面线路",stations:[.init(name:"甲",kilometer:0),.init(name:"乙",kilometer:10)])
    doc.railways.append(second);doc.pages.append(.init(name:"第二页",railwayNames:[second.name]))
    let workspace=DiagramWorkspace(document:doc)
    let before=workspace.session.revision,selected=workspace.selectedPageID
    let output=workspace.diagramRenderer(scope:.fullPage,page:doc.pages[1])
    #expect(output.railways.map(\.id) == [second.id])
    #expect(workspace.selectedPageID == selected && workspace.session.revision == before)
}

@Test @MainActor func s6OverlappingTrainsHonorPaintOrderAndVisibleHandles() throws {
    var doc=DiagramDocument.preview
    let first=try #require(doc.trains.first)
    let second=Train(number:"重叠车",category:first.category,origin:first.origin,destination:first.destination,color:.red,stops:first.stops)
    doc.trains=[first,second]
    let workspace=DiagramWorkspace(document:doc)
    let initial=workspace.diagramRenderer(scope:.currentView)
    let stroke=try #require(initial.makeScene().strokes.first)
    let middle=CGPoint(x:(stroke.from.x+stroke.to.x)/2,y:(stroke.from.y+stroke.to.y)/2)
    #expect(initial.nearestTrain(to:middle) == second.id)
    let point=try #require(initial.makeScene().points.first { $0.index == 1 })
    #expect(initial.nearestScenePoint(to:point.position) == nil)
    workspace.selectedTrainID=first.id
    let selected=workspace.diagramRenderer(scope:.currentView)
    #expect(selected.nearestTrain(to:middle) == first.id)
    #expect(selected.nearestScenePoint(to:point.position)?.trainID == first.id)
    // Move vertically: a nearby departure handle can legitimately lie four
    // points to the right of the arrival handle on this real timetable.
    #expect(selected.nearestScenePoint(to:.init(x:point.position.x,y:point.position.y+4)) == nil)
}

@Test @MainActor func s6ExtremeFontWeightsAreBoundedAndDiagnosed() {
    for weight in [Int.min,Int.max] {
        for suffix in ["0,0,0,0,0","0,0,0,0,0,0,0,0,0,100,1"] {
            let raw="Sans Serif,9,-1,5,\(weight),\(suffix)"
            let fonts=DiagramTypography(config:["train_font":raw])
            #expect(fonts.train.pointSize.isFinite && fonts.train.pointSize > 0)
            #expect(!fonts.substitutions.isEmpty)
        }
    }
}

@Test @MainActor func s6NewDocumentWritesOfficialRoutingKeyAndPreservesLoadedAlias() throws {
    var doc=DiagramDocument.preview
    doc.routings=[.init(name:"新建交路",model:"",owner:"",note:"",entries:doc.trains.map { .init(trainNumber:$0.number,link:true,virtual:false) })]
    let root=try #require(JSONSerialization.jsonObject(with:QETRCFileEncoder.encode(doc,pretty:false)) as? [String:Any])
    #expect((root["circuits"] as? [[String:Any]])?.count == 1)
    #expect(root["routings"] == nil)
    var old=root
    old["routings"]=try #require(root["circuits"] ?? root["routings"]);old.removeValue(forKey:"circuits")
    let loaded=try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject:old),fallbackName:"原始别名")
    let saved=try #require(JSONSerialization.jsonObject(with:QETRCFileEncoder.encode(loaded,pretty:false)) as? [String:Any])
    #expect(saved["circuits"] == nil && (saved["routings"] as? [[String:Any]])?.count == 1)
}

@Test @MainActor func s6PersistedTypeSelectionAndExplicitVisibilityCommandAreDistinct() throws {
    var document=DiagramDocument.preview
    let category=try #require(document.trains.first?.category)
    document.pages[0].hiddenCategories=[category]
    let workspace=DiagramWorkspace(document:document)
    #expect(!workspace.diagramRenderer(scope:.fullPage).makeScene().strokes.isEmpty)
    let original=workspace.session.revision
    workspace.setCategory(category,hiddenOnActivePage:true)
    #expect(workspace.document.trains.filter { $0.category == category }.allSatisfy { !$0.visible })
    #expect(workspace.session.revision != original)
    let changed=workspace.session.revision
    workspace.setCategory(category,hiddenOnActivePage:true)
    #expect(workspace.session.revision == changed)
    workspace.undo()
    #expect(workspace.document.trains.filter { $0.category == category }.allSatisfy { $0.visible })
    workspace.redo()
    let restored=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document,pretty:false),fallbackName:"S6 visibility")
    #expect(restored.pages[0].hiddenCategories.contains(category))
    #expect(restored.trains.filter { $0.category == category }.allSatisfy { !$0.visible })
}

@Test @MainActor func s6QtLegacyFontWeightAndFallbackMetrics() {
    // Actual Qt 6.7.3 QFont::fromString / QGraphicsSimpleTextItem results,
    // archived in font-samples-glyphs-01-output.json. Ten-field weights use
    // the legacy 0...99 scale; 400 therefore resolves to Black, not Normal.
    let modern=DiagramTypography(config:["train_font":"Sans Serif,9,-1,5,400,0,0,0,0,0,0,0,0,0,100,1"])
    let legacy=DiagramTypography(config:["train_font":"Sans Serif,9,-1,5,400,0,0,0,0,0"])
    let normal=DiagramTypography.measure("ABCDEFGH",font:modern.train)
    let black=DiagramTypography.measure("ABCDEFGH",font:legacy.train)
    #expect(abs(normal.width-65.109375)<=0.5)
    #expect(abs(black.width-71.03125)<=0.5)
    let cjk=DiagramTypography.measure("延长公里",font:modern.train)
    #expect(abs(cjk.width-48)<=0.5 && abs(cjk.height-17)<=0.5)
}

@Test @MainActor func s6ZoomIsOneSceneToViewTransform() throws {
    let w=DiagramWorkspace(document:.preview)
    let normal=w.diagramRenderer(scope:.currentView)
    w.scale=2
    let zoomed=w.diagramRenderer(scope:.currentView)
    #expect(zoomed.makeScene().strokes == normal.makeScene().strokes)
    let stroke=try #require(normal.makeScene().strokes.first)
    let scene=CGPoint(x:(stroke.from.x+stroke.to.x)/2,y:(stroke.from.y+stroke.to.y)/2)
    let view=zoomed.viewPoint(fromScene:scene)
    #expect(view.x == scene.x*2 && view.y == scene.y*2)
    #expect(zoomed.scenePoint(fromView:view) == scene)
    #expect(zoomed.nearestTrain(to:view) == stroke.trainID)
    let drawing=try #require(DiagramDrawing(renderer:zoomed))
    #expect(drawing.size.width == normal.chartWidth*2 && drawing.size.height == normal.chartHeight*2)
}

@Test @MainActor func s6PaginationRebuildsEachTimeWindowWithoutEditing() throws {
    let w=DiagramWorkspace(document:.preview)
    var page=w.activePage;page.startHour=23;page.endHour=3
    let windows=try #require(DiagramPagination.windows(page:page,periodHours:24,hoursPerPage:2))
    #expect(windows.map(\.startHour) == [23,1] && windows.map(\.endHour) == [1,3])
    let before=w.session.revision,original=w.document.pages.map(\.startHour)
    let renderers=windows.map { w.diagramRenderer(scope:.fullPage,page:$0) }
    let data=try #require(DiagramExport.pdf(pages:renderers))
    let pdf=try #require(PDFDocument(data:data))
    #expect(pdf.pageCount == 2)
    #expect(w.session.revision == before && w.document.pages.map(\.startHour) == original)
    #expect(DiagramPagination.windows(page:page,periodHours:0,hoursPerPage:2) == nil)
    #expect(DiagramPagination.windows(page:page,periodHours:24,hoursPerPage:0) == nil)
    #expect(DiagramPagination.windows(page:page,periodHours:24,hoursPerPage:25) == nil)
}

@Test @MainActor func s6InvalidGeometryRefusesOutputWithoutTrapping() {
    let r=DiagramRenderer(railways:[],trains:[],paths:[],selectedTrainID:nil,scale:1,
        startHour:Int.max,endHour:Int.max,maxPassedStations:3,secondsPerPixel:.nan,periodHours:0,
        minutesPerVerticalLine:.infinity)
    #expect(!r.makeScene().diagnostics.isEmpty)
    #expect(r.verticalGridLines().isEmpty)
    #expect(DiagramExport.png(renderer:r) == nil && DiagramExport.pdf(renderer:r) == nil)
}

@Test @MainActor func s6InvalidClockDragIsAtomicAndCannotClearRedo() throws {
    let w=DiagramWorkspace(document:.preview)
    let id=w.document.trains[0].id
    // Import provenance is preserved, including a non-target invalid field.
    w.document.trains[0].stops[1].departureTime = .imported("not-a-time")
    let before=w.document.trains[0].stops,revision=w.session.revision
    w.applyDiagramDrag(.init(identity:w.diagramDragIdentity,trainID:id,index:0,point:.pass,scope:.wholeTrain,seconds:1))
    #expect(w.document.trains[0].stops == before && w.session.revision == revision)
    let identity=w.diagramDragIdentity
    w.newDiagram()
    let fresh=w.session.revision
    w.applyDiagramDrag(.init(identity:identity,trainID:id,index:0,point:.pass,scope:.point,seconds:1))
    #expect(w.session.revision == fresh)
}

@Test @MainActor func s6SecondDragIsAtomicAndStaleRequestsCannotEdit() throws {
    let w=DiagramWorkspace(document:.preview)
    let train=try #require(w.document.trains.first)
    let identity=w.diagramDragIdentity, original=train.stops
    w.applyDiagramDrag(.init(identity:identity,trainID:train.id,index:1,point:.arrival,scope:.point,seconds:1))
    #expect(w.document.trains[0].stops[1].arrivalTime.seconds == original[1].arrivalTime.seconds!+1)
    #expect(w.document.trains[0].stops[1].departureTime == original[1].departureTime)
    let revision=w.session.revision
    w.applyDiagramDrag(.init(identity:identity,trainID:train.id,index:1,point:.departure,scope:.forward,seconds:30))
    #expect(w.session.revision == revision)
    w.undo();#expect(w.document.trains[0].stops == original)
    let undoRevision=w.session.revision
    w.applyDiagramDrag(.init(identity:w.diagramDragIdentity,trainID:train.id,index:1,point:.pass,scope:.wholeTrain,seconds:0))
    #expect(w.session.revision == undoRevision && w.session.canRedo)
    w.redo();#expect(w.document.trains[0].stops[1].arrivalTime.seconds == original[1].arrivalTime.seconds!+1)
}

@Test @MainActor func s6DragScopesMatchFrozenPointForwardAndBackwardRules() throws {
    for scope in [DiagramDragIntent.Scope.point,.forward,.backward,.wholeTrain] {
        let w=DiagramWorkspace(document:.preview),before=w.document.trains[0]
        w.applyDiagramDrag(.init(identity:w.diagramDragIdentity,trainID:before.id,index:1,point:.departure,scope:scope,seconds:31))
        let after=w.document.trains[0]
        for i in before.stops.indices {
            let arrival=scope == .wholeTrain || scope == .forward && i > 1 || scope == .backward && i <= 1
            let departure=i == 1 || scope == .wholeTrain || scope == .forward && i > 1 || scope == .backward && i < 1
            let deltaA=after.stops[i].arrivalTime.seconds! - before.stops[i].arrivalTime.seconds!
            let deltaD=after.stops[i].departureTime.seconds! - before.stops[i].departureTime.seconds!
            #expect(deltaA == (arrival ? 31 : 0));#expect(deltaD == (departure ? 31 : 0))
        }
        #expect(after.origin == before.origin && after.destination == before.destination)
        #expect(after.stops.map(\.note) == before.stops.map(\.note))
        w.undo();#expect(w.document.trains[0].stops == before.stops)
        w.redo();#expect(w.document.trains[0].stops == after.stops)
    }
}

@Test @MainActor func s6VectorPDFUsesLogicalPageAndContainsNoPageBitmap() throws {
    let w=DiagramWorkspace(document:.preview),r=w.diagramRenderer(scope:.fullPage)
    let data=try #require(DiagramExport.pdf(renderer:r))
    let pdf=try #require(CGPDFDocument(CGDataProvider(data:data as CFData)!))
    let page=try #require(pdf.page(at:1)),box=page.getBoxRect(.mediaBox)
    #expect(abs(box.width-r.chartWidth)<0.01 && abs(box.height-r.chartHeight)<0.01)
    let resources=try #require(page.dictionary)
    var res:CGPDFDictionaryRef?,objects:CGPDFDictionaryRef?
    #expect(CGPDFDictionaryGetDictionary(resources,"Resources",&res))
    if let res,CGPDFDictionaryGetDictionary(res,"XObject",&objects),let objects {
        // SwiftUI Canvas must remain vector; every embedded image is a failure
        // for this all-path/text fixture, regardless of the PDF file header.
        #expect(CGPDFDictionaryGetCount(objects) == 0)
    }
    let parsed=try #require(PDFDocument(data:data))
    #expect(parsed.pageCount == 1)
    let extracted=try #require(parsed.string)
    #expect(extracted.contains("G8601") && extracted.contains("重"))
    let first=try #require(DiagramExport.png(renderer:r,scale:1))
    #expect(first == DiagramExport.png(renderer:r,scale:1))
}

@Test @MainActor func s6OutputScopePreservesDocumentAndWholeBinding() throws {
    let w=DiagramWorkspace(document:.preview),before=w.session.revision
    w.searchText=w.document.trains[0].number;w.selectedTrainID=w.document.trains[0].id;w.scale=1.5
    let full=w.diagramRenderer(scope:.fullPage),current=w.diagramRenderer(scope:.currentView)
    #expect(full.trains.count == w.document.trains.count && full.selectedTrainID == nil && full.scale == 1)
    #expect(current.trains.count == 1 && current.selectedTrainID == w.selectedTrainID && current.scale == 1.5)
    #expect(full.bindings.trains.count == w.bindingResult.trains.count)
    let crop=CGRect(x:100,y:30,width:400,height:200)
    let png=try #require(DiagramExport.png(renderer:current,viewport:crop))
    let image=try #require(NSBitmapImageRep(data:png))
    #expect(image.pixelsWide == 800 && image.pixelsHigh == 400)
    let view=try #require(DiagramPrintView(renderer:full))
    let op=view.operation(pagination:.fitPage)
    #expect(op.printInfo.horizontalPagination == .fit && op.printInfo.verticalPagination == .fit)
    #expect(w.session.revision == before && !w.isDirty)
}

@Test @MainActor func s6PageRailwayOrderAndEmptyPageAreExplicit() {
    let a = Railway(name: "A", stations: []), b = Railway(name: "B", stations: [])
    let page = DiagramPage(name: "逆序", railwayNames: ["B", "A"])
    let w = DiagramWorkspace(document: .init(title: "S6", railways: [a,b], pages: [page], trains: []))
    #expect(w.pageRailways.map(\.id) == [b.id,a.id])
    w.document.pages[0].railwayNames = []
    #expect(w.pageRailways.isEmpty)
}

@Test @MainActor func s6DwellStrokeCanBeSelected() throws {
    let rail = Railway(name: "S6", stations: [.init(name: "A", kilometer: 0), .init(name: "B", kilometer: 10), .init(name: "C", kilometer: 20)])
    let train = Train(number: "S6", category: "客车", origin: "A", destination: "C", color: .blue,
                      stops: [.init(station: "A", arrival: 480, departure: 480), .init(station: "B", arrival: 490, departure: 520), .init(station: "C", arrival: 530, departure: 530)])
    let r = DiagramRenderer(railways: [rail], trains: [train], paths: [], selectedTrainID: nil,
                            scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    let y = try #require(r.resolvedStops(for: train).first { $0.index == 1 }?.y)
    #expect(r.nearestTrain(to: .init(x: r.timePosition(minute: 505), y: y)) == train.id)
}

@Test @MainActor func s6ZeroLabelStepTerminatesAndSeparatesLabels() {
    let railway = Railway(name: "S6", stations: [.init(name: "A", kilometer: 0), .init(name: "B", kilometer: 10)])
    func train(_ name: String) -> Train {
        Train(number: name, category: "客车", origin: "A", destination: "B", color: .blue,
              stops: [.init(station: "A", arrival: 480, departure: 480), .init(station: "B", arrival: 510, departure: 510)])
    }
    let a = train("A1"), b = train("A2")
    let renderer = DiagramRenderer(railways: [railway], trains: [a,b], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24, avoidLabelOverlap: true,
                                   baseLabelHeight: 15, stepLabelHeight: 0)
    let offsets = renderer.labelOffsets()
    #expect(offsets.count == 2)
    #expect(offsets[a.id]!.isFinite && offsets[b.id]!.isFinite)
    #expect(abs(offsets[a.id]! - offsets[b.id]!) >= 10)
}
