import SwiftUI
import AppKit

/// Stateless diagram engine.  It accepts only value-semantic domain data and
/// owns layout, Core Graphics drawing, route resolution and hit testing.
struct DiagramRenderer {
    var layoutMemo=DiagramLayoutMemo()
    private(set) var adaptiveTables=false
    var selectedRulers: [UUID:UUID] = [:]
    var studies: [UUID:SpeedRulerStudy] = [:]
    let presentationAxisX:CGFloat
    let presentationAxisY:CGFloat
    var displayTransform:DiagramViewTransform {.init(pageZoom:scale,axisX:presentationAxisX,axisY:presentationAxisY)}
    private static let defaultTypeLineWidths=QETRCTypeConfigCompatibility.resolve(fields:[:],config:[:],rules:[],categories:[]).styles.mapValues(\.lineWidth)
    enum VerticalGridLevel: Equatable { case thin, secondary, bold }
    struct VerticalGridLine: Equatable {
        let minute: Double
        let level: VerticalGridLevel
        let hourLabel: String?
        let minuteLabel: String?
    }
    struct RoutingLink: Equatable {
        let routingName: String
        let fromTrainID: Train.ID
        let toTrainID: Train.ID
        let label: String?
        let station: String
        let departure: Int
        let arrival: Int
        let fromPoint: CGPoint
        let toPoint: CGPoint
        var railwayID:UUID? = nil
        var stationIndex:Int = 0
        var direction:Int = 0
        var isPost:Bool = false
        var ownerTrainID:UUID { isPost ? fromTrainID : toTrainID }
    }
    struct SidebarIntervalRow: Equatable {
        let railwayID: UUID
        let startY, endY: CGFloat
        let railway: String
        let from: String
        let to: String
        let passenger: Int
        let freight: Int
        let rulerText: String
        let y: CGFloat
    }

    let bindings: DocumentBindingResult
    let railways: [Railway]
    let trains: [Train]
    let paths: [TrainPath]
    let routings: [TrainRouting]
    let routingTrains:[Train]
    let selectedTrainID: Train.ID?
    var additionalSelectedTrainIDs: Set<Train.ID> = []

    func isSelected(_ id: Train.ID) -> Bool {
        id == selectedTrainID || additionalSelectedTrainIDs.contains(id)
    }
    let scale: CGFloat
    let startHour: Int
    let endHour: Int
    /// qETRC DiagramOptions.max_passed_stations. A negative value disables
    /// automatic line binding altogether.
    let maxPassedStations: Int
    let secondsPerPixel: Double
    let pixelsPerKilometer: Double
    let secondsPerPixelY: Double
    let topMargin: CGFloat
    let bottomMargin: CGFloat
    /// qETRC MarginConfig.gap_between_railways default.
    private let gapBetweenRailways: CGFloat
    private(set) var leftMargin: CGFloat
    private(set) var rightMargin: CGFloat
    private(set) var margins: DiagramMargins
    let periodHours: Int
    let minutesPerVerticalLine: Double
    let minuteMarkGapPixels: Double
    let minutesPerVerticalSecond: Double
    let minutesPerVerticalBold: Double
    let dashSecondLevelVerticalLines: Bool
    let defaultGridWidth: Double
    let boldGridWidth: Double
    let validWidth: Int
    let showLineInStation: Bool
    let showFullTrainName: Bool
    let showTimeMark: Int
    let secondRoundOption: Int
    let showStationLevel: Int
    let boldLineLevel: Int
    let gridColorHex: String
    let textColorHex: String
    let backgroundColorHex: String
    let inverseColors: Bool
    let hiddenCategories: Set<String>
    let showLinkLines: Int
    let showNonLocalLinkLines: Bool
    let maxLinkLineDuration: Int
    let linkLineLabelType: Int
    let linkLineColor: Int
    let floatingLinkLine: Bool
    let baseLinkHeight: Int
    let stepLinkHeight: Int
    private(set) var showRulerBar: Bool
    let showMileBar: Bool
    let showCountBar: Bool
    let avoidLabelOverlap: Bool
    let startLabelHeight: Int
    let endLabelHeight: Int
    let baseLabelHeight: Int
    let stepLabelHeight: Int
    let trainLabelColor: Int
    /// qETRC `train_name_mark_style`: classic labels use dashed routing links;
    /// link-style name marks use solid routing links.
    let trainNameMarkStyle: Int
    let showEndTrainName: Bool
    let hideStartLabelStarting: Bool
    let hideStartLabelNonStarting: Bool
    let hideEndLabelTerminal: Bool
    let hideEndLabelNonTerminal: Bool
    let hideEndLabelLink: Bool
    let counterPassenger: [UUID:Bool]
    let typography: DiagramTypography
    let hideNonFirstSideHeader: Bool
    private(set) var presentationViewport: CGRect?
    let typeLineWidths:[String:Double]
init(railways: [Railway], trains: [Train], paths: [TrainPath], routings: [TrainRouting] = [], selectedTrainID: Train.ID?, scale: CGFloat, startHour: Int, endHour: Int, maxPassedStations: Int, secondsPerPixel: Double, pixelsPerKilometer: Double = 4, secondsPerPixelY: Double = 12, minuteMarkGapPixels: Double = 200, topMargin: CGFloat = 52, bottomMargin: CGFloat = 56, gapBetweenRailways: CGFloat = 150, leftMargin: CGFloat = 130, rightMargin: CGFloat = 60, margins: DiagramMargins = DiagramMargins(), periodHours: Int, minutesPerVerticalLine: Double = 10, minutesPerVerticalSecond: Double = 30, minutesPerVerticalBold: Double = 60, dashSecondLevelVerticalLines: Bool = false, defaultGridWidth: Double = 1, boldGridWidth: Double = 2.5, validWidth: Int = 3, showLineInStation: Bool = true, showFullTrainName: Bool = false, showTimeMark: Int = 1, secondRoundOption: Int = 0, showStationLevel: Int = 5, boldLineLevel: Int = 2, gridColorHex: String = "#AAAA7F", textColorHex: String = "#0000FF", backgroundColorHex: String = "#FFFFFF", inverseColors: Bool = false, hiddenCategories: Set<String> = [], showLinkLines: Int = 2, showNonLocalLinkLines: Bool = true, maxLinkLineDuration: Int = 0, linkLineLabelType: Int = 0, linkLineColor: Int = 0, floatingLinkLine: Bool = true, baseLinkHeight: Int = 5, stepLinkHeight: Int = 5, showRulerBar: Bool = true, showMileBar: Bool = true, showCountBar: Bool = true, avoidLabelOverlap: Bool = true, startLabelHeight: Int = 30, endLabelHeight: Int = 15, baseLabelHeight: Int = 15, stepLabelHeight: Int = 15, trainLabelColor: Int = 0, trainNameMarkStyle: Int = 0, showEndTrainName: Bool = true, hideStartLabelStarting: Bool = false, hideStartLabelNonStarting: Bool = false, hideEndLabelTerminal: Bool = false, hideEndLabelNonTerminal: Bool = false, hideEndLabelLink: Bool = false, bindings: DocumentBindingResult? = nil, typography: DiagramTypography = .init(), hideNonFirstSideHeader: Bool = true, presentationViewport: CGRect? = nil, counterPassenger:[UUID:Bool]? = nil, routingTrains:[Train]? = nil, typeLineWidths:[String:Double] = [:], ordinateAxisScale:CGFloat = 1,abscissaAxisScale:CGFloat = 1) {
        self.presentationAxisX=abscissaAxisScale;self.presentationAxisY=ordinateAxisScale
        self.typeLineWidths=Self.defaultTypeLineWidths.merging(typeLineWidths,uniquingKeysWith:{ _,explicit in explicit })
        self.counterPassenger=counterPassenger ?? DiagramCounterProjection.passengers(trains:trains,rules:QETRCTypeConfigCompatibility.builtinRules)
        self.typography=typography
        self.hideNonFirstSideHeader=hideNonFirstSideHeader;self.presentationViewport=presentationViewport
        self.bindings = bindings ?? TrainRailwayBinding.bind(document: DiagramDocument(title: "", railways: railways, pages: [], trains: trains, options: .init(maxPassedStations: maxPassedStations, periodHours: periodHours), paths: paths))
        self.railways = railways; self.trains = trains; self.paths = paths
        self.routings = routings;self.routingTrains=routingTrains ?? trains
        self.selectedTrainID = selectedTrainID; self.scale = scale
        self.startHour = startHour; self.endHour = endHour
        self.maxPassedStations = maxPassedStations; self.secondsPerPixel = secondsPerPixel; self.pixelsPerKilometer = pixelsPerKilometer; self.secondsPerPixelY = max(secondsPerPixelY, 0.1)/Double(ordinateAxisScale); self.topMargin = max(topMargin, 0); self.bottomMargin = max(bottomMargin, 0); self.gapBetweenRailways = max(gapBetweenRailways, 0); self.leftMargin = leftMargin; self.rightMargin = rightMargin; self.margins = margins; self.periodHours = periodHours
        self.minutesPerVerticalLine = minutesPerVerticalLine
        self.minuteMarkGapPixels = minuteMarkGapPixels
        self.minutesPerVerticalSecond = minutesPerVerticalSecond
        self.minutesPerVerticalBold = minutesPerVerticalBold
        self.dashSecondLevelVerticalLines = dashSecondLevelVerticalLines
        // A zero-width Qt pen is a cosmetic one-pixel pen; preserve that
        // value for Core Graphics instead of silently thickening the grid.
        self.defaultGridWidth = max(defaultGridWidth, 0)
        self.boldGridWidth = max(boldGridWidth, 0)
        self.validWidth = min(max(validWidth, 1), 64)
        self.showLineInStation = showLineInStation
        self.showFullTrainName = showFullTrainName
        self.showTimeMark = min(max(showTimeMark, 0), 2)
        self.secondRoundOption = min(max(secondRoundOption, 0), 1)
        self.showStationLevel = min(max(showStationLevel, 1), 9)
        self.boldLineLevel = min(max(boldLineLevel, 1), 9)
        self.gridColorHex = gridColorHex; self.textColorHex = textColorHex; self.backgroundColorHex = backgroundColorHex; self.inverseColors = inverseColors
        self.hiddenCategories = hiddenCategories
        self.showLinkLines = min(max(showLinkLines, 0), 2)
        self.showNonLocalLinkLines = showNonLocalLinkLines
        self.maxLinkLineDuration = max(0, maxLinkLineDuration)
        self.linkLineLabelType = min(max(linkLineLabelType, 0), 2)
        self.linkLineColor = min(max(linkLineColor, 0), 1)
        self.floatingLinkLine = floatingLinkLine
        self.baseLinkHeight = max(0, baseLinkHeight)
        self.stepLinkHeight = max(0, stepLinkHeight)
        self.showRulerBar = showRulerBar
        self.showMileBar = showMileBar
        self.showCountBar = showCountBar
        self.avoidLabelOverlap = avoidLabelOverlap
        self.startLabelHeight = max(0, startLabelHeight)
        self.endLabelHeight = max(0, endLabelHeight)
        self.baseLabelHeight = max(0, baseLabelHeight)
        self.stepLabelHeight = max(0, stepLabelHeight)
        self.trainLabelColor = min(max(trainLabelColor, 0), 1)
        self.trainNameMarkStyle = min(max(trainNameMarkStyle, 0), 1)
        self.showEndTrainName = showEndTrainName
        self.hideStartLabelStarting = hideStartLabelStarting
        self.hideStartLabelNonStarting = hideStartLabelNonStarting
        self.hideEndLabelTerminal = hideEndLabelTerminal
        self.hideEndLabelNonTerminal = hideEndLabelNonTerminal
        self.hideEndLabelLink = hideEndLabelLink
    }

    func withViewport(_ viewport:CGRect?) -> Self {
        var copy=self;copy.presentationViewport=viewport;return copy
    }
    func withAdaptiveTables() -> Self {
        guard !adaptiveTables else { return self }
        var copy = self
        copy.adaptiveTables = true
        copy.layoutMemo = layoutMemo.value("adaptive-geometry") { DiagramLayoutMemo() }
        copy.showRulerBar = showRulerBar && !copy.sidebarRulers.isEmpty
        copy.margins = copy.adaptiveMargins()
        let old=margins
        let labelDelta=copy.margins.labelWidth-old.labelWidth
        copy.leftMargin += CGFloat(labelDelta+(showRulerBar ? copy.margins.rulerLabelWidth-old.rulerLabelWidth : 0)+(showMileBar ? copy.margins.mileLabelWidth-old.mileLabelWidth : 0))
        copy.rightMargin += CGFloat(labelDelta+(showCountBar ? copy.margins.countLabelWidth-old.countLabelWidth : 0))
        // Some files specify wide labels but omit the total side margins.
        // Reserve the actual column widths and a short station leader.
        let table = copy.margins
        let leftColumns = table.leftWhite + table.labelWidth
            + (copy.showRulerBar ? table.rulerLabelWidth : 0)
            + (showMileBar ? table.mileLabelWidth : 0)
        let rightColumns = table.rightWhite + table.labelWidth + (showCountBar ? table.countLabelWidth : 0)
        copy.leftMargin = max(copy.leftMargin, CGFloat(leftColumns) + 12)
        copy.rightMargin = max(copy.rightMargin, CGFloat(rightColumns) + 5 + 12)
        copy.margins.left += Int(copy.leftMargin - leftMargin)
        copy.margins.right += Int(copy.rightMargin - rightMargin)
        return copy
    }

    private func adaptiveMargins() -> DiagramMargins {
        layoutMemo.value("adaptive-margins") {
            var expanded = margins
            let font=DiagramAuxiliaryColumns.numericFont(typography.station)
            let rows=[1,-1].flatMap { sidebarIntervalRows(direction:$0,qtCounter:true) }
            let stations=railways.flatMap(\.stations)
            expanded.labelWidth=Int(DiagramAuxiliaryColumns.width(header:"车站",values:stations.map(\.name),font:typography.station,minimum:CGFloat(margins.labelWidth)))
            if showRulerBar {
                let width=DiagramAuxiliaryColumns.width(header:"下行",values:rows.map(\.rulerText),font:font,minimum:CGFloat(margins.rulerLabelWidth)/2)
                let title=sidebarRulers.values.map { DiagramTypography.measure($0.title,font:typography.station).width }.max() ?? 0
                expanded.rulerLabelWidth=Int(ceil(max(2*width,title+12)))
            } else {
                expanded.rulerLabelWidth=0
            }
            let numbers=stations.map { $0.diagramMileageText }
            let width=DiagramAuxiliaryColumns.width(header:"里程",values:numbers,font:font,minimum:CGFloat(margins.mileLabelWidth))
            expanded.mileLabelWidth=Int(width)
            // Whole-document count supplies a stable upper bound even when the
            // window's temporary filter shows a smaller subset.
            let countValues=rows.map {"\($0.passenger)/\($0.freight)"}+["\(routingTrains.count)/\(routingTrains.count)"]
            expanded.countLabelWidth=Int(2*DiagramAuxiliaryColumns.width(header:"下行",values:countValues,font:font,minimum:CGFloat(margins.countLabelWidth)/2))
            return expanded
        }
    }

    func resolvedColorHex(_ hex: String) -> String {
        guard inverseColors else { return hex }
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let number = Int(value, radix: 16) else { return hex }
        return String(format: "#%06X", 0xFFFFFF - number)
    }

    /// qETRC's inverse_color applies to every configured pen, including a
    /// train's per-line UI color, not only the page grid/text palette.
    func displayedColor(for train: Train) -> Color {
        Color(hex: resolvedColorHex(train.colorHex ?? train.color.hexString)) ?? train.color
    }

    private var minuteWidth: CGFloat { CGFloat(60 / (secondsPerPixel.isFinite && secondsPerPixel > 0 ? secondsPerPixel : 1)) }

    /// Qt's mileage-mode vertical distance.  Multi-railway placement can
    /// compose this pure primitive with page margins without leaking geometry
    /// into SwiftUI views.
    static func verticalDistance(kilometers: Double, pixelsPerKilometer: Double) -> CGFloat {
        CGFloat(abs(kilometers) * pixelsPerKilometer)
    }

    /// Invalid document periods keep a neutral grid; no train clock is drawn or
    /// calculated using this grid-only fallback.
    private var gridPeriodHours: Int { TrainTimeCalculations.periodSeconds(periodHours) == nil ? 24 : periodHours }
    private var effectiveEndHour: Int {
        guard endHour <= startHour else { return endHour }
        let (value,overflow)=endHour.addingReportingOverflow(gridPeriodHours)
        return overflow ? startHour : value
    }
    private var periodMinutes: Int { gridPeriodHours * 60 }
    var chartWidth: CGFloat { leftMargin + CGFloat(max(Double(effectiveEndHour) - Double(startHour), 1) * 60) * minuteWidth + rightMargin }
    var chartHeight: CGFloat { ordinateLayout.bottom + bottomMargin }

    /// Qt paints time-grid segments only inside each railway's vertical
    /// extent, leaving the inter-railway gap blank.
    var gridYRanges: [ClosedRange<CGFloat>] {
        railways.compactMap { railway in
            railway.stations.isEmpty ? nil : railwayYRange(for: railway)
        }
    }

    func railwayYRange(for railway: Railway) -> ClosedRange<CGFloat>? {
        ordinateLayout.ranges[railway.id]
    }

    private var allStations: [(railway: Railway, station: Station)] {
        railways.flatMap { railway in railway.stations.map { (railway, $0) } }
    }

    func isStationDisplayed(_ station: Station) -> Bool {
        station.visible != false && (station.level ?? 4) <= showStationLevel
    }

    /// qETRC keeps station visibility and station-grid emphasis as separate
    /// page settings.  This is intentionally pure so rendering and tests use
    /// exactly the same level threshold.
    func isStationLineBold(_ station: Station) -> Bool {
        (station.level ?? 4) <= boldLineLevel
    }

    /// The station rows which may be painted as grid/label rows. Keeping this
    /// selection separate from `allStations` preserves underlying train-path
    /// geometry while making qETRC's display-level setting observable and
    /// testable at the renderer boundary.
    func displayedStationNames() -> [String] {
        allStations.compactMap { isStationDisplayed($0.station) ? $0.station.name : nil }
    }

    private func stationKey(_ railway: UUID, _ station: String) -> String { "\(railway)\u{1F}\(station)" }
    var stationCoordinates: [UUID: [CGFloat?]] { ordinateLayout.coordinates }
    private struct OrdinateLayout {
        var coordinates: [UUID: [CGFloat?]] = [:]
        var ranges: [UUID: ClosedRange<CGFloat>] = [:]
        var bottom: CGFloat = 0
    }

    private var ordinateLayout: OrdinateLayout {
        layoutMemo.value("ordinate") { buildOrdinateLayout() }
    }

    private func buildOrdinateLayout() -> OrdinateLayout {
        var result = OrdinateLayout()
        var base = topMargin
        for railway in railways {
            let layout = DiagramOrdinateGeometry.layout(on: railway)
            let factor = layout.usesRuler ? 1 / CGFloat(secondsPerPixelY) : CGFloat(pixelsPerKilometer)
            let offsets = layout.coefficients.map { $0.map { CGFloat($0) * factor } }
            var minimum: CGFloat = 0
            var maximum: CGFloat = 0
            for case let offset? in offsets where offset.isFinite {
                minimum = min(minimum, offset)
                maximum = max(maximum, offset)
            }
            // Station order can change independently of the kilometre or ruler
            // coordinates. Preserve distances and include every drawable row.
            let origin = base - minimum
            let bottom = origin + maximum
            result.coordinates[railway.id] = offsets.map { $0.map { origin + $0 } }
            if base.isFinite && bottom.isFinite {
                result.ranges[railway.id] = base...bottom
            }
            // Reserve room below very dense lines for displaced sidebar
            // labels, without changing any plotted interval or mileage.
            let tableBottom = adaptiveTables ? base + minimumTableSpan(railway) : bottom
            base = max(bottom,tableBottom) + gapBetweenRailways
        }
        result.bottom = railways.isEmpty ? topMargin - gapBetweenRailways : base - gapBetweenRailways
        return result
    }
    private var stationY: [String: CGFloat] {
        let coordinates = stationCoordinates
        var result: [String:CGFloat] = [:]
        for railway in railways {
            for (index,station) in railway.stations.enumerated() {
                if let y = coordinates[railway.id]?[index] { result[stationKey(railway.id,station.name)] = y }
            }
        }
        return result
    }
    private func x(_ minute: Int) -> CGFloat { x(Double(minute)) }
    private func x(_ minute: Int, second: Int) -> CGFloat { x(Double(minute) + Double(min(max(second,0),59)) / 60) }
    func timePosition(minute: Int, second: Int = 0) -> CGFloat { x(minute, second: second) }

    /// Qt TrainItem.startTime is the page start, not the run's first departure.
    /// Retained arguments preserve source compatibility for existing callers.
    func lineTimePosition(minute: Int, second: Int = 0,
                          relativeTo startMinute: Int, startSecond: Int = 0) -> CGFloat {
        timePosition(minute: minute, second: second)
    }

    func minuteMark(minute: Int, second: Int) -> String {
        String((minute + (secondRoundOption == 0 && second >= 30 ? 1 : 0)) % 10)
    }

    private func x(_ minute: Double) -> CGFloat {
        var seconds = minute * 60 - Double(startHour) * 3600
        if seconds < 0 { seconds += Double(gridPeriodHours) * 3600 }
        return leftMargin + CGFloat(seconds / (secondsPerPixel.isFinite && secondsPerPixel > 0 ? secondsPerPixel : 1))
    }

    /// Qt's Config uses a primary spacing plus secondary and bold multiples.
    /// This immutable layout result is shared by drawing and regression tests.
    func verticalGridLines() -> [VerticalGridLine] {
        // DiagramWidget::setVLines truncates the primary gap to an integer,
        // then restarts its minute marks at each hour boundary.
        guard layoutParameterIssue == nil else { return [] }
        let gap = max(1, Int(minutesPerVerticalLine))
        let linesPerHour = 60 / gap
        let gapPixels = Double(gap * 60) / max(secondsPerPixel, 1)
        let markInterval = max(Int(Double(Int(minuteMarkGapPixels)) / gapPixels), 1)
        let centerIndex = linesPerHour / 2
        let secondFactor = max(1, Int((minutesPerVerticalSecond / Double(gap)).rounded(.awayFromZero)))
        let boldFactor = max(1, Int((minutesPerVerticalBold / Double(gap)).rounded(.awayFromZero)))
        var result: [VerticalGridLine] = []
        for hour in startHour...effectiveEndHour {
            let hourMinute = Double(hour) * 60
            result.append(.init(minute: hourMinute, level: .bold,
                                hourLabel: String(hour % gridPeriodHours),
                                minuteLabel: nil))
            guard hour < effectiveEndHour, linesPerHour > 1 else { continue }
            for index in 1..<linesPerHour {
                let level: VerticalGridLevel = index % boldFactor == 0 ? .bold
                    : (index % secondFactor == 0 ? .secondary : .thin)
                result.append(.init(minute: hourMinute + Double(index * gap),
                                    level: level, hourLabel: nil,
                                    minuteLabel: index % markInterval == centerIndex % markInterval
                                        ? String(index * gap) : nil))
            }
        }
        return result
    }

    func isDashedVerticalGridLine(_ line: VerticalGridLine) -> Bool {
        switch line.level {
        case .bold: false
        case .secondary: dashSecondLevelVerticalLines
        case .thin: !dashSecondLevelVerticalLines
        }
    }

    /// Pure rendering policy seam shared by Canvas and export rendering.
    /// Keeping width selection outside SwiftUI makes Qt page-config behavior
    /// directly regression-testable without relying on PNG compression bytes.
    func gridLineWidth(for line: VerticalGridLine) -> CGFloat {
        line.level == .bold ? CGFloat(boldGridWidth) : CGFloat(defaultGridWidth)
    }

    func draw(in context: GraphicsContext) {
        context.withCGContext { cg in
            cg.saveGState();defer { cg.restoreGState() }
            cg.scaleBy(x:scale,y:scale)
            DiagramCGPainter(renderer:self,target:.raster).draw(in:cg)
        }
    }

    func scenePoint(fromView point:CGPoint) -> CGPoint? {
        guard scale.isFinite,scale > 0 else { return nil }
        return .init(x:point.x/scale,y:point.y/scale)
    }
    func viewPoint(fromScene point:CGPoint) -> CGPoint { .init(x:point.x*scale,y:point.y*scale) }


    /// qETRC connects consecutive non-virtual entries only when the previous
    /// terminal and following origin share a station.  This immutable layout
    /// result is used by Canvas and tests; gesture code stays out of it.
    func routingLinks(ignorePresentation:Bool = false,ignoreDuration:Bool = false) -> [RoutingLink] {
        guard ignorePresentation || showLinkLines > 0 else { return [] }
        let byNumber=Dictionary(routingTrains.map { ($0.number,$0) },uniquingKeysWith:{ first,_ in first })
        let displayed=Set(trains.filter(isTrainDisplayed).map(\.id))
        var result:[RoutingLink]=[]
        for routing in routings {
            for (previousEntry,followingEntry) in zip(routing.entries,routing.entries.dropFirst()) {
                guard !previousEntry.virtual,!followingEntry.virtual,
                      let previous=byNumber[previousEntry.trainNumber],let following=byNumber[followingEntry.trainNumber],
                      let last=previous.stops.last,let first=following.stops.first,
                      Self.endpoint(previous.destination,contains:last.station),
                      last.station == first.station,
                      let from=last.departureTime.clock,let to=first.arrivalTime.clock,
                      let duration=from.forwardWithinPeriod(to:to,periodHours:periodHours)?.seconds else { continue }
                guard ignoreDuration || maxLinkLineDuration == 0 || Double(duration)<=Double(maxLinkLineDuration)*60 else { continue }
                func locations(_ train:Train,_ index:Int) -> [(BoundTrainRun,CGFloat)] {
                    (bindings.trains[train.id]?.runs ?? []).compactMap { run in
                        guard let point=run.stops.first(where:{ $0.timetableIndex == index }),
                              let rail=railways.first(where:{ $0.id == run.railwayID }),rail.stations.indices.contains(point.stationIndex),
                              let y=stationCoordinates[rail.id]?[point.stationIndex] else { return nil }
                        return (run,y)
                    }
                }
                let previousLocations=locations(previous,previous.stops.count-1)
                let followingLocations=Self.endpoint(following.origin,contains:first.station) ? locations(following,0) : []
                func append(run:BoundTrainRun,y:CGFloat,post:Bool) {
                    let owner=post ? previous : following
                    guard ignorePresentation || (displayed.contains(owner.id) && (showLinkLines == 2 || owner.id == selectedTrainID)) else { return }
                    let alias=run.direction == 1 ? following.upNumber : following.downNumber
                    let name=post || showFullTrainName || alias.isEmpty ? following.number : alias
                    let label:String?=switch linkLineLabelType { case 1:name;case 2:routing.name;default:nil }
                    var link=RoutingLink(routingName:routing.name,fromTrainID:previous.id,toTrainID:following.id,label:label,
                        station:last.station,departure:last.departure,arrival:first.arrival,
                        fromPoint:.init(x:x(last.departure,second:last.departureSecond),y:y),
                        toPoint:.init(x:x(first.arrival,second:first.arrivalSecond),y:y))
                    link.railwayID=run.railwayID;link.stationIndex=(post ? run.stops.last : run.stops.first)?.stationIndex ?? 0;link.direction=run.direction;link.isPost=post
                    if !result.contains(link) { result.append(link) }
                }
                for (run,y) in followingLocations {
                    if showNonLocalLinkLines || previousLocations.contains(where:{ $0.0.railwayID == run.railwayID }) { append(run:run,y:y,post:false) }
                }
                if showNonLocalLinkLines {
                    for (run,y) in previousLocations where !followingLocations.contains(where:{ $0.0.railwayID == run.railwayID }) {
                        append(run:run,y:y,post:true)
                    }
                }
            }
        }
        let order=Dictionary(routingTrains.enumerated().map { ($0.element.id,$0.offset) },uniquingKeysWith:{ first,_ in first })
        return result.sorted { (order[$0.ownerTrainID] ?? Int.max) < (order[$1.ownerTrainID] ?? Int.max) }
    }

    /// Greedy interval layering mirrors qETRC's link-occupation manager: only
    /// connectors on the same painted station row that overlap in time need a
    /// distinct vertical lane.  It is deliberately geometry-only so exports
    /// and the live canvas make the same placement decision.
    func routingLinkHeights() -> [Int: CGFloat] { annotations(in:makeScene()).linkHeights }

    /// In qETRC's link-style name-mark mode, a visible routing connector
    /// replaces the adjacent endpoint label.  The decision is based on the
    /// same filtered links that are actually rendered (duration, locality,
    /// visibility and category filters included).
    private func linkedEndpointTrainIDs(on railwayID:UUID?) -> (starts:Set<Train.ID>,ends:Set<Train.ID>) {
        guard trainNameMarkStyle == 1 else { return ([],[]) }
        return routingLinks(ignorePresentation:true,ignoreDuration:showLinkLines != 2).reduce(into:(starts:Set<Train.ID>(),ends:Set<Train.ID>())) { result,link in
            guard link.railwayID == railwayID else { return }
            if link.isPost { result.ends.insert(link.fromTrainID) } else { result.starts.insert(link.toTrainID) }
        }
    }

    func nearestTrain(to viewPoint: CGPoint) -> Train.ID? {
        guard let point=scenePoint(fromView:viewPoint) else { return nil }
        let scene = makeScene()
        guard scene.diagnostics.isEmpty else { return nil }
        guard !decorations().contains(where: { $0.kind == .rectangle && $0.width < 0 && $0.frame.contains(point) }) else { return nil }
        let annotations=annotations(in:scene)
        let connections=connectionGeometry(in:scene,annotations:annotations)
        // QGraphicsScene::itemAt uses descending item z/insertion order, not
        // the smallest distance among every overlapping train's hit shape.
        let candidates=hitCandidates(in:CGRect(x:point.x,y:point.y,width:0.001,height:0.001))
        let labelsByTrain=Dictionary(grouping:annotations.labels,by:\.trainID)
        let connectionsByTrain=Dictionary(grouping:connections,by:\.trainID)
        for train in trainPaintOrder.reversed() where candidates.contains(train.id) {
            if train.id == selectedTrainID {
                let radius=2+max(effectiveLineWidth(for:train),0)/2
                if (scene.pointsByTrain[train.id] ?? []).contains(where:{ abs($0.position.x-point.x)<=radius && abs($0.position.y-point.y)<=radius }) { return train.id }
            }
            for label in (labelsByTrain[train.id] ?? []).reversed() {
                if label.frame.contains(point) { return train.id }
                if label.leaders.contains(where:{ leader in zip(leader,leader.dropFirst()).contains { distance(point,$0.0,$0.1)<=0.5 } }) { return train.id }
            }
            if (connectionsByTrain[train.id] ?? []).contains(where:{ $0.containsNativeCosmeticPoint(point) }) { return train.id }
            // QGraphicsPathItem::shape retains the path hit shape even for
            // NoPen; valid_width also installs a separate transparent solid
            // expandItem. Invisible ink is not the same as train.isShow=false.
            let penWidth=effectiveLineWidth(for:train)
            if penWidth == 0 && !isSelected(train.id) {
                let paths=(scene.strokesByTrain[train.id] ?? []).map { [$0.from,$0.to] }
                if DiagramConnectionGeometry(trainID:train.id,polylines:paths).containsNativeCosmeticPoint(point) { return train.id }
                continue
            }
            let actualWidth=penWidth+(isSelected(train.id) ? 1 : 0)
            let expanded=validWidth > 1 ? penWidth.rounded()*CGFloat(validWidth) : actualWidth
            let tolerance=max(expanded,actualWidth)/2
            if (scene.strokesByTrain[train.id] ?? []).contains(where:{ distance(point,$0.from,$0.to)<=tolerance }) { return train.id }
        }
        return nil
    }

    var trainPaintOrder:[Train] {
        let shown=trains.filter(isTrainDisplayed)
        return shown.filter { !isSelected($0.id) } + shown.filter { additionalSelectedTrainIDs.contains($0.id) }
            + shown.filter { $0.id == selectedTrainID }
    }

    /// Qt Train::fromJson resolves a UI width whose integer pen.width()==0
    /// against the type pen. An explicitly zero *type* pen remains cosmetic.
    /// This is a read-only projection; neither value is written back here.
    func effectiveLineWidth(for train:Train) -> CGFloat {
        if train.lineWidth.rounded() != 0 { return CGFloat(train.lineWidth) }
        return CGFloat(typeLineWidths[train.category] ?? typeLineWidths["default"] ?? typeLineWidths["其他_"] ?? 1)
    }

    func nearestScenePoint(to viewPoint: CGPoint) -> DiagramScene.Point? {
        guard let point=scenePoint(fromView:viewPoint) else { return nil }
        guard let selectedTrainID,nearestTrain(to:viewPoint) == selectedTrainID,
              let train=trains.first(where:{ $0.id == selectedTrainID && isTrainDisplayed($0) }) else { return nil }
        let radius=2+max(effectiveLineWidth(for:train),0)/2
        for candidate in makeScene().points.reversed() where candidate.trainID == selectedTrainID {
            if abs(point.x-candidate.position.x)<=radius && abs(point.y-candidate.position.y)<=radius { return candidate }
        }
        return nil
    }

    func nearestStop(to point: CGPoint) -> (id: Train.ID, index: Int)? {
        // Legacy geometry query retained for analysis/tests. Canvas drag uses
        // nearestScenePoint instead, which requires an actually visible handle.
        guard let location=scenePoint(fromView:point),let candidate=makeScene().points.min(by:{
            hypot($0.position.x-location.x,$0.position.y-location.y)<hypot($1.position.x-location.x,$1.position.y-location.y)
        }),hypot(candidate.position.x-location.x,candidate.position.y-location.y)<CGFloat(validWidth) else { return nil }
        return (candidate.trainID,candidate.index)
    }

    private var layoutParameterIssue: String? {
        let values=[secondsPerPixel,pixelsPerKilometer,secondsPerPixelY,Double(scale),minutesPerVerticalLine,minutesPerVerticalSecond,minutesPerVerticalBold,minuteMarkGapPixels,defaultGridWidth,boldGridWidth]
        guard margins.json.values.allSatisfy({ $0 >= 0 && $0 < 1_000_000 }),
              Set(railways.map(\.id)).count == railways.count,
              values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 1_000_000 }),
              secondsPerPixel > 0,scale > 0,secondsPerPixelY > 0,
              Double(periodHours)*3600/secondsPerPixel <= Double(Int32.max),
              startHour >= 0,endHour >= 0,Double(startHour) < Double(periodHours),
              Double(endHour) <= Double(startHour)+Double(periodHours),
              max(Double(effectiveEndHour)-Double(startHour),1)*max(60/max(minutesPerVerticalLine,1),1) <= 50_000,
              TrainTimeCalculations.periodSeconds(periodHours) != nil,
              typeLineWidths.values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 1_000_000 }),
              trains.allSatisfy({ $0.lineWidth.isFinite && abs($0.lineWidth) < 1_000_000 }) else {
            return "无法绘制：页面比例、时间范围或线宽无效"
        }
        return nil
    }

    func makeScene() -> DiagramScene { layoutMemo.value("scene") { buildScene() } }

    private func buildScene() -> DiagramScene {
        if let issue=layoutParameterIssue {
            return .init(size:.init(width:600,height:200),plotRange:0...0,strokes:[],points:[],boundaries:[],diagnostics:[issue])
        }
        let right = chartWidth-rightMargin
        guard scale.isFinite, scale > 0, secondsPerPixel.isFinite, secondsPerPixel > 0,
              chartWidth.isFinite, chartHeight.isFinite, right >= leftMargin,
              chartWidth <= 32_768,chartHeight <= 32_768,chartHeight >= 0,
              stationCoordinates.values.flatMap({ $0 }).allSatisfy({ $0?.isFinite != false }),
              TrainTimeCalculations.periodSeconds(periodHours) != nil else {
            return .init(size: .zero, plotRange: 0...0, strokes: [], points: [], boundaries: [], diagnostics: ["无法绘制：页面几何或周期无效"])
        }
        let periodWidth = CGFloat(Double(periodHours)*3600/secondsPerPixel)
        var strokes: [DiagramScene.Stroke] = [], points: [DiagramScene.Point] = [], boundaries: [DiagramScene.Boundary] = []
        for train in trains where isTrainDisplayed(train) {
            for (runIndex,run) in (binding(for: train)?.runs ?? []).enumerated() {
                let rows = resolvedRows(for: train, run: run)
                func point(_ row: (index: Int, stop: TimetableStop, y: CGFloat), _ arrival: Bool) -> CGPoint {
                    .init(x: arrival ? x(row.stop.arrival,second:row.stop.arrivalSecond) : x(row.stop.departure,second:row.stop.departureSecond), y: row.y)
                }
                func leg(_ a: CGPoint,_ b: CGPoint,_ from: Int,_ to: Int,_ kind: DiagramScene.Stroke.Kind) {
                    for (p,q) in DiagramScene.clippedLeg(from:a,to:b,left:leftMargin,width:right-leftMargin,periodWidth:periodWidth) {
                        strokes.append(.init(trainID:train.id,runIndex:runIndex,fromIndex:from,toIndex:to,kind:kind,from:p,to:q))
                        for boundary in [p,q] where (boundary.x == leftMargin || boundary.x == right) && boundary != a && boundary != b {
                            let value = DiagramScene.Boundary(trainID:train.id,runIndex:runIndex,isLeft:boundary.x == leftMargin,position:boundary)
                            if !boundaries.contains(value) { boundaries.append(value) }
                        }
                    }
                }
                for (position,row) in rows.enumerated() {
                    let a = point(row,true), d = point(row,false)
                    if position > 0 { let previous=rows[position-1];leg(point(previous,false),a,previous.index,row.index,.running) }
                    if showLineInStation, row.stop.arrivalTime != row.stop.departureTime { leg(a,d,row.index,row.index,.dwell) }
                    let stopped = row.stop.arrivalTime.seconds != row.stop.departureTime.seconds
                    for (p,kind) in stopped ? [(a,DiagramScene.Point.Kind.arrival),(d,.departure)] : [(d,.pass)] {
                        if p.x >= leftMargin && p.x <= right && p.y.isFinite {
                            points.append(.init(trainID:train.id,runIndex:runIndex,index:row.index,kind:kind,position:p))
                        }
                    }
                }
            }
        }
        return .init(size:.init(width:chartWidth,height:chartHeight),plotRange:leftMargin...right,
                     strokes:strokes,points:points,boundaries:boundaries,diagnostics:[])
    }

    func resolvedRows(for train: Train, run: BoundTrainRun) -> [(index:Int,stop:TimetableStop,y:CGFloat)] {
        guard hasDrawableTimes(train), let railway = railways.first(where: { $0.id == run.railwayID }) else { return [] }
        let coordinates=stationCoordinates[railway.id] ?? []
        return run.stops.compactMap { point in
            guard train.stops.indices.contains(point.timetableIndex), railway.stations.indices.contains(point.stationIndex),
                  point.stationIndex < coordinates.count,let y=coordinates[point.stationIndex],y.isFinite else { return nil }
            return (point.timetableIndex,train.stops[point.timetableIndex],y)
        }
    }

    /// Existing S4 all-binding analysis projection remains the default.
    /// The scene's explicit qtCounter policy additionally mirrors frozen Qt's
    /// automatic-adapter scope and Train::getIsPassenger source quirk.
    func intervalBarRows(direction: Int = 1, qtCounter:Bool = false) -> [(railwayID: UUID, railway: String, from: String, to: String, passenger: Int, freight: Int, rulerSeconds: Int?)] {
        layoutMemo.value("interval-\(direction)-\(qtCounter)") { buildIntervalBarRows(direction:direction,qtCounter:qtCounter) }
    }
    private func buildIntervalBarRows(direction: Int, qtCounter:Bool) -> [(railwayID: UUID, railway: String, from: String, to: String, passenger: Int, freight: Int, rulerSeconds: Int?)] {
        railways.flatMap { railway in
            var counts: [String: (passenger: Int, freight: Int)] = [:]
            for train in trains {
                for run in bindings.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                    for interval in DiagramAnalysis.traversedIntervals(on: railway, run: run) {
                        let key = "\(interval.from)\u{1F}\(interval.to)"
                        var count = counts[key] ?? (0, 0)
                        if train.prefixPassenger == false || train.passenger == 0 { count.freight += 1 } else { count.passenger += 1 }
                        counts[key] = count
                    }
                }
            }
            if qtCounter {
                // PathAdapter::bind installs its segment adapters into
                // Train::adapters too. Count every unified bound run once;
                // explicit paths must not disappear from native side totals.
                counts.removeAll()
                for (trainID,binding) in bindings.trains {
                    for run in binding.runs where run.railwayID == railway.id {
                        for interval in DiagramAnalysis.traversedIntervals(on:railway,run:run) {
                            let key="\(interval.from)\u{1F}\(interval.to)"
                            var count=counts[key] ?? (0,0)
                            if counterPassenger[trainID] == true { count.0+=1 } else { count.1+=1 }
                            counts[key]=count
                        }
                    }
                }
            }
            let display = adaptiveTables && qtCounter ? sidebarRulers[railway.id] : nil
            return RailwayLeg.chain(railway.stations, down: direction >= 0).map { leg in
                let from = railway.stations[leg.from], to = railway.stations[leg.to]
                let count = counts["\(from.name)\u{1F}\(to.name)"] ?? (0, 0)
                if adaptiveTables && qtCounter {
                    return (railway.id, railway.name, from.name, to.name, count.passenger, count.freight, display?.seconds[leg])
                }
                let ruler = railway.ordinateRulerName.flatMap { name in railway.rulers.first(where: { $0.name == name }) }
                let direct = ruler?.intervals.first(where: { $0.from == from.name && $0.to == to.name })?.runtime
                let inverse = direction < 0 && ruler?.different == false
                    ? ruler?.intervals.first(where: { $0.from == to.name && $0.to == from.name })?.runtime
                    : nil
                let rulerSeconds = direct ?? inverse
                return (railway.id, railway.name, from.name, to.name, count.passenger, count.freight, rulerSeconds)
            }
        }
    }

    /// Qt accumulates ruler/mileage values and takes the maximum interval
    /// count until the next visible station boundary. A hidden final station
    /// still closes the last row.
    func sidebarIntervalRows(direction: Int, qtCounter:Bool = false) -> [SidebarIntervalRow] {
        layoutMemo.value("sidebar-\(direction)-\(qtCounter)") { buildSidebarIntervalRows(direction:direction,qtCounter:qtCounter) }
    }
    private func buildSidebarIntervalRows(direction: Int, qtCounter:Bool) -> [SidebarIntervalRow] {
        let allRows = intervalBarRows(direction: direction,qtCounter:qtCounter)
        var result: [SidebarIntervalRow] = []
        for railway in railways {
            let rows = allRows.filter { $0.railwayID == railway.id }
            guard let first = rows.first else { continue }
            let native = qtCounter && adaptiveTables
            let labels = native ? stationLabels(railway) : [:]
            let legs = RailwayLeg.chain(railway.stations, down: direction >= 0)
            let coordinates = stationCoordinates[railway.id] ?? []
            var startIndex = legs[0].from
            let useTimes = native || ((!qtCounter || DiagramOrdinateGeometry.layout(on:railway).usesRuler)
                && railway.rulers.contains { $0.name == railway.ordinateRulerName })
            var start = first.from
            var mileage = 0.0
            var seconds = 0
            var valid = true
            var maximumPassenger = 0
            var maximumFreight = 0
            for (index, row) in rows.enumerated() {
                let leg = legs[index]
                let from = railway.stations[leg.from], to = railway.stations[leg.to]
                mileage += abs(to.kilometer - from.kilometer)
                if useTimes {
                    if let runtime = row.rulerSeconds { seconds += runtime } else { valid = false }
                }
                maximumPassenger = max(maximumPassenger, row.passenger)
                maximumFreight = max(maximumFreight, row.freight)
                guard (native ? isStationDisplayed(to) : to.visible != false) || index == rows.count - 1 else { continue }
                guard let startY = labels[startIndex]?.y ?? coordinates[startIndex],
                      let endY = labels[leg.to]?.y ?? coordinates[leg.to] else { continue }
                let text = useTimes
                    ? (valid ? "\(seconds / 60):" + String(format: "%02d", seconds % 60) : (native ? "" : "NA"))
                    : String(format: "%.1f", mileage)
                result.append(SidebarIntervalRow(railwayID: railway.id, startY: startY, endY: endY,
                                                 railway: railway.name, from: start, to: row.to,
                                                 passenger: maximumPassenger, freight: maximumFreight,
                                                 rulerText: text, y: (startY + endY) / 2))
                startIndex = leg.to
                start = row.to
                mileage = 0; seconds = 0; valid = true
                maximumPassenger = 0; maximumFreight = 0
            }
        }
        return result
    }

    func sidebarColumnCenter(direction: Int, countBar: Bool) -> CGFloat {
        let width = CGFloat(countBar ? margins.countLabelWidth : margins.rulerLabelWidth)
        let start = countBar
            ? chartWidth - CGFloat(margins.rightWhite + margins.countLabelWidth)
            : CGFloat(margins.leftWhite)
        return start + (direction >= 0 ? width / 4 : width * 3 / 4)
    }

    var mileBarCenter: CGFloat {
        CGFloat(margins.leftWhite + (showRulerBar ? margins.rulerLabelWidth : 0))
            + CGFloat(margins.mileLabelWidth) / 2
    }

    var leftStationNameCenter: CGFloat {
        CGFloat(margins.leftWhite
                + (showRulerBar ? margins.rulerLabelWidth : 0)
                + (showMileBar ? margins.mileLabelWidth : 0))
            + CGFloat(margins.labelWidth) / 2
    }

    var rightStationNameCenter: CGFloat {
        chartWidth - CGFloat(margins.rightWhite + margins.labelWidth
                             + (showCountBar ? margins.countLabelWidth : 0))
            + CGFloat(margins.labelWidth) / 2
    }

    func showsStartLabel(for train: Train, stops: [(index: Int, stop: TimetableStop, y: CGFloat)]? = nil,run:BoundTrainRun? = nil) -> Bool {
        guard let first = (stops ?? resolvedStops(for: train)).first else { return false }
        let current=run ?? binding(for:train)?.runs.first
        if current?.stops.first?.timetableIndex == 0 && linkedEndpointTrainIDs(on:current?.railwayID).starts.contains(train.id) { return false }
        return Self.endpoint(train.origin,contains:first.stop.station) ? !hideStartLabelStarting : !hideStartLabelNonStarting
    }

    func showsEndLabel(for train: Train, stops: [(index: Int, stop: TimetableStop, y: CGFloat)]? = nil,run:BoundTrainRun? = nil) -> Bool {
        guard let last = (stops ?? resolvedStops(for: train)).last else { return false }
        let current=run ?? binding(for:train)?.runs.first
        if current?.stops.last?.timetableIndex == train.stops.count-1 && linkedEndpointTrainIDs(on:current?.railwayID).ends.contains(train.id) { return false }
        if Self.endpoint(train.destination,contains:last.stop.station) ? hideEndLabelTerminal : hideEndLabelNonTerminal { return false }
        if hideEndLabelLink {
            return !routingLinks(ignorePresentation:true,ignoreDuration:true).contains { !$0.isPost && $0.fromTrainID == train.id && $0.railwayID == current?.railwayID && abs($0.toPoint.y-last.y)<0.01 }
        }
        return true
    }

    /// Pure, deterministic label stacking.  This replaces UI-owned offsets:
    /// qETRC's `avoid_cover` changes diagram output and export output alike.
    func labelOffsets() -> [Train.ID: CGFloat] {
        // Compatibility projection of the actual per-run label layout; there is
        // no second independently editable label-placement implementation.
        let scene=makeScene()
        var result: [Train.ID:CGFloat] = [:]
        for label in labels(in:scene) where label.kind == .start {
            guard result[label.trainID] == nil,
                  let train=trains.first(where: { $0.id == label.trainID }),
                  let runs=bindings.trains[label.trainID]?.runs,runs.indices.contains(label.runIndex),
                  case let run = runs[label.runIndex],
                  let row=resolvedRows(for:train,run:run).first else { continue }
            result[label.trainID] = run.direction == 0 ? row.y-label.frame.maxY : label.frame.minY-row.y
        }
        return result
    }

    /// Mirrors qETRC TrainName::dirOrFull: station-table forward travel uses
    /// the down alias, reverse travel uses the up alias, and either falls back
    /// to the canonical/full train number when the directional alias is empty.
    func displayTrainName(for train: Train) -> String {
        guard !showFullTrainName else { return train.number }
        guard let direction = binding(for: train)?.runs.first?.direction, direction == 0 || direction == 1 else { return train.number }
        let directional = direction == 0 ? train.downNumber : train.upNumber
        return directional.isEmpty ? train.number : directional
    }

    /// Pure policy seam for qETRC's 0/1/2 stop-time display setting.
    func showsTimeMarks(for train: Train) -> Bool {
        showTimeMark == 2 || (showTimeMark == 1 && train.id == selectedTrainID)
    }

    /// Shared predicate for painting and interaction prevents a type hidden by
    /// qETRC's page configuration from remaining selectable on the canvas.
    func isTrainDisplayed(_ train: Train) -> Bool {
        train.visible && !hiddenCategories.contains(train.category)
    }

    /// A forbid is only painted when qETRC's directional visibility settings
    /// permit it; data presence alone is not a display instruction.
    func isForbidDisplayed(_ window: ForbidWindow, on railway: Railway) -> Bool {
        guard let settings = railway.forbidSettings[window.name] else { return false }
        guard settings.different else { return settings.downShow }
        guard let from = railway.stations.firstIndex(where: { $0.name == window.from }),
              let to = railway.stations.firstIndex(where: { $0.name == window.to }) else { return false }
        return to >= from ? settings.downShow : settings.upShow
    }

    /// Exposed for renderer-level regression tests; callers receive immutable
    /// layout facts, never mutable domain objects.
    private func binding(for train: Train) -> TrainBindingResult? {
        if let result = bindings.trains[train.id] { return result }
        // Existing pure geometry callers may query a train outside `trains`.
        // Use the same kernel for that isolated query, never a Y/name heuristic.
        return TrainRailwayBinding.bind(document: DiagramDocument(title: "", railways: railways, pages: [], trains: [train],
            options: .init(maxPassedStations: maxPassedStations, periodHours: periodHours), paths: paths)).trains[train.id]
    }

    func resolvedStops(for train: Train) -> [(index: Int, stop: TimetableStop, y: CGFloat)] {
        guard hasDrawableTimes(train) else { return [] }
        var seen = Set<Int>()
        let stationY=self.stationY
        let result = binding(for: train)
        return ((result?.runs ?? []) + (result?.isolatedStations ?? [])).flatMap { run in
            guard let railway = railways.first(where: { $0.id == run.railwayID }) else { return [(index: Int, stop: TimetableStop, y: CGFloat)]() }
            return run.stops.compactMap { point in
                guard train.stops.indices.contains(point.timetableIndex), railway.stations.indices.contains(point.stationIndex),
                      seen.insert(point.timetableIndex).inserted,
                      let y = stationY[stationKey(railway.id, railway.stations[point.stationIndex].name)] else { return nil }
                return (point.timetableIndex, train.stops[point.timetableIndex], y)
            }
        }
    }

    /// Geometry projects the shared topology; it never selects a railway by Y.
    func resolvedLineSegments(for train: Train) -> [[(index: Int, stop: TimetableStop, y: CGFloat)]] {
        guard hasDrawableTimes(train) else { return [] }
        return (binding(for: train)?.runs ?? []).compactMap { run in
            guard let railway = railways.first(where: { $0.id == run.railwayID }) else { return nil }
            let points: [(index: Int, stop: TimetableStop, y: CGFloat)] = run.stops.compactMap { point in
                guard train.stops.indices.contains(point.timetableIndex), railway.stations.indices.contains(point.stationIndex),
                      let y = stationY[stationKey(railway.id, railway.stations[point.stationIndex].name)] else { return nil }
                return (point.timetableIndex, train.stops[point.timetableIndex], y)
            }
            return points.count > 1 ? points : nil
        }
    }

    private func hasDrawableTimes(_ train: Train) -> Bool {
        TrainTimeCalculations.periodSeconds(periodHours) != nil && train.stops.allSatisfy {
            $0.arrivalTime.clock?.isValid(periodHours: periodHours) == true && $0.departureTime.clock?.isValid(periodHours: periodHours) == true
        }
    }

    private func dashPattern(_ style: Int) -> [CGFloat] {
        switch style { case 2: [7, 4]; case 3: [1, 3]; case 4: [7, 3, 1, 3]; case 5: [7, 3, 1, 3, 1, 3]; default: [] }
    }
    func drawsTrainStroke(for train: Train) -> Bool { train.lineStyle != 0 }
    private func distance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y, square = dx * dx + dy * dy
        guard square > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / square))
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}

/// SwiftUI only binds state and dispatches gestures to the workspace; renderer
/// owns the drawing and interaction geometry.
struct DiagramCanvas: View {
    let railways: [Railway]
    let trains: [Train]
    let paths: [TrainPath]
    let routings: [TrainRouting]
    @Binding var selectedTrainID: Train.ID?
    let scale: CGFloat
    let startHour: Int
    let endHour: Int
    let maxPassedStations: Int
    let secondsPerPixel: Double
    var pixelsPerKilometer: Double = 4
    var secondsPerPixelY: Double = 12
    var minuteMarkGapPixels: Double = 200
    var margins = DiagramMargins()
    let periodHours: Int
    let minutesPerVerticalLine: Double
    let minutesPerVerticalSecond: Double
    let minutesPerVerticalBold: Double
    let dashSecondLevelVerticalLines: Bool
    let defaultGridWidth: Double
    let boldGridWidth: Double
    var validWidth: Int = 3
    let showLineInStation: Bool
    let showFullTrainName: Bool
    let showTimeMark: Int
    var secondRoundOption: Int = 0
    let showStationLevel: Int
    let boldLineLevel: Int
    let gridColorHex: String
    let textColorHex: String
    let backgroundColorHex: String
    let inverseColors: Bool
    let hiddenCategories: Set<String>
    let showLinkLines: Int
    let showNonLocalLinkLines: Bool
    let maxLinkLineDuration: Int
    let linkLineLabelType: Int
    let linkLineColor: Int
    var floatingLinkLine: Bool = true
    var baseLinkHeight: Int = 5
    var stepLinkHeight: Int = 5
    let showRulerBar: Bool
    let showMileBar: Bool
    let showCountBar: Bool
    let avoidLabelOverlap: Bool
    let startLabelHeight: Int
    let endLabelHeight: Int
    let baseLabelHeight: Int
    let stepLabelHeight: Int
    let trainLabelColor: Int
    let trainNameMarkStyle: Int
    let showEndTrainName: Bool
    let hideStartLabelStarting: Bool
    let hideStartLabelNonStarting: Bool
    let hideEndLabelTerminal: Bool
    let hideEndLabelNonTerminal: Bool
    let hideEndLabelLink: Bool
    let onShiftTrain: (Train.ID, Int) -> Void
    let onMoveStop: (Train.ID, Int, Int) -> Void
    var routingTrains:[Train]? = nil
    var counterPassenger:[UUID:Bool]? = nil
    var typography: DiagramTypography = .init()
    var hideNonFirstSideHeader: Bool = true
    var presentationViewport: CGRect? = nil
    var bindings: DocumentBindingResult? = nil
    var windowState:WindowState? = nil
    var layoutIdentity:DiagramLayoutIdentity? = nil
    var outputRevision: DocumentRevision? = nil
    var outputDocumentID: UUID? = nil
    var onFocusInspector:(() -> Void)? = nil
    @State private var localWindowState=WindowState()
    @State private var sceneStore=DiagramWindowSceneStore()
    var onTimeDrag: ((DiagramDragIntent) -> Void)? = nil
    var captureDragIdentity: (() -> DiagramDragIdentity)? = nil
    var onViewportChange: ((CGRect) -> Void)? = nil
    var typeLineWidths:[String:Double] = [:]
    @State private var dragCancelled = false
    @State private var pendingDrag: PendingDrag?
    private struct PendingDrag {
        let identity: DiagramDragIdentity
        let trainID: UUID
        let index: Int
        let point: DiagramScene.Point.Kind
        let scope: DiagramDragIntent.Scope
        var translation: CGFloat
    }

var renderer: DiagramRenderer {
        let state=windowState ?? localWindowState
        let studies = state.sidebarStudies.filter {
            $0.value.documentID == (layoutIdentity?.documentID ?? outputDocumentID) &&
            $0.value.revision == (layoutIdentity?.revision ?? outputRevision)
        }
        let showingStudy = railways.contains { studies[$0.id] != nil }
        let showRulerBar = (self.showRulerBar || showingStudy) && !state.sideTablesCollapsed
        let showMileBar=self.showMileBar && !state.sideTablesCollapsed
        let showCountBar=self.showCountBar && !state.sideTablesCollapsed
        var result=DiagramRenderer(railways: railways, trains: trains, paths: paths, routings: routings, selectedTrainID: selectedTrainID, scale: scale, startHour: startHour, endHour: endHour, maxPassedStations: maxPassedStations, secondsPerPixel: secondsPerPixel / Double(state.axisScaleX), pixelsPerKilometer: pixelsPerKilometer * Double(state.axisScaleY), secondsPerPixelY: secondsPerPixelY, minuteMarkGapPixels: minuteMarkGapPixels, topMargin: CGFloat(margins.up), bottomMargin: CGFloat(margins.down), gapBetweenRailways: CGFloat(margins.gapBetweenRailways), leftMargin: CGFloat(Double(margins.left) - (showRulerBar ? 0 : Double(margins.rulerLabelWidth)) - (showMileBar ? 0 : Double(margins.mileLabelWidth))), rightMargin: CGFloat(Double(margins.right) - (showCountBar ? 0 : Double(margins.countLabelWidth))), margins: margins, periodHours: periodHours, minutesPerVerticalLine: minutesPerVerticalLine, minutesPerVerticalSecond: minutesPerVerticalSecond, minutesPerVerticalBold: minutesPerVerticalBold, dashSecondLevelVerticalLines: dashSecondLevelVerticalLines, defaultGridWidth: defaultGridWidth, boldGridWidth: boldGridWidth, validWidth: validWidth, showLineInStation: showLineInStation, showFullTrainName: showFullTrainName, showTimeMark: showTimeMark, secondRoundOption: secondRoundOption, showStationLevel: showStationLevel, boldLineLevel: boldLineLevel, gridColorHex: gridColorHex, textColorHex: textColorHex, backgroundColorHex: backgroundColorHex, inverseColors: inverseColors, hiddenCategories: hiddenCategories, showLinkLines: showLinkLines, showNonLocalLinkLines: showNonLocalLinkLines, maxLinkLineDuration: maxLinkLineDuration, linkLineLabelType: linkLineLabelType, linkLineColor: linkLineColor, floatingLinkLine: floatingLinkLine, baseLinkHeight: baseLinkHeight, stepLinkHeight: stepLinkHeight, showRulerBar: showRulerBar, showMileBar: showMileBar, showCountBar: showCountBar, avoidLabelOverlap: avoidLabelOverlap, startLabelHeight: startLabelHeight, endLabelHeight: endLabelHeight, baseLabelHeight: baseLabelHeight, stepLabelHeight: stepLabelHeight, trainLabelColor: trainLabelColor, trainNameMarkStyle: trainNameMarkStyle, showEndTrainName: showEndTrainName, hideStartLabelStarting: hideStartLabelStarting, hideStartLabelNonStarting: hideStartLabelNonStarting, hideEndLabelTerminal: hideEndLabelTerminal, hideEndLabelNonTerminal: hideEndLabelNonTerminal, hideEndLabelLink: hideEndLabelLink, bindings: bindings, typography: typography, hideNonFirstSideHeader:hideNonFirstSideHeader, presentationViewport:presentationViewport,counterPassenger:counterPassenger,routingTrains:routingTrains,typeLineWidths:typeLineWidths,ordinateAxisScale:state.axisScaleY,abscissaAxisScale:state.axisScaleX)
        result.additionalSelectedTrainIDs = state.selectedTrainIDs.subtracting(selectedTrainID.map { [$0] } ?? [])
        result.selectedRulers = state.sidebarChoices
        result.studies = studies
        if var identity=layoutIdentity {
            identity.studies = result.studies.mapValues(\.id)
            identity.sidebarChoices = result.selectedRulers
            identity.additionalSelectedTrainIDs = result.additionalSelectedTrainIDs
            identity.axisX=state.axisScaleX;identity.axisY=state.axisScaleY;identity.collapsed=state.sideTablesCollapsed
            result.layoutMemo=sceneStore.cache(for:identity)
        }
        if windowState != nil && !state.sideTablesCollapsed { result=result.withAdaptiveTables() }
        return result
    }
    private var minuteWidth: CGFloat { CGFloat(60 / max(secondsPerPixel, 1)) }

    var body: some View {
        let r=renderer
        return GeometryReader { geometry in
            VStack(spacing:0) {
                // Reserve a constant header height: crossing the narrow-layout
                // threshold during a pinch must not move the gesture origin.
                HStack {
                    if r.showRulerBar, let state = windowState, !r.sidebarRulers.isEmpty {
                        SidebarRulerMenu(renderer:r, state:state).layoutPriority(1)
                    }
                    if geometry.size.width/r.scale < r.leftMargin+r.rightMargin+320 {
                        Text("窗口较窄，辅助表格随页面滚动。").lineLimit(1)
                        Spacer()
                        if let state=windowState,!state.sideTablesCollapsed {
                            Button("折叠辅助表格") {state.sideTablesCollapsed=true}.fixedSize()
                        }
                    } else {
                        Text("⌘ 滚轮：时间轴　⌥ 滚轮：车站轴　⇧ 滚轮：左右滚动").lineLimit(1)
                        Spacer()
                    }
                }.font(.caption).padding(.horizontal,8).frame(height:28).background(.bar)
                DiagramNativeViewport(renderer:r,state:windowState ?? localWindowState,
                    selectedTrainID:$selectedTrainID,captureDragIdentity:captureDragIdentity,
                    onTimeDrag:onTimeDrag,onViewportChange:onViewportChange,onFocusInspector:onFocusInspector)
            }
        }
        .overlay(alignment:.topLeading) {
            if !typography.substitutions.isEmpty {
                Text("字体替换："+typography.substitutions.joined(separator:"；"))
                    .font(.caption).padding(6).background(.regularMaterial).allowsHitTesting(false)
            }
        }
    }
}

private struct DiagramViewportPreference: PreferenceKey {
    static let defaultValue: DiagramViewport.Measurement? = nil
    static func reduce(value: inout DiagramViewport.Measurement?,nextValue: () -> DiagramViewport.Measurement?) {
        if let measurement=nextValue() { value=measurement }
    }
}
