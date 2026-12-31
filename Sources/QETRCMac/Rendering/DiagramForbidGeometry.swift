import AppKit

/// Derived native maintenance-window rectangles. No serialized forbid or
/// directional station data is changed by this presentation projection.
struct DiagramForbidRegion {
    enum Hatch: Int { case cross = 14, forward = 13, backward = 12 }
    let frame:CGRect
    let construction:Bool
    let hatch:Hatch
    var polygon:[CGPoint]? = nil
    static let hatchSpacing:CGFloat=16
    static let hatchStrokeWidth:CGFloat=0.5
    static let hatchOpacity:CGFloat=0.22
    static let constructionTintOpacity:CGFloat=0.045
}

extension DiagramRenderer {
    func forbidRegions() -> [DiagramForbidRegion] {
        guard makeScene().diagnostics.isEmpty else { return [] }
        let coordinates=stationCoordinates
        var result:[DiagramForbidRegion]=[]
        for rail in railways {
            for window in rail.forbids where isForbidDisplayed(window,on:rail) {
                guard let i=TrainRailwayBinding.stationIndex(named:window.from,on:rail),
                      let j=TrainRailwayBinding.stationIndex(named:window.to,on:rail),
                      let y1=coordinates[rail.id]?[i],let y2=coordinates[rail.id]?[j],i != j,
                      let settings=rail.forbidSettings[window.name] else { continue }
                if let e=window.fourClock {
                    guard e.period==Int64(periodHours)*3600,!e.empty else{continue}
                    let shared=RulerDepartureAdvice.isSingle(rail,from:i,to:j) && RailwayLeg.chain(rail.stations,down:j<i).contains(RailwayLeg(from:j,to:i))
                    let hatch:DiagramForbidRegion.Hatch=shared ? .cross : (i<j ? .forward:.backward)
                    let right=chartWidth-rightMargin,scale=secondsPerPixel
                    func x(_ t:Int64,_ cycle:Int)->CGFloat {leftMargin+CGFloat(Double(t+Int64(cycle)*e.period-Int64(startHour)*3600)/scale)}
                    for cycle in -2...2 {
                        let a=x(e.fromStart,cycle),b=x(e.fromEnd,cycle),c=x(e.toStart,cycle),d=x(e.toEnd,cycle)
                        let ia=min(2,(b-a)/3),ic=min(2,(d-c)/3)
                        let outline=[CGPoint(x:a+ia,y:y1),CGPoint(x:b-ia,y:y1),CGPoint(x:d-ic,y:y2),CGPoint(x:c+ic,y:y2)]
                        let points=Self.clipForbidPolygon(outline,left:leftMargin,right:right)
                        guard points.count>=3 else{continue}
                        let xs=points.map(\.x),ys=points.map(\.y)
                        guard let lo=xs.min(),let hi=xs.max(),let yl=ys.min(),let yh=ys.max(),hi>lo,yh>yl else{continue}
                        result.append(.init(frame:CGRect(x:lo,y:yl,width:hi-lo,height:yh-yl),construction:window.name=="综合施工",hatch:hatch,polygon:points))
                    }
                    continue
                }
                // An undivided forbid is painted only from its down nodes.
                if !settings.different && i > j { continue }
                let start=timePosition(minute:window.start),end=timePosition(minute:window.end)
                if start == end { continue }
                let shared=RulerDepartureAdvice.isSingle(rail,from:i,to:j)
                let hatch:DiagramForbidRegion.Hatch = !settings.different || shared ? .cross : (i < j ? .forward : .backward)
                for (a,b) in DiagramScene.clippedLeg(from:.init(x:start,y:0),to:.init(x:end,y:0),left:leftMargin,width:chartWidth-leftMargin-rightMargin,periodWidth:CGFloat(Double(periodHours)*3600/secondsPerPixel)) {
                    result.append(.init(frame:.init(x:a.x,y:min(y1,y2),width:b.x-a.x,height:abs(y2-y1)),construction:window.name == "综合施工",hatch:hatch))
                }
            }
        }
        return result
    }
    private static func clipForbidPolygon(_ polygon:[CGPoint],left:CGFloat,right:CGFloat)->[CGPoint] {
        func clip(_ vertices:[CGPoint],edge:CGFloat,keep:(CGFloat)->Bool)->[CGPoint] {
            guard var previous=vertices.last else{return []}
            var result=[CGPoint]()
            for current in vertices {
                if keep(previous.x) != keep(current.x) {
                    let ratio=(edge-previous.x)/(current.x-previous.x)
                    result.append(CGPoint(x:edge,y:previous.y+ratio*(current.y-previous.y)))
                }
                if keep(current.x){result.append(current)}
                previous=current
            }
            return result
        }
        return clip(clip(polygon,edge:left,keep:{$0>=left}),edge:right,keep:{$0<=right})
    }
}
