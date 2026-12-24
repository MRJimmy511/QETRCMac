import SwiftUI

/// Explicit export scope. Full-page output ignores temporary filters and
/// selection. Current-view output captures their current values and zoom.
/// The viewport is captured separately by the Canvas scroll geometry.
enum DiagramOutputScope { case fullPage, currentView }

@MainActor extension DiagramWorkspace {
    func diagramRenderer(scope: DiagramOutputScope,page:DiagramPage? = nil,adaptiveTables:Bool = false) -> DiagramRenderer {
        let activePage=page ?? self.activePage
        let presentationState:WindowState?
        if adaptiveTables {
            if scope == .currentView {presentationState=windowState}
            else {
                presentationState = WindowState()
                presentationState?.sidebarStudies = windowState.sidebarStudies
                presentationState?.sidebarChoices = windowState.sidebarChoices
            }
        } else {presentationState=nil}
        return DiagramCanvas(railways: railways(on:activePage), trains: scope == .fullPage ? document.trains : canvasTrains, paths: document.paths, routings: document.routings, selectedTrainID: .constant(scope == .currentView ? selectedTrainID : nil), scale: scope == .fullPage ? 1 : scale, startHour: activePage.startHour, endHour: activePage.endHour, maxPassedStations: document.options.maxPassedStations, secondsPerPixel: activePage.secondsPerPixel, pixelsPerKilometer: activePage.pixelsPerKilometer, secondsPerPixelY: activePage.secondsPerPixelY, minuteMarkGapPixels: activePage.minuteMarkGapPixels, margins: activePage.margins, periodHours: document.options.periodHours, minutesPerVerticalLine: activePage.minutesPerVerticalLine, minutesPerVerticalSecond: activePage.minutesPerVerticalSecond, minutesPerVerticalBold: activePage.minutesPerVerticalBold, dashSecondLevelVerticalLines: activePage.dashSecondLevelVerticalLines, defaultGridWidth: activePage.defaultGridWidth, boldGridWidth: activePage.boldGridWidth, validWidth: activePage.validWidth, showLineInStation: activePage.showLineInStation, showFullTrainName: activePage.showFullTrainName, showTimeMark: activePage.showTimeMark, secondRoundOption: activePage.secondRoundOption, showStationLevel: activePage.showStationLevel, boldLineLevel: activePage.boldLineLevel, gridColorHex: activePage.gridColorHex, textColorHex: activePage.textColorHex, backgroundColorHex: activePage.backgroundColorHex, inverseColors: activePage.inverseColors, hiddenCategories: [], showLinkLines: activePage.showLinkLines, showNonLocalLinkLines: activePage.showNonLocalLinkLines, maxLinkLineDuration: activePage.maxLinkLineDuration, linkLineLabelType: activePage.linkLineLabelType, linkLineColor: activePage.linkLineColor, floatingLinkLine: activePage.floatingLinkLine, baseLinkHeight: activePage.baseLinkHeight, stepLinkHeight: activePage.stepLinkHeight, showRulerBar: activePage.showRulerBar, showMileBar: activePage.showMileBar, showCountBar: activePage.showCountBar, avoidLabelOverlap: activePage.avoidLabelOverlap, startLabelHeight: activePage.startLabelHeight, endLabelHeight: activePage.endLabelHeight, baseLabelHeight: activePage.baseLabelHeight, stepLabelHeight: activePage.stepLabelHeight, trainLabelColor: activePage.trainLabelColor, trainNameMarkStyle: activePage.trainNameMarkStyle, showEndTrainName: activePage.showEndTrainName, hideStartLabelStarting: activePage.hideStartLabelStarting, hideStartLabelNonStarting: activePage.hideStartLabelNonStarting, hideEndLabelTerminal: activePage.hideEndLabelTerminal, hideEndLabelNonTerminal: activePage.hideEndLabelNonTerminal, hideEndLabelLink: activePage.hideEndLabelLink, onShiftTrain: shiftTrain, onMoveStop: shiftStop, routingTrains:document.trains, counterPassenger:DiagramCounterProjection.passengers(in:document), typography:.effective(page:activePage), hideNonFirstSideHeader:DiagramTypography.effectiveConfig(page:activePage)["hide_non_first_side_header"] as? Bool ?? true, presentationViewport:scope == .currentView ? windowState.diagramViewport : nil, bindings: bindingResult,windowState:presentationState,outputRevision:session.revision,outputDocumentID:session.documentID,typeLineWidths:document.typeStyles.mapValues(\.lineWidth)).renderer
    }
}
