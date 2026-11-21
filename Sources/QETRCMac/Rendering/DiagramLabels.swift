import SwiftUI
import AppKit

struct DiagramLabel {
    enum Kind { case start, end, boundary, arrival, departure, link }
    let trainID: UUID
    let runIndex: Int
    let kind: Kind
    let text: String
    let frame: CGRect
    let font: NSFont
    let leaders: [[CGPoint]]
    var visualBounds:CGRect {
        leaders.flatMap {$0}.reduce(frame) { $0.union(CGRect(x:$1.x,y:$1.y,width:0.001,height:0.001)) }.insetBy(dx:-1,dy:-1)
    }
}

struct DiagramAnnotations {
    let labels:[DiagramLabel]
    let linkHeights:[Int:CGFloat]
}

struct DiagramConnectionGeometry {
    let trainID:UUID
    let polylines:[[CGPoint]]

    func containsNativeCosmeticPoint(_ point:CGPoint) -> Bool {
        let path=CGMutablePath()
        for points in polylines { for (a,b) in zip(points,points.dropFirst()) where a != b {
            path.move(to:a);path.addLine(to:b)
        } }
        // QGraphicsPathItem uses the control rect for width==0 and a 1e-8
        // shape stroke (qgraphicsitem.cpp::qt_graphicsItem_shapeFromPath).
        // Expanding this to a half-point would create extra clickable areas.
        guard path.boundingBoxOfPath.contains(point) else { return false }
        return path.contains(point) || path.copy(strokingWithWidth:0.00000001,lineCap:.square,lineJoin:.bevel,miterLimit:2).contains(point)
    }
}

extension DiagramRenderer {
    func labels(in scene:DiagramScene) -> [DiagramLabel] { annotations(in:scene).labels }

    func connectionGeometry(in scene:DiagramScene,annotations:DiagramAnnotations) -> [DiagramConnectionGeometry] {
        return layoutMemo.value("connections-\(scene.identity)") {
        let width=scene.plotRange.upperBound-scene.plotRange.lowerBound
        let periodWidth=CGFloat(Double(periodHours)*3600/secondsPerPixel)
        return routingLinks().enumerated().map { index,link in
            let down=(link.direction == 0) != link.isPost
            let height=annotations.linkHeights[index] ?? 0
            let y=link.toPoint.y+(down ? -height : height)
            let pieces=DiagramScene.clippedLeg(from:.init(x:link.fromPoint.x,y:y),to:.init(x:link.toPoint.x,y:y),left:scene.plotRange.lowerBound,width:width,periodWidth:periodWidth)
            let polylines=pieces.map { a,b -> [CGPoint] in
                var points:[CGPoint]=[]
                if a.x == link.fromPoint.x { points.append(link.fromPoint) }
                points += [a,b]
                if b.x == link.toPoint.x { points.append(link.toPoint) }
                return points
            }
            return .init(trainID:link.ownerTrainID,polylines:polylines)
        }
    }

    }

    /// Frozen TrainItem label rules, with a bounded positive-step policy for
    /// zero spacing. Occupancy is per railway station and side, including ends.
    func annotations(in scene:DiagramScene) -> DiagramAnnotations {
        layoutMemo.value("annotations-\(scene.identity)") { buildAnnotations(in:scene) }
    }
    private func buildAnnotations(in scene:DiagramScene) -> DiagramAnnotations {
        struct Occupied { let x:CGFloat;let left:CGFloat;let right:CGFloat;let height:CGFloat }
        struct Row: Hashable { let railway:UUID;let station:Int;let below:Bool }
        var occupied: [Row:[Occupied]] = [:]
        var result: [DiagramLabel] = []
        let links=routingLinks()
        var linkHeights:[Int:CGFloat]=[:]
        var layers:[Row:[[(CGFloat,CGFloat)]]] = [:]
        let periodWidth=CGFloat(Double(periodHours)*3600/secondsPerPixel)
        guard scene.diagnostics.isEmpty,periodWidth.isFinite,periodWidth > 0,periodWidth <= CGFloat(Int32.max) else { return .init(labels:[],linkHeights:[:]) }
        func layer(row:Row,start:CGFloat,end:CGFloat) -> Int {
            let a=CGFloat(Int(start)),b=CGFloat(Int(end)),full=CGFloat(Int(periodWidth))
            let pieces: [(CGFloat,CGFloat)] = a > b ? [(a,full),(0,b)] : [(a,b)]
            var rows=layers[row,default:[]]
            let index=rows.firstIndex { occupied in
                !occupied.contains { old in pieces.contains { max(old.0,$0.0)<min(old.1,$0.1) } }
            } ?? rows.count
            if index == rows.count { rows.append([]) }
            rows[index].append(contentsOf:pieces);layers[row]=rows
            return index
        }
        func occupyLink(_ index:Int) {
            guard linkHeights[index] == nil,let railway=links[index].railwayID else { return }
            let link=links[index]
            var start=link.fromPoint.x-leftMargin
            let end=link.toPoint.x-leftMargin
            if let label=link.label,start <= scene.plotRange.upperBound-leftMargin,start <= end {
                start=min(start,end-DiagramTypography.measure(label,font:typography.train).width)
            }
            let row=Row(railway:railway,station:link.stationIndex,below:!((link.direction == 0) != link.isPost))
            let indexLayer=layer(row:row,start:start,end:end)
            linkHeights[index]=floatingLinkLine ? CGFloat(baseLinkHeight)+CGFloat(indexLayer)*CGFloat(stepLinkHeight) : 0
        }

        func height(row:Row,x:CGFloat,left:CGFloat,right:CGFloat,start:Bool) -> CGFloat {
            if !avoidLabelOverlap { return CGFloat(start ? startLabelHeight : endLabelHeight) }
            if trainNameMarkStyle == 1 {
                let index=layer(row:row,start:max(x-left-leftMargin,0),end:min(x+right-leftMargin,scene.plotRange.upperBound-leftMargin))
                return CGFloat(baseLinkHeight)+CGFloat(index)*CGFloat(stepLinkHeight)
            }
            let existing=occupied[row,default:[]]
            let blocked=Set(existing.filter {
                abs($0.x-x)<=200 && max(x-left,$0.x-$0.left)<=min(x+right,$0.x+$0.right)
            }.map(\.height))
            let step=stepLabelHeight > 0 ? CGFloat(stepLabelHeight) : max(DiagramTypography.measure("M",font:typography.train).height,10)
            var value=CGFloat(baseLabelHeight)
            for _ in 0...existing.count {
                if !blocked.contains(value) { break };value+=step
            }
            occupied[row,default:[]].append(.init(x:x,left:left,right:right,height:value))
            return value
        }
        for train in trains where isTrainDisplayed(train) {
            for (ri,run) in (bindings.trains[train.id]?.runs ?? []).enumerated() {
                let rows=resolvedRows(for:train,run:run)
                guard let first=rows.first,let last=rows.last else { continue }
                let alias=run.direction == 1 ? train.upNumber : train.downNumber
                let name=showFullTrainName || alias.isEmpty ? train.number : alias
                let size=DiagramTypography.measure(name,font:typography.train)
                let w=size.width,h=size.height, down=run.direction == 0
                if showLinkLines == 2 {
                    for index in links.indices where links[index].ownerTrainID == train.id && links[index].railwayID == run.railwayID { occupyLink(index) }
                }
                let start=CGPoint(x:timePosition(minute:first.stop.arrival,second:first.stop.arrivalSecond),y:first.y)
                let end=CGPoint(x:timePosition(minute:last.stop.departure,second:last.stop.departureSecond),y:last.y)
                if run.startLabel && scene.plotRange.contains(start.x) && showsStartLabel(for:train,stops:rows,run:run) {
                    let declared=Self.endpoint(train.origin,contains:first.stop.station)
                    let row=Row(railway:run.railwayID,station:run.stops.first!.stationIndex,below:!down)
                    let left=CGFloat(Int(declared ? w/2 : w)),right=CGFloat(Int(declared ? w/2 : 0))
                    let height=height(row:row,x:start.x,left:left,right:right,start:true)
                    let y=start.y+(down ? -height : height)
                    let origin=declared ? CGPoint(x:start.x-w/2,y:down ? y-h : y) : CGPoint(x:start.x-w,y:down ? y-h : y)
                    let leaders: [[CGPoint]] = declared
                        ? [[start,.init(x:start.x,y:y)],[.init(x:start.x-w/2,y:y),.init(x:start.x+w/2,y:y)]]
                        : [[start,.init(x:start.x,y:y),.init(x:start.x-w,y:y),.init(x:start.x-w-h,y:y+(down ? -h : h))]]
                    result.append(.init(trainID:train.id,runIndex:ri,kind:.start,text:name,frame:.init(origin:origin,size:size),font:typography.train,leaders:leaders))
                }
                if run.endLabel && scene.plotRange.contains(end.x) && showsEndLabel(for:train,stops:rows,run:run) {
                    let declared=Self.endpoint(train.destination,contains:last.stop.station)
                    let width=showEndTrainName ? w : 0
                    let row=Row(railway:run.railwayID,station:run.stops.last!.stationIndex,below:down)
                    let height=(!showEndTrainName && avoidLabelOverlap) ? CGFloat(baseLabelHeight)
                        : height(row:row,x:end.x,left:CGFloat(Int(declared ? width/2 : 0)),right:CGFloat(Int(declared ? width/2 : width)),start:false)
                    let y=end.y+(down ? height : -height)
                    let origin=declared ? CGPoint(x:end.x-width/2,y:down ? y : y-h) : CGPoint(x:end.x,y:down ? y : y-h)
                    let base=CGFloat(baseLabelHeight),mid=y+(down ? -base/2 : base/2)
                    let leaders: [[CGPoint]] = declared
                        ? [[end,.init(x:end.x,y:mid)],[.init(x:end.x-base/3,y:mid),.init(x:end.x+base/3,y:mid),.init(x:end.x,y:y),.init(x:end.x-base/3,y:mid)],[.init(x:end.x-width/2,y:y),.init(x:end.x+width/2,y:y)]]
                        : [[end,.init(x:end.x,y:y),.init(x:end.x+width+h,y:y),.init(x:end.x+width,y:y+(down ? h : -h))]]
                    result.append(.init(trainID:train.id,runIndex:ri,kind:.end,text:showEndTrainName ? name : " ",frame:.init(origin:origin,size:.init(width:width,height:h)),font:typography.train,leaders:leaders))
                }
                for edge in scene.boundaries where edge.trainID == train.id && edge.runIndex == ri {
                    result.append(.init(trainID:train.id,runIndex:ri,kind:.boundary,text:name,
                        frame:.init(x:edge.isLeft ? edge.position.x-w : edge.position.x,y:edge.position.y-h/2,width:w,height:h),font:typography.train,leaders:[]))
                }
                guard showsTimeMarks(for:train) else { continue }
                for (i,row) in rows.enumerated() {
                    let stopped=row.stop.arrivalTime.seconds != row.stop.departureTime.seconds
                    let a=CGPoint(x:timePosition(minute:row.stop.arrival,second:row.stop.arrivalSecond),y:row.y)
                    let d=CGPoint(x:timePosition(minute:row.stop.departure,second:row.stop.departureSecond),y:row.y)
                    func mark(_ p:CGPoint,_ arrival:Bool) {
                        guard scene.plotRange.contains(p.x) else { return }
                        let text=minuteMark(minute:arrival ? row.stop.arrival : row.stop.departure,second:arrival ? row.stop.arrivalSecond : row.stop.departureSecond)
                        let font=NSFont.systemFont(ofSize:12),size=DiagramTypography.measure(text,font:font)
                        result.append(.init(trainID:train.id,runIndex:ri,kind:arrival ? .arrival : .departure,text:text,
                            frame:.init(x:arrival ? p.x : p.x-size.width,y:(arrival == down) ? p.y-size.height : p.y,width:size.width,height:size.height),font:font,leaders:[]))
                    }
                    if showTimeMark == 2 {
                        if stopped && (run.startLabel || i > 0) { mark(a,true) }
                        if i == rows.count-1 { if run.endLabel && !stopped { mark(d,true) } }
                        else { mark(d,false) }
                    } else {
                        if (stopped || i == rows.count-1) && (run.startLabel || i > 0) { mark(a,true) }
                        if i != rows.count-1 || (stopped && run.endLabel) { mark(d,false) }
                    }
                }
            }
        }
        if showLinkLines == 1 { for index in links.indices { occupyLink(index) } }
        for (index,link) in links.enumerated() {
            guard let text=link.label,!text.isEmpty,link.fromPoint.x <= scene.plotRange.upperBound,
                  let ri=bindings.trains[link.ownerTrainID]?.runs.firstIndex(where:{ $0.railwayID == link.railwayID }) else { continue }
            let down=(link.direction == 0) != link.isPost
            let y=link.toPoint.y+(down ? -(linkHeights[index] ?? 0) : (linkHeights[index] ?? 0))
            let pieces=DiagramScene.clippedLeg(from:.init(x:link.fromPoint.x,y:y),to:.init(x:link.toPoint.x,y:y),left:scene.plotRange.lowerBound,width:scene.plotRange.upperBound-scene.plotRange.lowerBound,periodWidth:periodWidth)
            guard let piece=pieces.last else { continue }
            let size=DiagramTypography.measure(text,font:typography.train)
            result.append(.init(trainID:link.ownerTrainID,runIndex:ri,kind:.link,text:text,frame:.init(x:piece.1.x-size.width,y:down ? y-size.height : y,width:size.width,height:size.height),font:typography.train,leaders:[]))
        }
        return .init(labels:result,linkHeights:linkHeights)
    }

    static func endpoint(_ declared:String,contains station:String) -> Bool {
        let a=declared.components(separatedBy:"::"),b=station.components(separatedBy:"::")
        let af=a.dropFirst().joined(separator:"::"),bf=b.dropFirst().joined(separator:"::")
        return !declared.isEmpty && a.first == b.first && (af.isEmpty || bf.isEmpty || af == bf)
    }
}
