import Foundation

enum DiagramPagination {
    /// Frozen DiagramWidget::toPdfAsyncMultiPage window sequence. Noncanonical
    /// raw end hours remain preserved in the document, but are not silently
    /// normalized into a different pagination contract.
    static func windows(page:DiagramPage,periodHours:Int,hoursPerPage:Int) -> [DiagramPage]? {
        guard TrainTimeCalculations.periodSeconds(periodHours) != nil,hoursPerPage > 0,
              hoursPerPage <= periodHours,page.startHour >= 0,page.startHour < periodHours,
              page.endHour >= 0,page.endHour <= periodHours else { return nil }
        var hours=page.endHour-page.startHour
        if hours <= 0 { hours+=periodHours }
        let count=(hours-1)/hoursPerPage+1
        guard count <= 256 else { return nil }
        return (0..<count).map { index in
            var copy=page
            copy.startHour=(page.startHour+index*hoursPerPage)%periodHours
            copy.endHour=index == count-1 ? page.endHour : (copy.startHour+hoursPerPage)%periodHours
            return copy
        }
    }
}

@MainActor extension DiagramWorkspace {
    func exportPagedDiagramPDF(hoursPerPage:Int = 4) {
        guard let windows=DiagramPagination.windows(page:activePage,periodHours:document.options.periodHours,hoursPerPage:hoursPerPage),
              let data=DiagramExport.pdf(pages:windows.map { diagramRenderer(scope:.fullPage,page:$0,adaptiveTables:true) }) else {
            status="无法分页导出：时间范围、每页小时数或页面几何无效";return
        }
        exportDiagramData(data,name:"\(activePage.name)-分页.pdf",type:.pdf)
    }
}
