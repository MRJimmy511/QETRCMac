import AppKit
import SwiftUI
import QuartzCore

/// All events belong to this canvas responder. Text fields and other windows
/// retain their native key handling; no global/local event monitor is installed.
struct DiagramNativeViewport:NSViewRepresentable {
    let renderer:DiagramRenderer
    let state:WindowState
    @Binding var selectedTrainID:UUID?
    var captureDragIdentity:(() -> DiagramDragIdentity)?
    var onTimeDrag:((DiagramDragIntent)->Void)?
    var onViewportChange:((CGRect)->Void)?
    var onFocusInspector:(()->Void)?

    func selectFromCanvas(_ id: UUID?) {
        selectedTrainID = id
        if id != nil { state.trainRevealRequest = UUID() }
    }

    func toggleFromCanvas(_ id: UUID) {
        var ids = state.selectedTrainIDs
        let wasSelected = ids.remove(id) != nil
        if !wasSelected { ids.insert(id) }
        let ordered = renderer.trains.map(\.id).filter { ids.contains($0) }
        // Keep entries selected in the sidebar even when the canvas is filtered.
        let offCanvas = ids.subtracting(ordered).sorted { $0.uuidString < $1.uuidString }
        state.selectTrains(ordered + offCanvas, primary: wasSelected ? state.selectedTrainID : id)
        if !wasSelected { state.trainRevealRequest = UUID() }
    }

    func makeNSView(context:Context) -> DiagramNativeScrollView {
        let scroll=DiagramNativeScrollView()
        scroll.hasHorizontalScroller=true;scroll.hasVerticalScroller=true
        scroll.autohidesScrollers=false;scroll.drawsBackground=true
        scroll.contentView=DiagramNativeClipView()
        scroll.documentView=DiagramNativeContent()
        scroll.setAccessibilityLabel("运行图画布")
        updateNSView(scroll,context:context)
        return scroll
    }
    func updateNSView(_ scroll:DiagramNativeScrollView,context:Context) {
        guard let content=scroll.documentView as? DiagramNativeContent else{return}
        content.state=state;content.updateRenderer(renderer)
        content.onSelect = selectFromCanvas
        content.onToggleSelection = toggleFromCanvas
        content.captureIdentity=captureDragIdentity
        content.commit=onTimeDrag;content.focusInspector=onFocusInspector
        scroll.onViewport={ rect in
            content.needsDisplay=true
            // Bounds notifications can occur during representable updates.
            // Publish only the final native position on the next main turn.
            DispatchQueue.main.async {
                if state.diagramViewport != rect { onViewportChange?(rect) }
            }
        }
        let size=renderer.makeScene().size
        let newSize=CGSize(width:max(scroll.contentSize.width,size.width*renderer.scale),height:max(scroll.contentSize.height,size.height*renderer.scale))
        if newSize != content.frame.size {content.setFrameSize(newSize)}
        content.needsDisplay=true
        if let request=state.viewportRequest,request.id != scroll.lastRequestID {
            // A new document transaction may schedule a reveal before the
            // updated renderer has laid out the newly added train. Retain
            // the request until its geometry actually exists.
            if case .revealTrain(let id)=request.action,renderer.makeScene().pointsByTrain[id]?.isEmpty != false {
                // Waiting for the next renderer update.
            } else {
                scroll.lastRequestID=request.id;scroll.perform(request.action)
            }
        }
        scroll.applyPendingAnchor()
    }
}

@MainActor final class DiagramNativeClipView:NSClipView {
    override init(frame frameRect:NSRect) {
        super.init(frame:frameRect)
        // Axes and side tables are pinned to the viewport. Pixels copied from
        // the previous viewport would retain their old overlay positions.
        copiesOnScroll=false
        observeBounds()
    }
    required init?(coder:NSCoder) {
        super.init(coder:coder)
        copiesOnScroll=false
        observeBounds()
    }
    private func observeBounds() {
        postsBoundsChangedNotifications=true
        NotificationCenter.default.addObserver(self,selector:#selector(boundsChanged),name:NSView.boundsDidChangeNotification,object:self)
    }
    @objc private func boundsChanged(_ notification:Notification) {
        (enclosingScrollView as? DiagramNativeScrollView)?.viewportDidChange()
    }
}

@MainActor final class DiagramNativeScrollView:NSScrollView {
    var onViewport:((CGRect)->Void)?
    var lastRequestID:UUID?
    private var pendingAnchor:(point:CGPoint,geometry:DiagramGeometryAnchor,target:DiagramViewTransform)?
    private var scrollGesture=DiagramScrollGesture()
    private var transform:DiagramViewTransform {
        guard let c=documentView as? DiagramNativeContent,let state=c.state else{return .init()}
        return .init(pageZoom:state.scale,axisX:state.axisScaleX,axisY:state.axisScaleY)
    }
    func viewportDidChange() {
        // Repaint independently of SwiftUI's asynchronous state publication.
        documentView?.needsDisplay=true
        onViewport?(contentView.bounds)
    }
    override func scrollWheel(with event:NSEvent) {
        guard let c=documentView as? DiagramNativeContent,!c.hasPendingEdit else{return}
        let route=scrollGesture.routing(flags:event.modifierFlags,phase:event.phase,momentum:event.momentumPhase,time:event.timestamp)
        if route == .native {super.scrollWheel(with:event);return}
        if route == .ignore {return}
        if route == .panHorizontal {
            // Some devices already remap Shift to deltaX; others keep deltaY.
            // Use the dominant component once, respecting the OS natural direction.
            let dx=event.scrollingDeltaX,dy=event.scrollingDeltaY
            let delta=(abs(dx)>=abs(dy) ? dx:dy)*(event.hasPreciseScrollingDeltas ? 1:max(horizontalLineScroll,1))
            guard delta.isFinite else{return}
            scroll(to:.init(x:contentView.bounds.minX-delta,y:contentView.bounds.minY))
            return
        }
        let axis:DiagramViewTransform.Axis=route == .horizontal ? .horizontal:.vertical
        let delta=event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 0.008 : 0.08)
        let anchor=contentView.convert(event.locationInWindow,from:nil)-contentView.bounds.origin
        zoom(axis:axis,factor:exp(min(max(delta,-0.35),0.35)),anchor:anchor)
    }
    override func magnify(with event:NSEvent) {
        guard let c=documentView as? DiagramNativeContent,!c.hasPendingEdit else{return}
        let anchor=contentView.convert(event.locationInWindow,from:nil)-contentView.bounds.origin
        zoom(axis:.page,factor:1+event.magnification,anchor:anchor)
    }
    func zoom(axis:DiagramViewTransform.Axis,factor:CGFloat,anchor:CGPoint?=nil) {
        guard let c=documentView as? DiagramNativeContent,let state=c.state,let r=c.renderer else{return}
        let v=anchor ?? CGPoint(x:contentSize.width/2,y:contentSize.height/2)
        let p=CGPoint(x:contentView.bounds.minX+v.x,y:contentView.bounds.minY+v.y)
        // Capture page-relative time and ordinate before adaptive side margins.
        let next=transform.zoom(axis:axis,factor:factor,anchor:v,offset:contentView.bounds.origin).transform
        pendingAnchor=(v,DiagramGeometryAnchor(renderer:r,viewPoint:p),next)
        state.scale=next.pageZoom;state.axisScaleX=next.axisX;state.axisScaleY=next.axisY
    }
    func applyPendingAnchor() {
        guard let anchor=pendingAnchor,let c=documentView as? DiagramNativeContent,let r=c.renderer,r.displayTransform == anchor.target else{return}
        pendingAnchor=nil
        let p=anchor.geometry.viewPoint(renderer:r)
        scroll(to:CGPoint(x:p.x-anchor.point.x,y:p.y-anchor.point.y))
    }
    func scroll(to point:CGPoint) {
        guard let content=documentView else{return}
        let p=CGPoint(x:min(max(0,point.x),max(0,content.frame.width-contentSize.width)),y:min(max(0,point.y),max(0,content.frame.height-contentSize.height)))
        contentView.scroll(to:p);reflectScrolledClipView(contentView);viewportDidChange()
    }
    func perform(_ action:DiagramViewportAction) {
        guard let c=documentView as? DiagramNativeContent,let state=c.state,let r=c.renderer else{return}
        switch action {
        case let .zoom(axis,factor):zoom(axis:axis,factor:factor)
        case let .setScale(axis,value):
            let current:CGFloat=switch axis {case .horizontal:state.axisScaleX;case .vertical:state.axisScaleY;case .page:state.scale}
            zoom(axis:axis,factor:value/current)
        case .reset:
            let v=CGPoint(x:contentSize.width/2,y:contentSize.height/2)
            pendingAnchor=(v,DiagramGeometryAnchor(renderer:r,viewPoint:v+contentView.bounds.origin),.init())
            state.scale=1;state.axisScaleX=1;state.axisScaleY=1
        case .resetX:zoom(axis:.horizontal,factor:1/state.axisScaleX)
        case .resetY:zoom(axis:.vertical,factor:1/state.axisScaleY)
        case .fit:
            let size=r.makeScene().size
            let fitted=min(contentSize.width/size.width,contentSize.height/size.height)
            state.scale=min(max(fitted,0.25),4)
            state.status=fitted<0.25 ? "已采用25%最小预览比例，页面其余部分可滚动查看":"已适应窗口"
            scroll(to:.zero)
        case .focus:window?.makeFirstResponder(c)
        case .revealTrain(let id):
            guard let point=r.makeScene().pointsByTrain[id]?.first else{return}
            let p=r.viewPoint(fromScene:point.position)
            scroll(to:CGPoint(x:p.x-contentSize.width*0.35,y:p.y-contentSize.height*0.25))
        }
    }
}

@MainActor final class DiagramNativeContent:NSView {
    var renderer:DiagramRenderer?
    weak var state:WindowState?
    var onSelect:((UUID?)->Void)?
    var onToggleSelection: ((UUID) -> Void)?
    var captureIdentity:(()->DiagramDragIdentity)?
    var commit:((DiagramDragIntent)->Void)?
    var focusInspector:(()->Void)?
    private var mouseStart:CGPoint?
    private var drag:DiagramDragIntent?
    private var dragSeconds:Int64=0
    private var keyboardDraft:DiagramDragIntent?
    private var selectedPoint:DiagramScene.Point?
    func updateRenderer(_ value:DiagramRenderer) {
        if let old=selectedPoint {
            selectedPoint=value.makeScene().points.first { $0.trainID==old.trainID && $0.index==old.index && $0.kind==old.kind && $0.runIndex==old.runIndex }
        }
        if let draft=keyboardDraft,draft.identity != captureIdentity?() {keyboardDraft=nil}
        if renderer?.additionalSelectedTrainIDs != value.additionalSelectedTrainIDs { needsDisplay = true }
        renderer=value
    }
    private var previousFrameTime:CFTimeInterval?
    var hasPendingEdit:Bool {drag != nil || keyboardDraft != nil}
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func becomeFirstResponder() -> Bool {state?.isCanvasFocused=true;setAccessibilityFocused(true);needsDisplay=true;return true}
    override func resignFirstResponder() -> Bool {cancelOperation(nil);state?.isCanvasFocused=false;return true}
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            NotificationCenter.default.addObserver(self,selector:#selector(windowResigned),name:NSWindow.didResignKeyNotification,object:window)
            NotificationCenter.default.addObserver(self,selector:#selector(windowResigned),name:NSApplication.didResignActiveNotification,object:nil)
        }
    }
    @objc private func windowResigned() {cancelOperation(nil);state?.isCanvasFocused=false}
    var interactionRenderer:DiagramRenderer? {renderer?.withViewport(enclosingScrollView?.contentView.bounds)}
    override func draw(_ dirtyRect:NSRect) {
        guard let renderer,let context=NSGraphicsContext.current?.cgContext else{return}
        let r=renderer.withViewport(enclosingScrollView?.contentView.bounds)
        context.saveGState();context.scaleBy(x:r.scale,y:r.scale)
        DiagramCGPainter(renderer:r,target:.raster).draw(in:context)
        if let point=selectedPoint,point.trainID == r.selectedTrainID {
            context.setStrokeColor(NSColor.keyboardFocusIndicatorColor.cgColor);context.setLineWidth(1/r.scale)
            context.stroke(CGRect(x:point.position.x-5,y:point.position.y-5,width:10,height:10))
        }
        context.restoreGState()
        if hasPendingEdit {
            let seconds=keyboardDraft?.seconds ?? dragSeconds
            let rect=CGRect(x:visibleRect.minX+12,y:visibleRect.minY+12,width:240,height:28)
            NSColor.windowBackgroundColor.setFill();rect.fill()
            ("调整 \(seconds) 秒 · Enter确认 / Esc取消" as NSString).draw(in:rect.insetBy(dx:4,dy:4),withAttributes:[.font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor.labelColor])
        }
        // Optional diagnostics record real draw completions, never fabricate FPS.
        if let path=ProcessInfo.processInfo.environment["QETRC_PREVIEW_DRAW_LOG"] {
            let now=CACurrentMediaTime()
            let line="{\"time\":\(now),\"x\":\(visibleRect.minX),\"y\":\(visibleRect.minY),\"drawInterval\":\(previousFrameTime.map {now-$0} ?? 0),\"scale\":\(r.scale),\"axisX\":\(r.presentationAxisX),\"axisY\":\(r.presentationAxisY),\"sceneBuilds\":\(r.layoutMemo.buildCount("scene")),\"layoutEntries\":\(r.layoutMemo.entryCount),\"geometryStorageEstimate\":\(r.makeScene().geometryStorageEstimate)}\n"
            previousFrameTime=now
            if let data=line.data(using:.utf8),let handle=FileHandle(forWritingAtPath:path) {defer{try? handle.close()};try? handle.seekToEnd();try? handle.write(contentsOf:data)}
        }
    }
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        guard let r=interactionRenderer else{return}
        keyboardDraft=nil
        let p=convert(event.locationInWindow,from:nil);mouseStart=p;dragSeconds=0
        let hit=r.nearestTrain(to:p)
        if let point=r.nearestScenePoint(to:p),let identity=captureIdentity?() {
            selectedPoint=point
            let choice=DiagramDragModifiers.selection(point:point.kind,flags:event.modifierFlags)
            drag = .init(identity:identity,trainID:point.trainID,index:point.index,point:choice.point,scope:choice.scope,seconds:0)
        } else if let id=hit,let identity=captureIdentity?() {
            drag = .init(identity:identity,trainID:id,index:0,point:.pass,scope:.wholeTrain,seconds:0)
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start=mouseStart,let r=interactionRenderer,drag != nil else{return}
        let dx=convert(event.locationInWindow,from:nil).x-start.x
        let raw=Double(dx)*r.secondsPerPixel/Double(r.scale)
        dragSeconds=abs(dx)>=3 && raw.isFinite && abs(raw)<Double(Int64.max) ? Int64(raw.rounded()):0
        needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {
        if drag != nil {mouseDragged(with:event)}
        defer {drag=nil;mouseStart=nil;dragSeconds=0;needsDisplay=true}
        guard let r=interactionRenderer else{return}
        if let drag,dragSeconds != 0 {
            commit?(.init(identity:drag.identity,trainID:drag.trainID,index:drag.index,point:drag.point,scope:drag.scope,seconds:dragSeconds))
        } else {
            let hit = r.nearestTrain(to: convert(event.locationInWindow, from: nil))
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if flags == .command, let onToggleSelection {
                if let hit { onToggleSelection(hit) }
            } else {
                onSelect?(hit)
            }
        }
    }
    override func cancelOperation(_ sender:Any?) {drag=nil;mouseStart=nil;keyboardDraft=nil;dragSeconds=0;needsDisplay=true}
    private func reveal(_ point:DiagramScene.Point,renderer r:DiagramRenderer) {
        guard let scroll=enclosingScrollView as? DiagramNativeScrollView else{return}
        let viewport=scroll.contentView.bounds,p=r.viewPoint(fromScene:point.position)
        let pinned=viewport.width/r.scale >= r.leftMargin+r.rightMargin+320
        let left=pinned ? r.leftMargin*r.scale+12:16
        let right=pinned ? r.rightMargin*r.scale+12:16
        let visible=CGRect(x:viewport.minX+left,y:viewport.minY+16,width:max(1,viewport.width-left-right),height:max(1,viewport.height-32))
        if !visible.contains(p) {
            scroll.scroll(to:CGPoint(x:p.x-left-visible.width/2,y:p.y-viewport.height/2))
        }
    }
    override func keyDown(with event:NSEvent) {
        let flags=event.modifierFlags.intersection([.command,.control,.option,.shift])
        let isArrow = (123...126).contains(event.keyCode)
        if flags.isEmpty, isArrow, let scroll = enclosingScrollView as? DiagramNativeScrollView {
            guard !hasPendingEdit else { return }
            var origin = scroll.contentView.bounds.origin
            switch event.keyCode {
            case 123: origin.x -= 40
            case 124: origin.x += 40
            case 125: origin.y += 40
            case 126: origin.y -= 40
            default: break
            }
            scroll.scroll(to: origin)
            return
        }
        guard let r=interactionRenderer else{super.keyDown(with:event);return}
        if flags == [.command,.option], isArrow {
            guard !hasPendingEdit,let scroll=enclosingScrollView as? DiagramNativeScrollView else{return}
            let horizontal=event.keyCode==123 || event.keyCode==124
            let increase=event.keyCode==124 || event.keyCode==126
            scroll.perform(.zoom(horizontal ? .horizontal:.vertical,increase ? 1.1:1/1.1))
            return
        }
        if event.keyCode==53 {cancelOperation(nil);return}
        if event.keyCode==36 || event.keyCode==76 {
            if let draft=keyboardDraft {keyboardDraft=nil;commit?(draft);needsDisplay=true}
            return
        }
        if event.keyCode==48 {cancelOperation(nil);focusInspector?();return}
        if flags == .shift && [123,124].contains(event.keyCode) {
            let trains=r.trains.filter(r.isTrainDisplayed)
            guard !trains.isEmpty else{return}
            let current=trains.firstIndex {$0.id==r.selectedTrainID} ?? (event.keyCode==124 ? -1:0)
            let index=(current+(event.keyCode==124 ? 1:-1)+trains.count)%trains.count
            keyboardDraft=nil;selectedPoint=nil;onSelect?(trains[index].id)
            if let point=r.makeScene().pointsByTrain[trains[index].id]?.first {reveal(point,renderer:r)}
            return
        }
        if flags == .shift && [125,126].contains(event.keyCode),let id=r.selectedTrainID {
            let points=r.makeScene().pointsByTrain[id] ?? []
            guard !points.isEmpty else{return}
            let old=selectedPoint.flatMap {p in points.firstIndex(of:p)} ?? (event.keyCode==125 ? -1:0)
            selectedPoint=points[(old+(event.keyCode==125 ? 1:-1)+points.count)%points.count]
            keyboardDraft=nil
            if let selectedPoint {reveal(selectedPoint,renderer:r)}
            needsDisplay=true;return
        }
        if (flags == .option || flags == [.option,.shift]) && [123,124].contains(event.keyCode),
           let p=selectedPoint,p.trainID==r.selectedTrainID,let identity=captureIdentity?() {
            let seconds=(keyboardDraft?.seconds ?? 0)+(event.keyCode==124 ? 1:-1)*(flags.contains(.shift) ? 10:1)
            keyboardDraft = .init(identity:keyboardDraft?.identity ?? identity,trainID:p.trainID,index:p.index,point:p.kind,scope:.point,seconds:seconds)
            needsDisplay=true;return
        }
        super.keyDown(with:event)
    }
}

private extension CGPoint {
    static func +(lhs:CGPoint,rhs:CGPoint) -> CGPoint {.init(x:lhs.x+rhs.x,y:lhs.y+rhs.y)}
    static func -(lhs:CGPoint,rhs:CGPoint) -> CGPoint {.init(x:lhs.x-rhs.x,y:lhs.y-rhs.y)}
}
