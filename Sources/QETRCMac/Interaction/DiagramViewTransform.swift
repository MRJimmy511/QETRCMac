import Foundation
import CoreGraphics

struct DiagramViewTransform: Equatable {
    enum Axis { case horizontal, vertical, page }
    var pageZoom:CGFloat=1
    var axisX:CGFloat=1
    var axisY:CGFloat=1
    var scaleX:CGFloat {pageZoom*axisX}
    var scaleY:CGFloat {pageZoom*axisY}
    func scenePoint(view:CGPoint,offset:CGPoint = .zero) -> CGPoint {
        .init(x:(view.x+offset.x)/scaleX,y:(view.y+offset.y)/scaleY)
    }
    func viewPoint(scene:CGPoint,offset:CGPoint = .zero) -> CGPoint {
        .init(x:scene.x*scaleX-offset.x,y:scene.y*scaleY-offset.y)
    }
    func zoom(axis:Axis,factor:CGFloat,anchor:CGPoint,offset:CGPoint) -> (transform:Self,offset:CGPoint) {
        guard factor.isFinite,factor>0 else{return(self,offset)}
        var next=self
        switch axis {
        case .horizontal:next.axisX=min(max(axisX*factor,0.1),8)
        case .vertical:next.axisY=min(max(axisY*factor,0.1),8)
        case .page:next.pageZoom=min(max(pageZoom*factor,0.25),4)
        }
        let q=scenePoint(view:anchor,offset:offset),p=next.viewPoint(scene:q)
        return(next,.init(x:p.x-anchor.x,y:p.y-anchor.y))
    }
}
