import AppKit

/// Derived native maintenance-window rectangles. No serialized forbid or
/// directional station data is changed by this presentation projection.
struct DiagramForbidRegion {
    enum Hatch: Int { case cross = 14, forward = 13, backward = 12 }
    let frame:CGRect
    let construction:Bool
    let hatch:Hatch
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
                // An undivided forbid is painted only from its down nodes.
                if !settings.different && i > j { continue }
                let start=timePosition(minute:window.start),end=timePosition(minute:window.end)
                if start == end { continue }
                let hatch:DiagramForbidRegion.Hatch = !settings.different ? .cross : (i < j ? .forward : .backward)
                for (a,b) in DiagramScene.clippedLeg(from:.init(x:start,y:0),to:.init(x:end,y:0),left:leftMargin,width:chartWidth-leftMargin-rightMargin,periodWidth:CGFloat(Double(periodHours)*3600/secondsPerPixel)) {
                    result.append(.init(frame:.init(x:a.x,y:min(y1,y2),width:b.x-a.x,height:abs(y2-y1)),construction:window.name == "综合施工",hatch:hatch))
                }
            }
        }
        return result
    }
}
