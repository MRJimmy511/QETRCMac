import Testing
import AppKit
@testable import QETRCMac

@Test @MainActor func previewRepeatedSceneAndHitQueriesReuseOneLayout() throws {
    let w=DiagramWorkspace(document:.preview)
    let r=w.diagramRenderer(scope:.fullPage)
    let first=r.makeScene()
    for _ in 0..<5 {
        #expect(r.makeScene().strokes == first.strokes)
        _=r.nearestTrain(to:.init(x:500,y:300))
    }
    #expect(r.layoutMemo.buildCount("scene") == 1)
    #expect(r.layoutMemo.buildCount("ordinate") == 1)
    #expect(r.layoutMemo.buildCount("annotations-\(first.identity)") == 1)
}

@Test @MainActor func previewViewportTransformKeepsAnchorAndRejectsInvalidScale() throws {
    var t=DiagramViewTransform(pageZoom:1,axisX:1,axisY:1)
    let anchor=CGPoint(x:320,y:210),offset=CGPoint(x:100,y:50)
    let logical=t.scenePoint(view:anchor,offset:offset)
    let next=t.zoom(axis:.horizontal,factor:1.3,anchor:anchor,offset:offset)
    #expect(abs(next.transform.viewPoint(scene:logical,offset:next.offset).x-anchor.x)<0.000001)
    #expect(next.transform.axisY == 1)
    #expect(next.transform.pageZoom == 1)
    t=next.transform
    #expect(t.zoom(axis:.vertical,factor:.nan,anchor:anchor,offset:offset).transform == t)
}

@Test @MainActor func previewAdaptiveColumnsKeepNaturalTextAndPadding() {
    let font=NSFont.monospacedDigitSystemFont(ofSize:13,weight:.regular)
    let values=["0.0","-12345.678","10000/99999","NA",""]
    let width=DiagramAuxiliaryColumns.width(header:"下行",values:values,font:font,minimum:30)
    for text in values { #expect(width >= DiagramTypography.measure(text,font:font).width+12) }
}

@Test @MainActor func previewViewChangesDoNotMutateDocumentHistory() {
    let w=DiagramWorkspace(document:.preview)
    let before=w.session.revision,saved=w.session.savedStateID
    w.windowState.axisScaleX=2;w.windowState.axisScaleY=0.75;w.windowState.scale=1.4
    w.windowState.sideTablesCollapsed=true
    #expect(w.session.revision == before)
    #expect(w.session.savedStateID == saved)
}

@Test @MainActor func previewCacheIdentityIncludesDocumentRevisionSelectionAndAxes() {
    let w=DiagramWorkspace(document:.preview),store=DiagramWindowSceneStore()
    var key=DiagramLayoutIdentity(sessionID:w.session.registryID,documentID:w.session.documentID,revision:w.session.revision,pageID:w.activePage.id,trainIDs:w.document.trains.map(\.id),selectedTrainID:nil)
    let first=store.cache(for:key)
    #expect(first === store.cache(for:key))
    key.axisX=2
    #expect(first !== store.cache(for:key))
    let zoomed=store.cache(for:key)
    w.document.trains[0].number="新身份输入"
    key = .init(sessionID:w.session.registryID,documentID:w.session.documentID,revision:w.session.revision,pageID:w.activePage.id,trainIDs:w.document.trains.map(\.id),selectedTrainID:nil)
    #expect(zoomed !== store.cache(for:key))
}

@Test @MainActor func previewAdaptiveOutputSharesScreenColumnsWithoutChangingSerializedMargins() throws {
    let w=DiagramWorkspace(document:.preview)
    let old=w.activePage.margins,revision=w.session.revision
    let r=w.diagramRenderer(scope:.fullPage,adaptiveTables:true)
    let numeric=r.decorations().filter {$0.kind == .text && ($0.text.contains("/") || Double($0.text) != nil)}
    #expect(!numeric.isEmpty && numeric.allSatisfy {$0.stretch == 1})
    #expect(r.margins.countLabelWidth>=old.countLabelWidth)
    #expect(w.activePage.margins == old && w.session.revision == revision)
    #expect(DiagramExport.pdf(renderer:r) != nil)
    w.windowState.axisScaleX=2;w.windowState.axisScaleY=1.5
    let view=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    #expect(view.secondsPerPixel == r.secondsPerPixel/2)
    #expect(view.typography.station.pointSize == r.typography.station.pointSize)
    #expect(view.margins == r.margins)
}

@Test @MainActor func previewSpatialIndexRetainsOffscreenCrossingsAndNoPenHits() throws {
    var doc=DiagramDocument.preview
    doc.typeStyles[doc.trains[0].category] = .init(colorHex:"#000000",lineStyle:0,lineWidth:0)
    let r=DiagramWorkspace(document:doc).diagramRenderer(scope:.fullPage)
    let stroke=try #require(r.makeScene().strokes.first)
    let point=CGPoint(x:(stroke.from.x+stroke.to.x)/2,y:(stroke.from.y+stroke.to.y)/2)
    #expect(r.hitCandidates(in:CGRect(x:point.x,y:point.y,width:0.01,height:0.01)).contains(stroke.trainID))
    #expect(r.nearestTrain(to:point) == stroke.trainID)
    #expect(r.makeScene().trainPath(trainID:stroke.trainID,runIndex:stroke.runIndex).boundingBoxOfPath.contains(point))
}

@Test @MainActor func previewCanvasFocusLossCancelsKeyboardDraft() throws {
    let w=DiagramWorkspace(document:.preview)
    w.selectedTrainID=w.document.trains[0].id
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:1000,height:1000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView)
    content.captureIdentity={w.diagramDragIdentity}
    var commits=0;content.commit={_ in commits+=1}
    func key(_ code:UInt16,_ flags:NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code))
    }
    content.keyDown(with:try key(125,.shift))
    content.keyDown(with:try key(124,.option))
    #expect(content.hasPendingEdit)
    _=content.resignFirstResponder()
    #expect(!content.hasPendingEdit)
    content.keyDown(with:try key(36))
    #expect(commits == 0)
}

@Test @MainActor func previewRulerAxisRespectsScaleAtSmallBaseParameter() throws {
    var document=DiagramDocument.preview
    let rail=document.railways[0]
    document.railways[0].rulers=[.init(name:"轴测试",intervals:zip(rail.stations,rail.stations.dropFirst()).map { .init(from:$0.0.name,to:$0.1.name,runtime:1,startAllowance:0,stopAllowance:0) })]
    document.railways[0].ordinateRulerName="轴测试"
    document.pages[0].secondsPerPixelY=0.1
    let w=DiagramWorkspace(document:document)
    let before=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    w.windowState.axisScaleY=2
    let after=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    let a=try #require(before.stationCoordinates[rail.id]?.compactMap {$0})
    let b=try #require(after.stationCoordinates[rail.id]?.compactMap {$0})
    #expect(abs((b.last!-b.first!)-2*(a.last!-a.first!))<0.000001)
}

@Test @MainActor func previewMultiRailwayAnchorKeepsFixedGapsSeparateFromStationSpacing() throws {
    var d=DiagramDocument.preview
    var second=d.railways[0]
    second=Railway(name:"第二线路",stations:second.stations.map {.init(name:$0.name,kilometer:$0.kilometer)})
    d.railways.append(second);d.pages[0].railwayNames.append(second.name)
    let w=DiagramWorkspace(document:d)
    let a=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    let coordinates=try #require(a.stationCoordinates[second.id]?.compactMap {$0})
    let point=CGPoint(x:a.leftMargin+300,y:(coordinates.first!+coordinates.last!)/2)
    let anchor=DiagramGeometryAnchor(renderer:a,viewPoint:point)
    w.windowState.axisScaleX=1.5;w.windowState.axisScaleY=2
    let b=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    let q=anchor.viewPoint(renderer:b)
    let expected=try #require(b.stationCoordinates[second.id]?.compactMap {$0})
    #expect(abs(q.y-(expected.first!+expected.last!)/2)<0.000001)
    #expect(abs(Double(q.x-b.leftMargin)*b.secondsPerPixel-Double(point.x-a.leftMargin)*a.secondsPerPixel)<0.000001)
}

@Test func previewScrollGestureLocksAxisAndConsumesMomentumAfterModifierRelease() {
    var g=DiagramScrollGesture()
    #expect(g.routing(flags:.command,phase:.began,momentum:[],time:1) == .horizontal)
    #expect(g.routing(flags:[],phase:.changed,momentum:[],time:1.01) == .horizontal)
    #expect(g.routing(flags:[],phase:.ended,momentum:[],time:1.02) == .horizontal)
    #expect(g.routing(flags:[],phase:[],momentum:.began,time:1.03) == .ignore)
    #expect(g.routing(flags:[],phase:[],momentum:.ended,time:1.04) == .ignore)
    #expect(g.routing(flags:[],phase:.began,momentum:[],time:2) == .native)
    #expect(g.routing(flags:.option,phase:.changed,momentum:[],time:2.01) == .native)
}

@Test @MainActor func previewKeyboardSecondsUseOneExistingTransactionAndPreserveCancelledRedo() throws {
    let w=DiagramWorkspace(document:.preview)
    w.selectedTrainID=w.document.trains[0].id
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:1000,height:1000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView)
    content.captureIdentity={w.diagramDragIdentity};content.commit=w.applyDiagramDrag
    func key(_ code:UInt16,_ flags:NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code))
    }
    let before=w.document.trains[0].stops[0].departureTime,rev=w.session.revision
    content.keyDown(with:try key(125,.shift));content.keyDown(with:try key(124,.option))
    #expect(w.session.revision == rev && w.document.trains[0].stops[0].departureTime == before)
    content.keyDown(with:try key(36))
    #expect(w.document.trains[0].stops[0].departureTime.seconds == before.seconds.map {$0+1})
    w.undo();#expect(w.document.trains[0].stops[0].departureTime == before)
    let undone=w.session.revision
    content.updateRenderer(w.diagramRenderer(scope:.currentView))
    content.keyDown(with:try key(124,.option));content.keyDown(with:try key(53))
    #expect(w.session.revision == undone)
    w.redo();#expect(w.document.trains[0].stops[0].departureTime.seconds == before.seconds.map {$0+1})
}

@Test @MainActor func previewCommandZoomWaitsForNewGeometryBeforeApplyingAnchor() throws {
    let w=DiagramWorkspace(document:.preview)
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:6000,height:3000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    scroll.documentView=content;scroll.scroll(to:.init(x:500,y:100))
    let before=scroll.contentView.bounds.origin
    let center=CGPoint(x:scroll.contentSize.width/2,y:scroll.contentSize.height/2)
    let old=try #require(content.renderer)
    let anchor=DiagramGeometryAnchor(renderer:old,viewPoint:.init(x:before.x+center.x,y:before.y+center.y))
    scroll.perform(.setScale(.horizontal,2))
    scroll.applyPendingAnchor() // Same native update: renderer still uses old geometry.
    #expect(scroll.contentView.bounds.origin == before)
    let new=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    content.updateRenderer(new)
    scroll.applyPendingAnchor()
    let position=anchor.viewPoint(renderer:new)
    #expect(abs(position.x-scroll.contentView.bounds.minX-center.x)<0.000001)
}

@Test @MainActor func previewReturningMouseDragToOriginDoesNotCommit() throws {
    let w=DiagramWorkspace(document:.preview)
    w.selectedTrainID=w.document.trains[0].id
    let r=w.diagramRenderer(scope:.currentView)
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:r.chartWidth,height:r.chartHeight))
    content.state=w.windowState;content.renderer=r;content.captureIdentity={w.diagramDragIdentity}
    var commits=0;content.commit={_ in commits+=1}
    let point=try #require(r.makeScene().points.first {$0.index==1})
    func mouse(_ type:NSEvent.EventType,_ delta:CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with:type,location:content.convert(.init(x:point.position.x+delta,y:point.position.y),to:nil),modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:0,clickCount:1,pressure:1))
    }
    content.mouseDown(with:try mouse(.leftMouseDown,0))
    #expect(content.hasPendingEdit)
    content.mouseDragged(with:try mouse(.leftMouseDragged,10))
    content.mouseDragged(with:try mouse(.leftMouseDragged,0))
    content.mouseUp(with:try mouse(.leftMouseUp,0))
    #expect(commits == 0)
}

@Test @MainActor func previewKeyboardTrainNavigationUsesStableDocumentOrder() throws {
    var document=DiagramDocument.preview
    let seed=document.trains[0]
    document.trains.append(Train(number:"第三列车",category:seed.category,origin:seed.origin,destination:seed.destination,color:seed.color,stops:seed.stops))
    let w=DiagramWorkspace(document:document)
    w.selectedTrainID=document.trains[0].id
    let content=DiagramNativeContent(frame:.zero)
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView)
    content.onSelect={id in w.selectedTrainID=id;content.updateRenderer(w.diagramRenderer(scope:.currentView))}
    for expected in [document.trains[1].id,document.trains[2].id,document.trains[0].id] {
        let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.shift,timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:124))
        content.keyDown(with:event)
        #expect(w.selectedTrainID == expected)
    }
}

@Test @MainActor func previewKeyboardNavigationRevealsTheSelectedStation() throws {
    let w=DiagramWorkspace(document:.preview)
    let r=w.diagramRenderer(scope:.currentView)
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:r.chartWidth,height:r.chartHeight))
    content.state=w.windowState;content.renderer=r;scroll.documentView=content
    content.onSelect={id in w.selectedTrainID=id;content.updateRenderer(w.diagramRenderer(scope:.currentView))}
    let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.shift,timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:124))
    content.keyDown(with:event)
    let id=try #require(w.selectedTrainID)
    let first=try #require(r.makeScene().pointsByTrain[id]?.first)
    #expect(scroll.contentView.bounds.contains(r.viewPoint(fromScene:first.position)))
}

@Test @MainActor func previewNativeClipBoundsPublishesViewportInBothDirections() {
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    scroll.documentView=NSView(frame:.init(x:0,y:0,width:2000,height:2000))
    var updates:[CGRect]=[]
    scroll.onViewport={updates.append($0)}
    scroll.contentView.bounds=CGRect(x:20,y:120,width:600,height:400)
    scroll.contentView.bounds=CGRect(x:20,y:0,width:600,height:400)
    #expect(updates.last?.minY == 0)
    #expect(updates.contains {$0.minY==120})
}

@Test @MainActor func previewShiftWheelMovesHorizontalViewportWithoutEditingOrZoom() throws {
    let w=DiagramWorkspace(document:.preview)
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:6000,height:3000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView)
    scroll.documentView=content;scroll.scroll(to:.init(x:400,y:300))
    let before=scroll.contentView.bounds.origin,revision=w.session.revision,saved=w.session.savedStateID
    for (y,x) in [(Int32(-24),Int32(0)),(Int32(0),Int32(-24))] {
        scroll.scroll(to:before)
        let event=try #require(CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:y,wheel2:x,wheel3:0))
        event.flags = .maskShift
        scroll.scrollWheel(with:try #require(NSEvent(cgEvent:event)))
        #expect(scroll.contentView.bounds.minX > before.x)
        #expect(scroll.contentView.bounds.minY == before.y)
    }
    #expect(w.windowState.axisScaleX == 1 && w.windowState.axisScaleY == 1 && w.scale == 1)
    #expect(w.session.revision == revision && w.session.savedStateID == saved)
}

@Test func previewShiftPanLocksModeThroughMomentumWithoutBecomingZoom() {
    var g=DiagramScrollGesture()
    #expect(g.routing(flags:.shift,phase:.began,momentum:[],time:1) == .panHorizontal)
    #expect(g.routing(flags:[],phase:.changed,momentum:[],time:1.01) == .panHorizontal)
    #expect(g.routing(flags:[],phase:[],momentum:.changed,time:1.02) == .panHorizontal)
    #expect(g.routing(flags:[],phase:[],momentum:.ended,time:1.03) == .panHorizontal)
    #expect(g.routing(flags:.command,phase:.began,momentum:[],time:2) == .horizontal)
}


@Test @MainActor func previewViewportRelativeOverlaysDisableScrollPixelCopying() {
    // Time axes and side tables depend on clip bounds, not document coordinates.
    // Reusing the previous viewport's pixels leaves displaced overlay strips.
    let clip=DiagramNativeClipView(frame:.init(x:0,y:0,width:600,height:400))
    #expect(!clip.copiesOnScroll)
}

@Test @MainActor func previewNativeScrollingInvalidatesOverlaysWithoutObserverOrNewScene() {
    let w=DiagramWorkspace(document:.preview)
    // Detached NSViews discard display invalidation. Attach to a buffered but
    // never ordered window so AppKit can track dirt without stealing focus.
    let window=NSWindow(contentRect:.init(x:0,y:0,width:600,height:400),styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false
    defer {window.contentView=nil;window.close()}
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:6000,height:3000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    scroll.documentView=content
    window.contentView=scroll
    #expect(!window.isVisible && content.window === window)
    let scene=content.renderer!.makeScene(),revision=w.session.revision,saved=w.session.savedStateID
    // Native scrolling must repaint viewport-relative decorations even before
    // SwiftUI publishes a viewport observer, including both scroll directions.
    for origin in [CGPoint(x:120,y:150),CGPoint(x:260,y:30),CGPoint.zero] {
        content.needsDisplay=false
        scroll.contentView.setBoundsOrigin(origin)
        #expect(content.needsDisplay)
        #expect(content.interactionRenderer?.presentationViewport?.origin == origin)
        #expect(content.renderer!.makeScene().identity == scene.identity)
    }
    #expect(content.renderer!.layoutMemo.buildCount("scene") == 1)
    #expect(w.session.revision == revision && w.session.savedStateID == saved)
}


@Test @MainActor func previewNativeClipSizeChangesPublishViewport() {
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    scroll.documentView=NSView(frame:.init(x:0,y:0,width:2000,height:2000))
    var updates:[CGRect]=[];scroll.onViewport={updates.append($0)}
    scroll.contentView.setBoundsSize(.init(width:520,height:330))
    #expect(abs(scroll.contentView.bounds.width-520)<0.000001)
    #expect(abs(scroll.contentView.bounds.height-330)<0.000001)
    #expect(updates.last == scroll.contentView.bounds)
}


@Test @MainActor func previewCanvasAxisShortcutsWorkWithoutMenuCommandsOrDocumentEdits() throws {
    let w=DiagramWorkspace(document:.preview),revision=w.session.revision,saved=w.session.savedStateID
    let scroll=DiagramNativeScrollView(frame:.init(x:0,y:0,width:600,height:400))
    scroll.contentView=DiagramNativeClipView()
    let content=DiagramNativeContent(frame:.init(x:0,y:0,width:6000,height:3000))
    content.state=w.windowState;content.renderer=w.diagramRenderer(scope:.currentView,adaptiveTables:true)
    scroll.documentView=content
    for code:UInt16 in [124,126] {
        let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command,.option],timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code))
        content.keyDown(with:event)
        content.updateRenderer(w.diagramRenderer(scope:.currentView,adaptiveTables:true))
    }
    #expect(abs(w.windowState.axisScaleX-1.1)<0.000001)
    #expect(abs(w.windowState.axisScaleY-1.1)<0.000001)
    #expect(w.scale == 1)
    #expect(w.session.revision == revision && w.session.savedStateID == saved)
}

@Test @MainActor func keyboardArrowsScrollDiagramWithoutEditingOrSelectingTrains() throws {
    let workspace = DiagramWorkspace(document: .preview)
    let revision = workspace.session.revision
    let selectedTrain = workspace.selectedTrainID
    let scroll = DiagramNativeScrollView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
    scroll.contentView = DiagramNativeClipView()
    let content = DiagramNativeContent(frame: CGRect(x: 0, y: 0, width: 2000, height: 2000))
    content.renderer = workspace.diagramRenderer(scope: .currentView)
    content.onSelect = { workspace.selectedTrainID = $0 }
    scroll.documentView = content
    let steps: [(UInt16, CGPoint)] = [
        (123, .zero), (126, .zero), (124, .init(x: 40, y: 0)),
        (125, .init(x: 40, y: 40)), (123, .init(x: 0, y: 40)), (126, .zero)
    ]
    for (key, expectedOrigin) in steps {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key))
        content.keyDown(with: event)
        #expect(scroll.contentView.bounds.origin == expectedOrigin)
    }
    #expect(workspace.selectedTrainID == selectedTrain)
    #expect(workspace.session.revision == revision)
}
