import Foundation
import CoreGraphics

/// A page anchor uses local railway geometry; gaps between railways retain
/// their own page distance and are never multiplied as station spacing.
struct DiagramGeometryAnchor {
    enum Ordinate {
        case page(CGFloat)
        case railway(UUID,fraction:CGFloat)
        case gapAfter(UUID,distance:CGFloat)
        case before(UUID,distance:CGFloat)
    }
    let seconds:Double
    let ordinate:Ordinate
    init(renderer:DiagramRenderer,viewPoint:CGPoint) {
        let x=viewPoint.x/renderer.scale,y=viewPoint.y/renderer.scale
        seconds=Double(x-renderer.leftMargin)*renderer.secondsPerPixel
        let coordinates=renderer.stationCoordinates
        var found:Ordinate = .page(y)
        var previous:(UUID,CGFloat)?
        for rail in renderer.railways {
            let values=(coordinates[rail.id] ?? []).compactMap {$0}
            guard let first=values.first,let last=values.last else{continue}
            if y<first {
                if let p=previous {found = .gapAfter(p.0,distance:y-p.1)}
                else {found = .before(rail.id,distance:y-first)}
                previous=nil;break
            }
            if y<=last {
                found = .railway(rail.id,fraction:last>first ? (y-first)/(last-first):0)
                previous=nil;break
            }
            previous=(rail.id,last)
        }
        if let p=previous {found = .gapAfter(p.0,distance:y-p.1)}
        ordinate=found
    }
    func viewPoint(renderer:DiagramRenderer) -> CGPoint {
        let y:CGFloat
        switch ordinate {
        case let .page(value):y=value
        case let .railway(id,fraction):
            let values=(renderer.stationCoordinates[id] ?? []).compactMap {$0}
            y=(values.first ?? renderer.topMargin)+fraction*((values.last ?? renderer.topMargin)-(values.first ?? renderer.topMargin))
        case let .gapAfter(id,distance):y=((renderer.stationCoordinates[id] ?? []).compactMap {$0}.last ?? renderer.topMargin)+distance
        case let .before(id,distance):y=((renderer.stationCoordinates[id] ?? []).compactMap {$0}.first ?? renderer.topMargin)+distance
        }
        return .init(x:(renderer.leftMargin+CGFloat(seconds/renderer.secondsPerPixel))*renderer.scale,y:y*renderer.scale)
    }
}
