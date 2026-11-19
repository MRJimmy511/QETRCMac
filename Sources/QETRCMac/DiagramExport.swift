import SwiftUI
import AppKit

@MainActor
enum DiagramExport {
    private static func renderedContent(railways: [Railway], trains: [Train], paths: [TrainPath], routings: [TrainRouting], startHour: Int, endHour: Int, maxPassedStations: Int, secondsPerPixel: Double, pixelsPerKilometer: Double, secondsPerPixelY: Double, minuteMarkGapPixels: Double = 200, margins: DiagramMargins = DiagramMargins(), periodHours: Int, minutesPerVerticalLine: Double, minutesPerVerticalSecond: Double, minutesPerVerticalBold: Double, dashSecondLevelVerticalLines: Bool, defaultGridWidth: Double = 1, boldGridWidth: Double = 2.5, showLineInStation: Bool, showFullTrainName: Bool, showTimeMark: Int, secondRoundOption: Int = 0, showStationLevel: Int, boldLineLevel: Int, gridColorHex: String, textColorHex: String, backgroundColorHex: String, inverseColors: Bool, hiddenCategories: Set<String>, showLinkLines: Int, showNonLocalLinkLines: Bool, maxLinkLineDuration: Int, linkLineLabelType: Int = 0, linkLineColor: Int = 0, floatingLinkLine: Bool = true, baseLinkHeight: Int = 5, stepLinkHeight: Int = 5, showRulerBar: Bool, showMileBar: Bool, showCountBar: Bool, avoidLabelOverlap: Bool, startLabelHeight: Int = 30, endLabelHeight: Int = 15, baseLabelHeight: Int, stepLabelHeight: Int, trainLabelColor: Int = 0, trainNameMarkStyle: Int = 0, showEndTrainName: Bool = true, hideStartLabelStarting: Bool = false, hideStartLabelNonStarting: Bool = false, hideEndLabelTerminal: Bool = false, hideEndLabelNonTerminal: Bool = false, hideEndLabelLink: Bool = false, bindings: DocumentBindingResult? = nil, selectedTrainID: Train.ID? = nil, scale: CGFloat = 1) -> DiagramDrawing? {
        let canvas = DiagramCanvas(railways: railways, trains: trains, paths: paths, routings: routings, selectedTrainID: .constant(selectedTrainID), scale: scale, startHour: startHour, endHour: endHour, maxPassedStations: maxPassedStations, secondsPerPixel: secondsPerPixel, pixelsPerKilometer: pixelsPerKilometer, secondsPerPixelY: secondsPerPixelY, minuteMarkGapPixels: minuteMarkGapPixels, margins: margins, periodHours: periodHours, minutesPerVerticalLine: minutesPerVerticalLine, minutesPerVerticalSecond: minutesPerVerticalSecond, minutesPerVerticalBold: minutesPerVerticalBold, dashSecondLevelVerticalLines: dashSecondLevelVerticalLines, defaultGridWidth: defaultGridWidth, boldGridWidth: boldGridWidth, showLineInStation: showLineInStation, showFullTrainName: showFullTrainName, showTimeMark: showTimeMark, secondRoundOption: secondRoundOption, showStationLevel: showStationLevel, boldLineLevel: boldLineLevel, gridColorHex: gridColorHex, textColorHex: textColorHex, backgroundColorHex: backgroundColorHex, inverseColors: inverseColors, hiddenCategories: hiddenCategories, showLinkLines: showLinkLines, showNonLocalLinkLines: showNonLocalLinkLines, maxLinkLineDuration: maxLinkLineDuration, linkLineLabelType: linkLineLabelType, linkLineColor: linkLineColor, floatingLinkLine: floatingLinkLine, baseLinkHeight: baseLinkHeight, stepLinkHeight: stepLinkHeight, showRulerBar: showRulerBar, showMileBar: showMileBar, showCountBar: showCountBar, avoidLabelOverlap: avoidLabelOverlap, startLabelHeight: startLabelHeight, endLabelHeight: endLabelHeight, baseLabelHeight: baseLabelHeight, stepLabelHeight: stepLabelHeight, trainLabelColor: trainLabelColor, trainNameMarkStyle: trainNameMarkStyle, showEndTrainName: showEndTrainName, hideStartLabelStarting: hideStartLabelStarting, hideStartLabelNonStarting: hideStartLabelNonStarting, hideEndLabelTerminal: hideEndLabelTerminal, hideEndLabelNonTerminal: hideEndLabelNonTerminal, hideEndLabelLink: hideEndLabelLink, onShiftTrain: { _, _ in }, onMoveStop: { _, _, _ in }, bindings: bindings)
        return content(renderer: canvas.renderer)
    }

    static func content(renderer: DiagramRenderer, viewport: CGRect? = nil) -> DiagramDrawing? {
        DiagramDrawing(renderer:renderer,viewport:viewport)
    }

    static func png(renderer: DiagramRenderer, scale: CGFloat = 2, viewport: CGRect? = nil) -> Data? {
        guard scale.isFinite, scale > 0, scale <= 4,
              renderer.chartWidth * renderer.chartHeight * scale * scale <= 128_000_000,
              let content = content(renderer:renderer,viewport:viewport) else { return nil }
        content.scale=scale
        guard let image=content.cgImage else { return nil }
        return NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
    }

    static func pdf(renderer: DiagramRenderer, viewport: CGRect? = nil) -> Data? {
        guard let content=content(renderer:renderer,viewport:viewport) else { return nil }
        return vectorPDF(content:content)
    }

    static func pdf(pages:[DiagramRenderer]) -> Data? {
        guard !pages.isEmpty,pages.count <= 256 else { return nil }
        let drawings=pages.compactMap { content(renderer:$0) }
        guard drawings.count == pages.count,let first=drawings.first else { return nil }
        let data=NSMutableData()
        guard let consumer=CGDataConsumer(data:data as CFMutableData) else { return nil }
        var mediaBox=CGRect(origin:.zero,size:first.size)
        guard let context=CGContext(consumer:consumer,mediaBox:&mediaBox,nil) else { return nil }
        for drawing in drawings {
            context.beginPDFPage(nil)
            context.setFillColor(NSColor.white.cgColor);context.fill(mediaBox)
            drawing.draw(in:context)
            context.endPDFPage()
        }
        context.closePDF();return data as Data
    }

    private static func vectorPDF(content: DiagramDrawing) -> Data? {
        let data=NSMutableData()
        guard let consumer=CGDataConsumer(data:data as CFMutableData) else { return nil }
        var completed=false
        content.render { size, draw in
            var box=CGRect(origin:.zero,size:size)
            guard let context=CGContext(consumer:consumer,mediaBox:&box,nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage();context.closePDF();completed=true
        }
        return completed ? data as Data : nil
    }


    static func png(railways: [Railway], trains: [Train], paths: [TrainPath] = [], routings: [TrainRouting] = [], startHour: Int = 0, endHour: Int = 24, maxPassedStations: Int = 3, secondsPerPixel: Double = 25, pixelsPerKilometer: Double = 4, secondsPerPixelY: Double = 12, minuteMarkGapPixels: Double = 200, margins: DiagramMargins = DiagramMargins(), periodHours: Int = 24, minutesPerVerticalLine: Double = 10, minutesPerVerticalSecond: Double = 30, minutesPerVerticalBold: Double = 60, dashSecondLevelVerticalLines: Bool = false, defaultGridWidth: Double = 1, boldGridWidth: Double = 2.5, showLineInStation: Bool = true, showFullTrainName: Bool = false, showTimeMark: Int = 1, secondRoundOption: Int = 0, showStationLevel: Int = 5, boldLineLevel: Int = 2, gridColorHex: String = "#AAAA7F", textColorHex: String = "#0000FF", backgroundColorHex: String = "#FFFFFF", inverseColors: Bool = false, hiddenCategories: Set<String> = [], showLinkLines: Int = 2, showNonLocalLinkLines: Bool = true, maxLinkLineDuration: Int = 0, linkLineLabelType: Int = 0, linkLineColor: Int = 0, floatingLinkLine: Bool = true, baseLinkHeight: Int = 5, stepLinkHeight: Int = 5, showRulerBar: Bool = true, showMileBar: Bool = true, showCountBar: Bool = true, avoidLabelOverlap: Bool = true, startLabelHeight: Int = 30, endLabelHeight: Int = 15, baseLabelHeight: Int = 15, stepLabelHeight: Int = 15, trainLabelColor: Int = 0, trainNameMarkStyle: Int = 0, showEndTrainName: Bool = true, hideStartLabelStarting: Bool = false, hideStartLabelNonStarting: Bool = false, hideEndLabelTerminal: Bool = false, hideEndLabelNonTerminal: Bool = false, hideEndLabelLink: Bool = false, bindings: DocumentBindingResult? = nil, selectedTrainID: Train.ID? = nil, scale: CGFloat = 1) -> Data? {
        guard let content = renderedContent(railways: railways, trains: trains, paths: paths, routings: routings, startHour: startHour, endHour: endHour, maxPassedStations: maxPassedStations, secondsPerPixel: secondsPerPixel, pixelsPerKilometer: pixelsPerKilometer, secondsPerPixelY: secondsPerPixelY, minuteMarkGapPixels: minuteMarkGapPixels, margins: margins, periodHours: periodHours, minutesPerVerticalLine: minutesPerVerticalLine, minutesPerVerticalSecond: minutesPerVerticalSecond, minutesPerVerticalBold: minutesPerVerticalBold, dashSecondLevelVerticalLines: dashSecondLevelVerticalLines, defaultGridWidth: defaultGridWidth, boldGridWidth: boldGridWidth, showLineInStation: showLineInStation, showFullTrainName: showFullTrainName, showTimeMark: showTimeMark, secondRoundOption: secondRoundOption, showStationLevel: showStationLevel, boldLineLevel: boldLineLevel, gridColorHex: gridColorHex, textColorHex: textColorHex, backgroundColorHex: backgroundColorHex, inverseColors: inverseColors, hiddenCategories: hiddenCategories, showLinkLines: showLinkLines, showNonLocalLinkLines: showNonLocalLinkLines, maxLinkLineDuration: maxLinkLineDuration, linkLineLabelType: linkLineLabelType, linkLineColor: linkLineColor, floatingLinkLine: floatingLinkLine, baseLinkHeight: baseLinkHeight, stepLinkHeight: stepLinkHeight, showRulerBar: showRulerBar, showMileBar: showMileBar, showCountBar: showCountBar, avoidLabelOverlap: avoidLabelOverlap, startLabelHeight: startLabelHeight, endLabelHeight: endLabelHeight, baseLabelHeight: baseLabelHeight, stepLabelHeight: stepLabelHeight, trainLabelColor: trainLabelColor, trainNameMarkStyle: trainNameMarkStyle, showEndTrainName: showEndTrainName, hideStartLabelStarting: hideStartLabelStarting, hideStartLabelNonStarting: hideStartLabelNonStarting, hideEndLabelTerminal: hideEndLabelTerminal, hideEndLabelNonTerminal: hideEndLabelNonTerminal, hideEndLabelLink: hideEndLabelLink, bindings: bindings, selectedTrainID:selectedTrainID, scale:scale) else { return nil }
        guard let image=content.cgImage else { return nil }
        return NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
    }

    static func png(railway: Railway, trains: [Train]) -> Data? {
        png(railways: [railway], trains: trains)
    }

static func pdf(railways: [Railway], trains: [Train], paths: [TrainPath] = [], routings: [TrainRouting] = [], startHour: Int = 0, endHour: Int = 24, maxPassedStations: Int = 3, secondsPerPixel: Double = 25, pixelsPerKilometer: Double = 4, secondsPerPixelY: Double = 12, minuteMarkGapPixels: Double = 200, margins: DiagramMargins = DiagramMargins(), periodHours: Int = 24, minutesPerVerticalLine: Double = 10, minutesPerVerticalSecond: Double = 30, minutesPerVerticalBold: Double = 60, dashSecondLevelVerticalLines: Bool = false, defaultGridWidth: Double = 1, boldGridWidth: Double = 2.5, showLineInStation: Bool = true, showFullTrainName: Bool = false, showTimeMark: Int = 1, secondRoundOption: Int = 0, showStationLevel: Int = 5, boldLineLevel: Int = 2, gridColorHex: String = "#AAAA7F", textColorHex: String = "#0000FF", backgroundColorHex: String = "#FFFFFF", inverseColors: Bool = false, hiddenCategories: Set<String> = [], showLinkLines: Int = 2, showNonLocalLinkLines: Bool = true, maxLinkLineDuration: Int = 0, linkLineLabelType: Int = 0, linkLineColor: Int = 0, floatingLinkLine: Bool = true, baseLinkHeight: Int = 5, stepLinkHeight: Int = 5, showRulerBar: Bool = true, showMileBar: Bool = true, showCountBar: Bool = true, avoidLabelOverlap: Bool = true, startLabelHeight: Int = 30, endLabelHeight: Int = 15, baseLabelHeight: Int = 15, stepLabelHeight: Int = 15, trainLabelColor: Int = 0, trainNameMarkStyle: Int = 0, showEndTrainName: Bool = true, hideStartLabelStarting: Bool = false, hideStartLabelNonStarting: Bool = false, hideEndLabelTerminal: Bool = false, hideEndLabelNonTerminal: Bool = false, hideEndLabelLink: Bool = false, bindings: DocumentBindingResult? = nil, selectedTrainID: Train.ID? = nil, scale: CGFloat = 1) -> Data? {
        guard let content = renderedContent(railways: railways, trains: trains, paths: paths, routings: routings, startHour: startHour, endHour: endHour, maxPassedStations: maxPassedStations, secondsPerPixel: secondsPerPixel, pixelsPerKilometer: pixelsPerKilometer, secondsPerPixelY: secondsPerPixelY, minuteMarkGapPixels: minuteMarkGapPixels, margins: margins, periodHours: periodHours, minutesPerVerticalLine: minutesPerVerticalLine, minutesPerVerticalSecond: minutesPerVerticalSecond, minutesPerVerticalBold: minutesPerVerticalBold, dashSecondLevelVerticalLines: dashSecondLevelVerticalLines, defaultGridWidth: defaultGridWidth, boldGridWidth: boldGridWidth, showLineInStation: showLineInStation, showFullTrainName: showFullTrainName, showTimeMark: showTimeMark, secondRoundOption: secondRoundOption, showStationLevel: showStationLevel, boldLineLevel: boldLineLevel, gridColorHex: gridColorHex, textColorHex: textColorHex, backgroundColorHex: backgroundColorHex, inverseColors: inverseColors, hiddenCategories: hiddenCategories, showLinkLines: showLinkLines, showNonLocalLinkLines: showNonLocalLinkLines, maxLinkLineDuration: maxLinkLineDuration, linkLineLabelType: linkLineLabelType, linkLineColor: linkLineColor, floatingLinkLine: floatingLinkLine, baseLinkHeight: baseLinkHeight, stepLinkHeight: stepLinkHeight, showRulerBar: showRulerBar, showMileBar: showMileBar, showCountBar: showCountBar, avoidLabelOverlap: avoidLabelOverlap, startLabelHeight: startLabelHeight, endLabelHeight: endLabelHeight, baseLabelHeight: baseLabelHeight, stepLabelHeight: stepLabelHeight, trainLabelColor: trainLabelColor, trainNameMarkStyle: trainNameMarkStyle, showEndTrainName: showEndTrainName, hideStartLabelStarting: hideStartLabelStarting, hideStartLabelNonStarting: hideStartLabelNonStarting, hideEndLabelTerminal: hideEndLabelTerminal, hideEndLabelNonTerminal: hideEndLabelNonTerminal, hideEndLabelLink: hideEndLabelLink, bindings: bindings, selectedTrainID:selectedTrainID, scale:scale) else { return nil }
        return vectorPDF(content:content)
    }

    static func pdf(railway: Railway, trains: [Train]) -> Data? {
        pdf(railways: [railway], trains: trains)
    }
}
