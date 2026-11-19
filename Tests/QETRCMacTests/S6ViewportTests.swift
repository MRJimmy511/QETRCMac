import CoreGraphics
import Testing
@testable import QETRCMac

@Test func s6ViewportRejectsTransientInvalidMeasurementsAndPreservesScrollOffsets() {
    let content = CGRect(x: -200, y: -1500, width: 2118, height: 6180)
    #expect(DiagramViewport.measured(contentFrame: content, viewportSize: .init(width: 558, height: 594.5)) == CGRect(x: 200, y: 1500, width: 558, height: 594.5))
    #expect(DiagramViewport.measured(contentFrame: content, viewportSize: .init(width: 558, height: 0)) == nil)
    #expect(DiagramViewport.measured(contentFrame: content, viewportSize: .init(width: 0, height: 500)) == nil)
    #expect(DiagramViewport.measured(contentFrame: content, viewportSize: .init(width: 558, height: -CGFloat.infinity)) == nil)
    #expect(DiagramViewport.measured(contentFrame: .zero, viewportSize: .init(width: 558, height: 500)) == nil)
    #expect(DiagramViewport.measured(contentFrame: .init(x: CGFloat.infinity, y: 0, width: 2118, height: 6180), viewportSize: .init(width: 558, height: 500)) == nil)
    #expect(DiagramViewport.measured(contentFrame: .init(x: 1, y: 1, width: 2118, height: 6180), viewportSize: .init(width: 558, height: 500)) == CGRect(x: 0, y: 0, width: 558, height: 500))
}

@Test @MainActor func s6UnmeasuredCurrentViewRefusesInsteadOfExportingOrPrintingFullPage() {
    let workspace = DiagramWorkspace(document: .preview)
    let revision = workspace.session.revision
    #expect(workspace.windowState.diagramViewport == nil)
    workspace.exportDiagramPNG(scope: .currentView)
    #expect(workspace.status == "无法导出：当前视口尚未完成布局")
    workspace.exportDiagramPDF(scope: .currentView)
    #expect(workspace.status == "无法导出：当前视口尚未完成布局")
    workspace.printDiagram(scope: .currentView)
    #expect(workspace.status == "无法打印：当前视口尚未完成布局")
    #expect(workspace.session.revision == revision)
}

@Test func s6ViewportMeasurementIncludesVisibleSizeForResizeNotifications() {
    let frame = CGRect(x: -200, y: -1500, width: 2118, height: 6180)
    let before = DiagramViewport.Measurement(contentFrame: frame, viewportSize: .init(width: 558, height: 594.5))
    let resized = DiagramViewport.Measurement(contentFrame: frame, viewportSize: .init(width: 800, height: 600))
    #expect(before != resized)
    #expect(before.viewport == CGRect(x: 200, y: 1500, width: 558, height: 594.5))
    #expect(resized.viewport == CGRect(x: 200, y: 1500, width: 800, height: 600))
}
