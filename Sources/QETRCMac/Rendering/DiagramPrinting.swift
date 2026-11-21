import AppKit
import SwiftUI

/// A borrowed immutable presentation, never a new document owner. Native print
/// cancellation cannot mutate document/history/checkpoints.
@MainActor final class DiagramPrintView: NSView {
    enum Pagination { case fitPage, tileVertically }
    private let imageRenderer: DiagramDrawing
    init?(renderer: DiagramRenderer, viewport:CGRect? = nil) {
        guard let imageRenderer=DiagramExport.content(renderer:renderer,viewport:viewport) else { return nil }
        self.imageRenderer=imageRenderer
        super.init(frame:.init(x:0,y:0,width:imageRenderer.size.width,height:imageRenderer.size.height))
    }
    required init?(coder:NSCoder) { nil }
    override func draw(_ dirtyRect:NSRect) {
        guard let context=NSGraphicsContext.current?.cgContext else { return }
        imageRenderer.render { _,draw in draw(context) }
    }
    func operation(pagination:Pagination, printInfo:NSPrintInfo = .shared) -> NSPrintOperation {
        let info=printInfo.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = pagination == .fitPage ? .fit : .automatic
        info.isHorizontallyCentered=true;info.isVerticallyCentered=false
        let operation=NSPrintOperation(view:self,printInfo:info)
        operation.showsPrintPanel=true;operation.showsProgressPanel=true
        return operation
    }
}

@MainActor extension DiagramWorkspace {
    func printDiagram(scope:DiagramOutputScope = .fullPage, pagination:DiagramPrintView.Pagination = .fitPage) {
        guard scope != .currentView || windowState.diagramViewport != nil else { status="无法打印：当前视口尚未完成布局";return }
        guard let view=DiagramPrintView(renderer:diagramRenderer(scope:scope,adaptiveTables:true),viewport:scope == .currentView ? windowState.diagramViewport : nil) else {
            status="无法打印：页面尺寸或几何无效";return
        }
        DiagramOutputEvents.record("print.begin",session:session,detail:String(describing:pagination))
        let completed=view.operation(pagination:pagination).run()
        DiagramOutputEvents.record(completed ? "print.submitted" : "print.cancel",session:session)
        status=completed ? "打印任务已提交" : "已取消打印"
    }
}
