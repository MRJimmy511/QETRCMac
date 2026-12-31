import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @Bindable var workspace: DiagramWorkspace
    @State private var lineCheck = RunningLineMonitor()
    @State private var isScalePopoverPresented=false
    @State private var trainsExpanded = true

    var body: some View {
        @Bindable var windowState = workspace.windowState
        NavigationSplitView {
            navigation
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            VStack(spacing: 0) {
                workspaceToolbar
// Native viewport owns scroll geometry; do not observe its changing bounds
// in the workspace body and rebuild the navigation list on every scroll.
DiagramCanvas(railways: workspace.pageRailways, trains: workspace.canvasTrains, paths: workspace.document.paths, routings: workspace.document.routings, selectedTrainID: $workspace.selectedTrainID, scale: workspace.scale, startHour: workspace.activePage.startHour, endHour: workspace.activePage.endHour, maxPassedStations: workspace.document.options.maxPassedStations, secondsPerPixel: workspace.activePage.secondsPerPixel, pixelsPerKilometer: workspace.activePage.pixelsPerKilometer, secondsPerPixelY: workspace.activePage.secondsPerPixelY, minuteMarkGapPixels: workspace.activePage.minuteMarkGapPixels, margins: workspace.activePage.margins, periodHours: workspace.document.options.periodHours, minutesPerVerticalLine: workspace.activePage.minutesPerVerticalLine, minutesPerVerticalSecond: workspace.activePage.minutesPerVerticalSecond, minutesPerVerticalBold: workspace.activePage.minutesPerVerticalBold, dashSecondLevelVerticalLines: workspace.activePage.dashSecondLevelVerticalLines, defaultGridWidth: workspace.activePage.defaultGridWidth, boldGridWidth: workspace.activePage.boldGridWidth, validWidth: workspace.activePage.validWidth, showLineInStation: workspace.activePage.showLineInStation, showFullTrainName: workspace.activePage.showFullTrainName, showTimeMark: workspace.activePage.showTimeMark, secondRoundOption: workspace.activePage.secondRoundOption, showStationLevel: workspace.activePage.showStationLevel, boldLineLevel: workspace.activePage.boldLineLevel, gridColorHex: workspace.activePage.gridColorHex, textColorHex: workspace.activePage.textColorHex, backgroundColorHex: workspace.activePage.backgroundColorHex, inverseColors: workspace.activePage.inverseColors, hiddenCategories: [], showLinkLines: workspace.activePage.showLinkLines, showNonLocalLinkLines: workspace.activePage.showNonLocalLinkLines, maxLinkLineDuration: workspace.activePage.maxLinkLineDuration, linkLineLabelType: workspace.activePage.linkLineLabelType, linkLineColor: workspace.activePage.linkLineColor, floatingLinkLine: workspace.activePage.floatingLinkLine, baseLinkHeight: workspace.activePage.baseLinkHeight, stepLinkHeight: workspace.activePage.stepLinkHeight, showRulerBar: workspace.activePage.showRulerBar, showMileBar: workspace.activePage.showMileBar, showCountBar: workspace.activePage.showCountBar, avoidLabelOverlap: workspace.activePage.avoidLabelOverlap, startLabelHeight: workspace.activePage.startLabelHeight, endLabelHeight: workspace.activePage.endLabelHeight, baseLabelHeight: workspace.activePage.baseLabelHeight, stepLabelHeight: workspace.activePage.stepLabelHeight, trainLabelColor: workspace.activePage.trainLabelColor, trainNameMarkStyle: workspace.activePage.trainNameMarkStyle, showEndTrainName: workspace.activePage.showEndTrainName, hideStartLabelStarting: workspace.activePage.hideStartLabelStarting, hideStartLabelNonStarting: workspace.activePage.hideStartLabelNonStarting, hideEndLabelTerminal: workspace.activePage.hideEndLabelTerminal, hideEndLabelNonTerminal: workspace.activePage.hideEndLabelNonTerminal, hideEndLabelLink: workspace.activePage.hideEndLabelLink, onShiftTrain: workspace.shiftTrain, onMoveStop: workspace.shiftStop, routingTrains:workspace.document.trains, counterPassenger:DiagramCounterProjection.passengers(in:workspace.document), typography:.effective(page:workspace.activePage), hideNonFirstSideHeader:DiagramTypography.effectiveConfig(page:workspace.activePage)["hide_non_first_side_header"] as? Bool ?? true, bindings: workspace.bindingResult, windowState:workspace.windowState, layoutIdentity:.init(sessionID:workspace.session.registryID,documentID:workspace.session.documentID,revision:workspace.session.revision,pageID:workspace.activePage.id,trainIDs:workspace.canvasTrains.map(\.id),selectedTrainID:workspace.selectedTrainID), onFocusInspector:{workspace.isInspectorVisible=true;workspace.windowState.inspectorFocusRequest=UUID()}, onTimeDrag: workspace.applyDiagramDrag, captureDragIdentity: { workspace.diagramDragIdentity }, onViewportChange: { workspace.windowState.diagramViewport = $0 },typeLineWidths:workspace.document.typeStyles.mapValues(\.lineWidth))
                statusBar
            }
            .navigationTitle(workspace.document.title)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { workspace.refresh() } label: { Label("重新铺画", systemImage: "arrow.triangle.2.circlepath") }
                    Button { workspace.isPageEditorPresented = true } label: { Label("页面", systemImage: "rectangle.on.rectangle") }
                    Button { workspace.isRoutingEditorPresented = true } label: { Label("交路", systemImage: "arrow.triangle.swap") }
                    Button { workspace.isRouteFinderPresented = true } label: { Label("寻径", systemImage: "point.3.connected.trianglepath.dotted") }
                    Button { workspace.isRailwayEditorPresented = true } label: { Label("线路", systemImage: "railroad.tracks") }
                    Button { workspace.isAnalysisPresented = true } label: { Label("分析", systemImage: "chart.bar.doc.horizontal") }
                    Button { workspace.isTypeRulesPresented = true } label: { Label("类型规则", systemImage: "list.number") }
                    Button { workspace.isInspectorVisible.toggle() } label: { Label("检查器", systemImage: "sidebar.right") }
                }
            }
            .inspector(isPresented: $workspace.isInspectorVisible) { InspectorView(workspace: workspace) }
            .sheet(isPresented: $workspace.isAnalysisPresented) {
                AnalysisView(document: workspace.document, railway: workspace.activeRailway, bindings: workspace.bindingResult,
                             lineCheck: lineCheck, session: workspace.session,
                             onExportPairCSV: workspace.exportIntervalPairCountCSV,
                             onStationPolicy: workspace.setStationOperationPolicy,
                             onHeadwayRules: workspace.setRailwayHeadwayRules)
            }
            .sheet(isPresented: $workspace.isRailwayEditorPresented) { RailwayEditorView(workspace: workspace) }
            .sheet(isPresented: $windowState.isForbidEditorPresented) { ForbidEditorView(workspace:workspace) }
            .sheet(isPresented: $workspace.isPageEditorPresented) { PageEditorView(workspace: workspace) }
            .sheet(isPresented: $workspace.isRoutingEditorPresented) { RoutingEditorView(workspace: workspace) }
            .sheet(isPresented: $workspace.isRouteFinderPresented) { RouteFinderView(workspace: workspace) }
            .sheet(isPresented: $workspace.isComparisonPresented) { DiagramComparisonView(results: workspace.comparisonResults) }
            .sheet(isPresented: $workspace.isIntervalExchangePresented) { IntervalExchangeView(workspace: workspace) }
            .sheet(isPresented: $workspace.isTimetableAdjustPresented) { TimetableAdjustView(workspace: workspace) }
            .sheet(isPresented: $workspace.isTypeRulesPresented) { TypeRulesView(workspace: workspace) }
            .sheet(isPresented: $windowState.isTrainPrefixGuidePresented) { TrainPrefixGuideView() }
            .sheet(isPresented: $windowState.isRulerPaintPresented) { NewTrainEntryView(workspace: workspace) }
            .sheet(isPresented: $windowState.isRulerInterpolationPresented) { RulerInterpolationView(workspace: workspace) }
            .sheet(isPresented: $windowState.isRulerCatalogPresented) { RulerCatalogSheet(workspace:workspace) }
            .sheet(isPresented: $windowState.isSmartRulerPresented) { SmartRulerView(workspace: workspace) }
            .sheet(isPresented: $workspace.isTagEditorPresented) { TagDefinitionsView(workspace: workspace) }
            .sheet(isPresented: $workspace.isSavedFilterEditorPresented) { SavedFilterEditorView(workspace: workspace) }
        }
        .confirmationDialog("当前运行图有未保存的更改", isPresented: $workspace.isOpenConfirmationPresented) {
            Button("放弃更改并打开", role: .destructive) { workspace.confirmOpenDiscardingChanges() }
            Button("取消", role: .cancel) { workspace.cancelPendingOpen() }
        } message: {
            Text("打开另一个文件会丢弃当前窗口尚未保存的更改。")
        }
        .fileImporter(isPresented: $workspace.isImporting, allowedContentTypes: [.qETRCDocument, .json, .qETRCTimetable], allowsMultipleSelection: false) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            workspace.requestOpen(url)
        }
    }

    private var navigation: some View {
        ScrollViewReader { sidebar in
            navigationList
                .onChange(of: workspace.windowState.trainRevealRequest) { _, request in
                    guard let id = workspace.selectedTrainID else { return }
                    trainsExpanded = true
                    // Give a collapsed section a layout pass before resolving the row.
                    DispatchQueue.main.async {
                        guard request == workspace.windowState.trainRevealRequest,
                              id == workspace.selectedTrainID,
                              workspace.filteredTrains.contains(where: { $0.id == id }) else { return }
                        sidebar.scrollTo(id, anchor: .center)
                    }
                }
        }
    }

    private var navigationList: some View {
        List(selection: $workspace.selectedTrainIDs) {
            Section("运行图") {
                ForEach(workspace.pageRailways) { railway in
                    Button {workspace.selectNavigationRailway(railway.id)} label: {
                        Label(railway.name,systemImage:workspace.activeRailway.id==railway.id ? "checkmark.circle.fill" : "point.topleft.down.curvedto.point.bottomright.up")
                            .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("线路：\(railway.name)")
                    .accessibilityAddTraits(workspace.activeRailway.id==railway.id ? .isSelected:[])
                }
                if workspace.pageRailways.isEmpty {Text("本页未设置有效线路").foregroundStyle(.secondary)}
                Label("\(workspace.activeRailway.stations.count) 个车站", systemImage: "building.2")
                Label("\(workspace.document.trains.count) 列车", systemImage: "train.side.front.car")
            }
            Section("页面") {
                ForEach(workspace.document.pages) { page in
                    Button {workspace.selectNavigationPage(page.id)} label: {
                        Label(page.name,systemImage:page.id==workspace.activePage.id ? "rectangle.inset.filled" : "rectangle")
                            .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("页面：\(page.name)")
                    .accessibilityAddTraits(page.id==workspace.activePage.id ? .isSelected:[])
                }
            }
            Section("列车", isExpanded: $trainsExpanded) {
                ForEach(workspace.filteredTrains) { train in
                    TrainRow(train: train)
                        .tag(train.id)
                        .id(train.id)
                }
            }
            if !workspace.document.routings.isEmpty {
                Section("交路") {
                    ForEach(workspace.document.routings) { routing in
                        Label("\(routing.name) · \(routing.entries.count) 列", systemImage: "arrow.triangle.swap")
                    }
                }
            }
            if !workspace.document.paths.isEmpty {
                Section("列车径路") {
                    ForEach(workspace.document.paths) { path in
                        Label(path.name, systemImage: TrainRailwayBinding.validate(path: path, railways: workspace.document.railways).isValid ? "point.3.connected.trianglepath.dotted" : "exclamationmark.triangle")
                    }
                }
            }
        }
        .searchable(text: $workspace.searchText, prompt: "搜索车次或类型")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("打开运行图…") { workspace.isImporting = true }
                    Button("新增列车…") { workspace.windowState.isRulerPaintPresented = true }
                    Divider()
                    Button("显示全部") { workspace.showAllTrains() }
                    Menu("列车类型筛选") {
                        ForEach(workspace.trainCategories, id: \.self) { category in
                            Button { workspace.toggleCategory(category) } label: { Label(category, systemImage: workspace.activeCategories.contains(category) ? "checkmark" : "circle") }
                        }
                        if !workspace.activeCategories.isEmpty { Divider(); Button("清除筛选") { workspace.activeCategories.removeAll() } }
                    }
                    if !workspace.trainTags.isEmpty {
                        Menu("列车标签筛选") {
                            ForEach(workspace.trainTags, id: \.self) { tag in
                                Button { workspace.toggleTagFilter(tag) } label: { Label(tag, systemImage: workspace.activeTags.contains(tag) ? "checkmark" : "circle") }
                            }
                            if !workspace.activeTags.isEmpty { Divider(); Button("清除标签筛选") { workspace.activeTags.removeAll() } }
                        }
                    }
                    Button("管理列车标签…") { workspace.isTagEditorPresented = true }
                    Menu("预设列车筛选") {
                        ForEach(workspace.document.savedFilters) { filter in
                            Button(filter.name) { workspace.applyTrainFilter(filter) }
                        }
                        if !workspace.document.savedFilters.isEmpty { Divider() }
                        Button("管理筛选器…") { workspace.isSavedFilterEditorPresented = true }
                    }
                } label: { Image(systemName: "plus") }

            }
        }
    }

    private var workspaceToolbar: some View {
        HStack(spacing:12) {
            globalRunningLinesToggle
            Spacer(minLength:8)
            viewportControls
        }
        .padding(.horizontal,16).padding(.vertical,8).background(.bar)
    }

    private var globalRunningLinesToggle:some View {
        Toggle(isOn:Binding(get:{workspace.document.trains.allSatisfy(\.visible)},set:{workspace.setAllTrainVisibility($0)})) {
            Label("列车运行线",systemImage:"point.3.connected.trianglepath.dotted")
        }
        .fixedSize()
        .accessibilityLabel("全局列车运行线显示")
    }

    private var viewportControls:some View {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) {
                    scaleControl("X",value:Binding(get:{workspace.windowState.axisScaleX},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.horizontal,$0))}),range:0.1...8)
                    scaleControl("Y",value:Binding(get:{workspace.windowState.axisScaleY},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.vertical,$0))}),range:0.1...8)
                    scaleControl("整体",value:Binding(get:{workspace.scale},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.page,$0))}),range:0.25...4)
                    viewportMenu
                }
                HStack {
                    Button("比例…") {isScalePopoverPresented=true}
                        .fixedSize().layoutPriority(2)
                        .popover(isPresented:$isScalePopoverPresented) {
                            VStack(alignment:.leading,spacing:12) {
                                Text("显示比例").font(.headline)
                                scaleControl("时间横轴",value:Binding(get:{workspace.windowState.axisScaleX},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.horizontal,$0))}),range:0.1...8)
                                scaleControl("车站纵轴",value:Binding(get:{workspace.windowState.axisScaleY},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.vertical,$0))}),range:0.1...8)
                                scaleControl("整体页面",value:Binding(get:{workspace.scale},set:{workspace.windowState.viewportRequest = .init(action:.setScale(.page,$0))}),range:0.25...4)
                                Text("轴比例只调整几何；整体比例同时调整文字。").font(.caption)
                            }.padding(16)
                        }
                    viewportMenu
                }.fixedSize().layoutPriority(1)
            }

    }

    private func scaleControl(_ title:String,value:Binding<CGFloat>,range:ClosedRange<CGFloat>) -> some View {
        HStack(spacing:3) {
            Text(title).font(.caption)
            TextField(title,value:Binding<Double>(get:{Double(value.wrappedValue)},set:{ if $0.isFinite {value.wrappedValue=CGFloat(min(max($0,Double(range.lowerBound)),Double(range.upperBound)))}}),format:.percent.precision(.fractionLength(0)))
                .monospacedDigit().frame(width:52)
                .onChange(of:value.wrappedValue) { _,new in
                    if !new.isFinite {value.wrappedValue=1}
                    else {value.wrappedValue=min(max(new,range.lowerBound),range.upperBound)}
                }
        }
    }
    private var viewportMenu:some View {
        Menu("视图") {
            Button("适应窗口") {workspace.windowState.viewportRequest = .init(action:.fit)}
            Button("恢复100%") {workspace.windowState.viewportRequest = .init(action:.reset)}
            Button("重置时间轴") {workspace.windowState.viewportRequest = .init(action:.resetX)}
            Button("重置车站轴") {workspace.windowState.viewportRequest = .init(action:.resetY)}
            Divider()
            Toggle("折叠辅助表格",isOn:Binding(get:{workspace.windowState.sideTablesCollapsed},set:{workspace.windowState.sideTablesCollapsed=$0}))
        }
        .fixedSize()
    }

    private var statusBar: some View {
        HStack(spacing:8) {
            Text(workspace.status).lineLimit(1).truncationMode(.middle).help(workspace.status)
            Spacer(minLength:4)
            RunningLineBadge(workspace:workspace,monitor:lineCheck)
            Text("\(workspace.document.trains.filter(\.visible).count) / \(workspace.document.trains.count) 列车")
            Text("·")
            Text("\(workspace.activeRailway.stations.count) 车站")
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal,12).padding(.vertical,6).background(.bar)
    }
}

/// Native counterpart to qETRC's interval-exchange dialog. It owns only
/// transient selection state; the mutation itself stays in DiagramWorkspace.
private struct IntervalExchangeView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var secondTrainID: Train.ID?
    @State private var firstStart = 0
    @State private var firstEnd = 0
    @State private var secondStart = 0
    @State private var secondEnd = 0
    @State private var includeStart = true
    @State private var includeEnd = true

    private var first: Train? { workspace.selectedTrain }
    private var second: Train? { workspace.document.trains.first { $0.id == secondTrainID } }
    private var candidates: [Train] { workspace.document.trains.filter { $0.id != first?.id } }
    private var canApply: Bool {
        guard let first, let second else { return false }
        return first.stops.indices.contains(firstStart) && first.stops.indices.contains(firstEnd) && firstStart <= firstEnd && second.stops.indices.contains(secondStart) && second.stops.indices.contains(secondEnd) && secondStart <= secondEnd
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("列车") {
                    LabeledContent("当前列车", value: first?.number ?? "未选择")
                    Picker("另一列车", selection: $secondTrainID) {
                        Text("请选择").tag(Optional<Train.ID>.none)
                        ForEach(candidates) { train in Text(train.number).tag(Optional(train.id)) }
                    }
                }
                if let first { Section("\(first.number) 的交换区间") { rangePickers(train: first, start: $firstStart, end: $firstEnd) } }
                if let second { Section("\(second.number) 的交换区间") { rangePickers(train: second, start: $secondStart, end: $secondEnd) } }
                Section("边界时刻") {
                    Toggle("交换起始站到达时刻", isOn: $includeStart)
                    Toggle("交换终止站出发时刻", isOn: $includeEnd)
                    Text("关闭某项时，该边界时刻保留在原列车；其余选中运行线仍会交换。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("区间换线")
            .onAppear { resetSelections() }
            .onChange(of: secondTrainID) { _, _ in resetSecondRange() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("交换") {
                        guard let first, let second else { return }
                        if workspace.exchangeTrainInterval(firstID: first.id, firstRange: firstStart...firstEnd, secondID: second.id, secondRange: secondStart...secondEnd, includeStart: includeStart, includeEnd: includeEnd) { dismiss() }
                    }.disabled(!canApply)
                }
            }
        }.frame(minWidth: 480, minHeight: 410)
    }

    @ViewBuilder private func rangePickers(train: Train, start: Binding<Int>, end: Binding<Int>) -> some View {
        Picker("起始站", selection: start) { ForEach(train.stops.indices, id: \.self) { index in Text("\(train.stops[index].station) · \(train.stops[index].arrivalTime.description)").tag(index) } }
        Picker("终止站", selection: end) { ForEach(train.stops.indices, id: \.self) { index in Text("\(train.stops[index].station) · \(train.stops[index].departureTime.description)").tag(index) } }
    }
    private func resetSelections() {
        if secondTrainID == nil { secondTrainID = candidates.first?.id }
        firstStart = 0; firstEnd = max(0, (first?.stops.count ?? 1) - 1); resetSecondRange()
    }
    private func resetSecondRange() { secondStart = 0; secondEnd = max(0, (second?.stops.count ?? 1) - 1) }
    private func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
}

private struct TimetableAdjustView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var start = 0
    @State private var end = 0
    @State private var offset = 5
    @State private var includeStartArrival = true
    @State private var includeEndDeparture = true

    private var train: Train? { workspace.selectedTrain }
    private var canApply: Bool {
        guard let train else { return false }
        return offset != 0 && train.stops.indices.contains(start) && train.stops.indices.contains(end) && start <= end
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("调整") {
                    LabeledContent("列车", value: train?.number ?? "未选择")
                    Stepper("时刻偏移：\(offset >= 0 ? "+" : "")\(offset) 分钟", value: $offset, in: -1_000...1_000)
                    if let train {
                        Picker("起始站", selection: $start) { ForEach(train.stops.indices, id: \.self) { index in Text(train.stops[index].station).tag(index) } }
                        Picker("终止站", selection: $end) { ForEach(train.stops.indices, id: \.self) { index in Text(train.stops[index].station).tag(index) } }
                    }
                }
                Section("边界条件") {
                    Toggle("调整起始站到达时刻", isOn: $includeStartArrival)
                    Toggle("调整终止站出发时刻", isOn: $includeEndDeparture)
                }
            }
            .navigationTitle("时刻表微调")
            .onAppear { end = max(0, (train?.stops.count ?? 1) - 1) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        if workspace.adjustSelectedTrainTimetable(range: start...end, by: offset, includeStartArrival: includeStartArrival, includeEndDeparture: includeEndDeparture) { dismiss() }
                    }.disabled(!canApply)
                }
            }
        }.frame(minWidth: 420, minHeight: 320)
    }
}

private struct TrainRow: View {
    let train: Train
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(train.visible ? train.color : .secondary.opacity(0.4)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(train.number).fontWeight(.medium)
                Text(train.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .opacity(train.visible ? 1 : 0.55)
    }
}

/// A lazy Form/ForEach can outlive the selection that created it. Never retain
/// a document array index for later reads; rows belong to this value snapshot.
struct InspectorTimetableSnapshot {
    struct Row: Identifiable {
        let index: Int
        let stop: TimetableStop
        let canMoveUp: Bool
        let canMoveDown: Bool
        var id: Int { index }
    }
    let rows: [Row]
    init(train: Train) {
        rows = train.stops.enumerated().map { index, stop in
            Row(index: index, stop: stop, canMoveUp: index > 0, canMoveDown: index + 1 < train.stops.count)
        }
    }
}

/// UI confirmation identity only; the existing Workspace remains responsible for deletion/history.
struct InspectorDeletionRequest {
    let trainID: Train.ID
    let trainNumber: String
    let sessionID: UUID
    let documentID: UUID
    let revision: DocumentRevision

    @MainActor init?(workspace: DiagramWorkspace) {
        guard let train = workspace.selectedTrain else { return nil }
        trainID = train.id
        trainNumber = train.number
        sessionID = workspace.session.registryID
        documentID = workspace.session.documentID
        revision = workspace.session.revision
    }

    @MainActor @discardableResult func confirm(in workspace: DiagramWorkspace) -> Bool {
        guard workspace.session.registryID == sessionID,
              workspace.session.documentID == documentID,
              workspace.session.revision == revision,
              workspace.selectedTrain?.id == trainID else { return false }
        workspace.removeSelectedTrain()
        return true
    }
}

private struct InspectorView: View {
    @State private var stationOrderAutoscroll = StationOrderAutoscroll()
    @Bindable var workspace: DiagramWorkspace
    @FocusState private var numberFocused:Bool

    private var selectedTrains: [Train] {
        let ids = workspace.selectedTrainIDs
        return workspace.document.trains.filter { ids.contains($0.id) }
    }

    var body: some View {
        ScrollViewReader { scroll in
            Form {
                if !selectedTrains.isEmpty {
                    InspectorTrainVisibility(workspace: workspace, trains: selectedTrains)
                }
                if selectedTrains.count > 1 {
                    Section("已选 \(selectedTrains.count) 趟列车") {
                        ForEach(selectedTrains) { train in
                            InspectorBatchTrainRow(workspace: workspace, train: train)
                        }
                    }
                } else if selectedTrains.isEmpty {
                    Section("列车") {
                        Text("点选一趟列车，或按住 ⌘ 选择多趟。")
                            .foregroundStyle(.secondary)
                    }
                }
                if selectedTrains.count == 1, let train = workspace.selectedTrain {
                    Section("列车") {
                        TextField("车次", text: Binding(get: { workspace.selectedTrain?.number ?? "" }, set: { workspace.updateTrainPresentation(id: train.id, number: $0) })).focused($numberFocused)
                        TextField("下行车次（可选）", text: Binding(get: { workspace.selectedTrain?.downNumber ?? "" }, set: { workspace.updateTrainPresentation(id: train.id, downNumber: $0) }))
                        TextField("上行车次（可选）", text: Binding(get: { workspace.selectedTrain?.upNumber ?? "" }, set: { workspace.updateTrainPresentation(id: train.id, upNumber: $0) }))
                        TrainTypeMenu(category: train.category, legacyLabel: train.prefixPassenger == nil ? train.legacyTypeLabel : nil, existing: workspace.namedTrainTypes) { value in
                            workspace.updateTrainPresentation(id: train.id, category: value)
                        }
                        .id(train.id)
                        if train.prefixPassenger != nil, let code = TrainPrefix(rawValue: train.category) {
                            LabeledContent("列车属性", value: code.propertyTitle)
                        } else {
                            Picker("列车属性", selection: Binding(get: { workspace.selectedTrain?.passenger ?? TrainPassenger.automatic.rawValue }, set: { workspace.updateTrainPresentation(id: train.id, passenger: $0) })) {
                                ForEach(TrainPassenger.allCases, id: \.rawValue) { mode in
                                    if mode == .automatic, train.legacyTypeLabel != train.category,
                                       let prefix = TrainPrefix.suggestion(for: train.number) {
                                        let passenger = workspace.document.typeRules.first { $0.category == train.category }?.passenger
                                            ?? (prefix.passenger == .passenger)
                                        Text(passenger ? "自动（客运）" : "自动（货运）").tag(mode.rawValue)
                                    } else {
                                        Text(mode.title).tag(mode.rawValue)
                                    }
                                }
                            }
                        }
                        ColorPicker("运行线颜色", selection: Binding(get: { workspace.selectedTrain?.color ?? .accentColor }, set: { workspace.updateTrainPresentation(id: train.id, color: $0) }), supportsOpacity: false)
                        Stepper("运行线宽：\(workspace.selectedTrain?.lineWidth == 0 ? "默认" : String(format: "%.1f", workspace.selectedTrain?.lineWidth ?? 0))", value: Binding(get: { workspace.selectedTrain?.lineWidth ?? 0 }, set: { workspace.updateTrainPresentation(id: train.id, lineWidth: $0) }), in: 0...8, step: 0.5)
                        Picker("运行线型", selection: Binding(get: { workspace.selectedTrain?.lineStyle ?? 1 }, set: { workspace.updateTrainPresentation(id: train.id, lineStyle: $0) })) {
                            Text("不绘制").tag(0); Text("实线").tag(1); Text("虚线").tag(2); Text("点线").tag(3); Text("点划线").tag(4); Text("双点划线").tag(5)
                        }
                        LabeledContent("区间", value: train.summary)
                        LabeledContent("经由", value: "\(train.stops.count) 站")
                    }
                }
                InspectorBatchOperations(workspace: workspace)
                    .id(workspace.session.documentID)
                    .id("inspector-batch")
                if selectedTrains.count == 1, let train = workspace.selectedTrain {
                    TrainInspectorActions(workspace: workspace, train: train)
                    Section("时刻表") {
                        ForEach(InspectorTimetableSnapshot(train: train).rows) { row in
                            let position = StationOrderPosition(workspace: workspace, ownerID: train.id,
                                                                list: .timetable, index: row.index)
                            TimetableStopEditor(stop: row.stop, periodHours: workspace.document.options.periodHours, stations: workspace.existingStationNames) {
                                workspace.updateStop(in: train.id, at: row.index, to: $0, expected: row.stop)
                            } controls: {
                                StationOrderHandle(name: row.stop.station, position: position,
                                                   canMoveUp: row.canMoveUp, canMoveDown: row.canMoveDown) {
                                    workspace.moveStop(in: train.id, from: row.index, by: $0)
                                }
                                Button(role: .destructive) { workspace.removeStop(from: train.id, at: row.index) } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("移除\(row.stop.station)")
                            }
                            .id(TimetableDraftIdentity(trainID: train.id, index: row.index, station: row.stop.station))
                            .modifier(StationOrderDropTarget(position: position, workspace: workspace,
                                                            autoscroll: stationOrderAutoscroll))
                        }
                        ExistingStationPicker(title:"添加经停站",current:"添加经停站",stations:workspace.existingStationNames) { workspace.addStop(to:train.id,station:$0) }
                    }
                    Section("区间运行统计") {
                        let metrics = TrainMetrics.intervals(for: train, railways: workspace.document.railways, periodHours: workspace.document.options.periodHours, paths: workspace.document.paths, maxPassedStations: workspace.document.options.maxPassedStations, bindings: workspace.bindingResult)
                        if metrics.isEmpty { Text("时刻表至少需要两个车站").foregroundStyle(.secondary) }
                        ForEach(metrics) { metric in
                            HStack {
                                Text("\(metric.from) → \(metric.to)")
                                Spacer()
                                Text("\(metric.runtimeSeconds / 60)分\(metric.runtimeSeconds % 60)秒")
                                if let distance = metric.distance { Text(String(format: "%.1f km", distance)).foregroundStyle(.secondary) }
                                if let speed = metric.speed { Text(String(format: "%.0f km/h", speed)).foregroundStyle(.secondary) }
                            }.font(.caption)
                        }
                    }
                    Section("标签") { TagEditor(tags: train.tags, trainID: train.id, workspace: workspace) }
                }
            }
            .formStyle(.grouped)
            .onChange(of: workspace.windowState.batchInspectorFocusRequest) { _, _ in
                scroll.scrollTo("inspector-batch", anchor: .top)
            }
        }
        .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        .onChange(of:workspace.windowState.inspectorFocusRequest) { _,_ in numberFocused=true }
    }
}

private struct InspectorBatchTrainRow: View {
    var workspace: DiagramWorkspace
    let train: Train
    @State private var draft: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField("车次", text: Binding(get: { draft ?? train.number }, set: {
                    draft = $0
                    error = nil
                }))
                .accessibilityLabel("编辑车次 \(train.number)")
                .onSubmit(rename)
                if let draft, draft != train.number {
                    Button("应用", action: rename).buttonStyle(.bordered)
                }
            }
            Text(train.summary).font(.caption).foregroundStyle(.secondary)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func rename() {
        guard let draft else { return }
        let number = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        workspace.updateTrainPresentation(id: train.id, number: number)
        if workspace.document.trains.first(where: { $0.id == train.id })?.number == number {
            self.draft = nil
            error = nil
        } else {
            error = workspace.status
        }
    }
}

private struct TrainInspectorActions: View {
    @Bindable var workspace: DiagramWorkspace
    let train: Train
    @State private var pendingDeletion: InspectorDeletionRequest?

    private func actionLabel(_ title: String) -> some View {
        Text(title)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func unavailable(_ reason: String) -> some View {
        Text(reason).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        Group {
            Section("列车编辑") {
                VStack(alignment: .leading, spacing: 10) {
                    Menu {
                        ForEach(Array(train.stops.dropLast().dropFirst().enumerated()), id: \.offset) { offset, stop in
                            Button("在 \(stop.station) 后拆分") { workspace.splitSelectedTrain(after: offset + 1) }
                        }
                    } label: { actionLabel("拆分车次") }
                    .disabled(train.stops.count < 3)
                    if train.stops.count < 3 { unavailable("拆分车次需要至少 3 个经停站。") }
                    Menu {
                        ForEach(workspace.document.trains.filter { $0.id != train.id }) { following in
                            Button("合并 \(following.number)") { workspace.mergeSelectedTrain(with: following.id) }
                        }
                    } label: { actionLabel("合并后续车次") }
                    .disabled(workspace.document.trains.count < 2)
                    Button { workspace.isIntervalExchangePresented = true } label: { actionLabel("区间换线…") }
                        .accessibilityLabel("区间换线")
                        .disabled(workspace.document.trains.count < 2)
                    if workspace.document.trains.count < 2 { unavailable("合并和区间换线需要至少 2 趟列车。") }
                }
            }
            Section("时刻处理") {
                VStack(alignment: .leading, spacing: 10) {
                    Menu {
                        Button("提前 5 分钟") { workspace.shiftSelectedTrain(by: -5) }
                        Button("延后 5 分钟") { workspace.shiftSelectedTrain(by: 5) }
                        Button("延后 30 分钟") { workspace.shiftSelectedTrain(by: 30) }
                        Divider()
                        Button("调整选定区间…") { workspace.isTimetableAdjustPresented = true }
                    } label: { actionLabel("时刻平移") }
                    Menu {
                        Button("按方向标尺…") { workspace.windowState.isRulerInterpolationPresented = true }
                        Button("当前线路") { workspace.interpolateSelectedTrain() }
                        Button("所有相关线路") { workspace.interpolateSelectedTrainGlobally() }
                    } label: { actionLabel("时刻插值") }
                    Button { workspace.removeDuplicateStopsFromSelectedTrain() } label: { actionLabel("清理连续重复站") }
                        .accessibilityLabel("清理连续重复站")
                }
            }
            Section("运行图工具") {
                VStack(alignment: .leading, spacing: 10) {
                    let paintOptions=workspace.paintRulerOptions(on:workspace.activeRailway)
                    let usable=paintOptions.filter{$0.materialize(on:workspace.activeRailway) != nil}
                    if usable.isEmpty {
                        Button { workspace.greedyPlanSelectedTrain() } label: { actionLabel("贪心排图") }
                            .accessibilityLabel("贪心排图")
                            .disabled(true)
                        unavailable("贪心排图需要有效标尺；拟合附加未知时可在自动排图中输入。")
                    } else {
                        Menu {
                            ForEach(usable) { option in
                                Button(option.label) { if let ruler=option.materialize(on:workspace.activeRailway) {workspace.greedyPlanSelectedTrain(using:ruler)} }
                            }
                        } label: { actionLabel("贪心排图") }
                        Menu {
                            ForEach(usable) { option in
                                Button(option.label) { if let ruler=option.materialize(on:workspace.activeRailway) {workspace.applyRuler(ruler,to:train.id)} }
                            }
                        } label: { actionLabel("按标尺生成") }
                    }
                }
            }
            Section("危险操作") {
                Button(role: .destructive) {
                    pendingDeletion = InspectorDeletionRequest(workspace: workspace)
                } label: { Label { actionLabel("删除列车…") } icon: { Image(systemName: "trash") } }
                .foregroundStyle(.red)
                .accessibilityLabel("删除列车")
                .help("确认后才删除当前列车；可通过撤销恢复。")
                .alert("删除列车？", isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ), presenting: pendingDeletion) { request in
                    Button("取消", role: .cancel) { pendingDeletion = nil }
                    Button("删除列车", role: .destructive) {
                        request.confirm(in: workspace)
                        pendingDeletion = nil
                    }
                } message: { request in
                    Text("将删除“\(request.trainNumber)”及其时刻表。此操作可以撤销。")
                }
            }
        }
        .buttonStyle(.bordered)
    }
}

private struct TimetableDraftIdentity: Hashable {
    let trainID: Train.ID
    let index: Int
    let station: String
}

private struct TimetableStopEditor<Controls: View>: View {
    let stop: TimetableStop
    let periodHours: Int
    let stations: [String]
    let onUpdate: (TimetableStop) -> Void
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ExistingStationPicker(title:"车站",current:stop.station,stations:stations) { value in
                    var updated=stop; updated.station=value; onUpdate(updated)
                }
                controls()
            }
            HStack {
                TrainClockDraftField(title: "到达", time: stop.arrivalTime, periodHours: periodHours) {
                    var updated = stop; updated.arrivalTime = stop.arrivalTime.replacingClock($0); onUpdate(updated)
                }
                TrainClockDraftField(title: "出发", time: stop.departureTime, periodHours: periodHours) {
                    var updated = stop; updated.departureTime = stop.departureTime.replacingClock($0); onUpdate(updated)
                }
            }
            HStack {
                Button("到→发") { var updated = stop; TrainOperations.copyArrivalToDeparture(&updated); onUpdate(updated) }.buttonStyle(.borderless)
                    .disabled(stop.arrivalTime.clock?.isValid(periodHours: periodHours) != true)
                Button("发→到") { var updated = stop; TrainOperations.copyDepartureToArrival(&updated); onUpdate(updated) }.buttonStyle(.borderless)
                    .disabled(stop.departureTime.clock?.isValid(periodHours: periodHours) != true)
            }.font(.caption)
            HStack {
                Toggle("办理业务", isOn: binding(\.business)).toggleStyle(.checkbox)
                TextField("股道", text: binding(\.track)).textFieldStyle(.roundedBorder)
            }
            TextField("备注", text: binding(\.note)).textFieldStyle(.roundedBorder)
        }
    }

    private func binding(_ keyPath: WritableKeyPath<TimetableStop, String>) -> Binding<String> {
        Binding(get: { stop[keyPath: keyPath] }, set: { value in
            var updated = stop; updated[keyPath: keyPath] = value; onUpdate(updated)
        })
    }

    private func binding(_ keyPath: WritableKeyPath<TimetableStop, Bool>) -> Binding<Bool> {
        Binding(get: { stop[keyPath: keyPath] }, set: { value in
            var updated = stop; updated[keyPath: keyPath] = value; onUpdate(updated)
        })
    }

}

private struct TrainClockDraftField: View {
    let title: String
    let time: RecordedTrainTime
    let periodHours: Int
    let onCommit: (TrainTimeValue) -> Void
    @State private var draft = ""
    @State private var invalidDraft = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(title + (time.isInvalid ? "（原文非法）" : time.status == .unknown ? "（未知）" : ""), text: $draft)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(title + "时刻")
                .focused($focused)
                .onAppear { draft = time.displayText }
                .onChange(of: time) { _, new in draft = new.displayText; invalidDraft = false }
                .onChange(of: focused) { old, new in if old && !new { commit() } }
                .onSubmit { commit() }
                .onExitCommand { draft = time.displayText; invalidDraft = false }
            if invalidDraft { Text("请输入周期内 HH:mm[:ss]，分秒为 00–59").font(.caption2).foregroundStyle(.red) }
            else if time.isInvalid { Text("非法原文已保留；修改后替换").font(.caption2).foregroundStyle(.orange) }
        }
    }
    private func commit() {
        guard draft != time.displayText else { return }
        guard let value = QETRCTimeCompatibility.parseEditor(draft, periodHours: periodHours) else { invalidDraft = true; return }
        invalidDraft = false
        onCommit(value)
    }
}

private struct TagEditor: View {
    let tags: [String]
    let trainID: Train.ID
    @Bindable var workspace: DiagramWorkspace
    @State private var newTag = ""

    var body: some View {
        ForEach(tags, id: \.self) { tag in
            HStack { Text(tag); Spacer(); Button(role: .destructive) { workspace.removeTag(tag, from: trainID) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless) }
        }
        HStack {
            TextField("新标签", text: $newTag)
            Button("添加") { workspace.addTag(newTag, to: trainID); newTag = "" }
        }
    }
}

private struct TagDefinitionsView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("新标签") {
                    HStack {
                        TextField("标签名称", text: $newName)
                        Button("创建") { workspace.createTagDefinition(newName); newName = "" }
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Section("标签目录") {
                    ForEach(workspace.document.tagDefinitions) { definition in
                        TagDefinitionRow(definition: definition, workspace: workspace)
                    }
                }
            }
            .navigationTitle("列车标签")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .frame(minWidth: 480, minHeight: 340)
    }
}

private struct TagDefinitionRow: View {
    let definition: TrainTagDefinition
    @Bindable var workspace: DiagramWorkspace
    @State private var name: String
    @State private var note: String

    init(definition: TrainTagDefinition, workspace: DiagramWorkspace) {
        self.definition = definition
        self.workspace = workspace
        _name = State(initialValue: definition.name)
        _note = State(initialValue: definition.note)
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField("名称", text: $name)
                Button("更名") { workspace.renameTagDefinition(definition.name, to: name) }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name == definition.name)
                Button("删除", role: .destructive) { workspace.deleteTagDefinition(definition.name) }
            }
            HStack {
                TextField("备注", text: $note)
                Button("保存备注") { workspace.setTagNote(definition.name, note: note) }
                    .disabled(note == definition.note)
            }
        }
    }
}

private struct SavedFilterEditorView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var selectedName: String?
    @State private var draft = SavedTrainFilter(name: "")

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                VStack {
                    List(selection: $selectedName) {
                        ForEach(workspace.document.savedFilters) { filter in
                            Text(filter.name).tag(filter.name)
                        }
                    }
                    Button("新建筛选器") { selectedName = nil; draft = SavedTrainFilter(name: "") }
                        .padding(.bottom, 8)
                }
                .frame(width: 180)
                Divider()
                Form {
                    Section("基本信息") {
                        TextField("名称", text: $draft.name)
                        TextField("备注", text: $draft.note)
                        Toggle("只选已显示列车", isOn: $draft.showOnly)
                        Toggle("反选结果", isOn: $draft.useInverse)
                        Picker("客货属性", selection: $draft.passengerType) {
                            Text("不限").tag(1); Text("货运").tag(0); Text("客运").tag(2)
                        }
                    }
                    Section("车次与类型") {
                        Toggle("限制类型", isOn: $draft.useType)
                        TextField("类型名称（每行一个）", text: lines(\.types), axis: .vertical)
                        Toggle("包含车次正则（或条件）", isOn: $draft.useInclude)
                        TextField("包含正则（每行一个）", text: lines(\.includes), axis: .vertical)
                        Toggle("排除车次正则", isOn: $draft.useExclude)
                        TextField("排除正则（每行一个）", text: lines(\.excludes), axis: .vertical)
                    }
                    Section("线路与车站") {
                        Toggle("限制交路", isOn: $draft.useRouting)
                        TextField("交路名称（每行一个）", text: lines(\.routings), axis: .vertical)
                        Toggle("包含无交路列车", isOn: $draft.selectNoRouting)
                        Toggle("限制始发站", isOn: $draft.useStarting)
                        TextField("始发站正则（每行一个）", text: lines(\.startings), axis: .vertical)
                        Toggle("限制终到站", isOn: $draft.useTerminal)
                        TextField("终到站正则（每行一个）", text: lines(\.terminals), axis: .vertical)
                    }
                    Section("标签") {
                        Toggle("必须包含标签", isOn: $draft.useIncludeTag)
                        TextField("包含标签（每行一个）", text: lines(\.includeTags), axis: .vertical)
                        Toggle("排除标签", isOn: $draft.useExcludeTag)
                        TextField("排除标签（每行一个）", text: lines(\.excludeTags), axis: .vertical)
                    }
                    HStack {
                        Button("保存") {
                            workspace.saveTrainFilter(draft.cleanedEditorLists(), replacing: selectedName)
                            selectedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("应用到运行图") { workspace.applyTrainFilter(draft.cleanedEditorLists()) }
                            .disabled(draft.name.isEmpty)
                        if let selectedName {
                            Button("删除", role: .destructive) {
                                workspace.deleteTrainFilter(selectedName)
                                self.selectedName = nil
                                draft = SavedTrainFilter(name: "")
                            }
                        }
                    }
                }
                .frame(minWidth: 480)
            }
            .navigationTitle("预设列车筛选器")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .frame(minWidth: 700, minHeight: 540)
        .onChange(of: selectedName) { _, name in
            if let name, let filter = workspace.document.savedFilters.first(where: { $0.name == name }) { draft = filter }
        }
    }

    private func lines(_ keyPath: WritableKeyPath<SavedTrainFilter, [String]>) -> Binding<String> {
        Binding(get: { draft[keyPath: keyPath].joined(separator: "\n") }, set: { value in
            draft[keyPath: keyPath] = value.components(separatedBy: "\n")
        })
    }
}

private struct RouteFinderView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var start = ""
    @State private var end = ""

    private var stations: [String] { Array(Set(workspace.document.railways.flatMap(\.stations).map(\.name))).sorted() }
    private var route: NetworkRoute? { RailNetwork.shortestRoute(from: start, to: end, railways: workspace.document.railways) }

    var body: some View {
        NavigationStack {
            Form {
                Picker("起点", selection: $start) { ForEach(stations, id: \.self) { Text($0) } }
                Picker("终点", selection: $end) { ForEach(stations, id: \.self) { Text($0) } }
                if let route {
                    Section("计算结果") {
                        Text(route.stations.joined(separator: " → "))
                        LabeledContent("总里程", value: "\(String(format: "%.1f", route.distance)) km")
                        LabeledContent("经过线路", value: Array(Set(route.railways)).joined(separator: "、"))
                        Button("保存为列车径路") { workspace.addPath(from: route) }
                    }
                } else if !start.isEmpty && !end.isEmpty {
                    ContentUnavailableView("未找到可达径路", systemImage: "point.3.filled.connected.trianglepath.dotted")
                }
            }
            .navigationTitle("路网寻径")
            .onAppear { if start.isEmpty { start = stations.first ?? "" }; if end.isEmpty { end = stations.dropFirst().first ?? start } }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .frame(minWidth: 460, minHeight: 330)
    }
}

private struct DiagramComparisonView: View {
    let results: [TimetableDifference]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if results.isEmpty { ContentUnavailableView("运行图一致", systemImage: "checkmark.seal", description: Text("按车次、基本信息和逐站时刻比较，未发现差异。")) }
                ForEach(results) { difference in
                    Label {
                        VStack(alignment: .leading, spacing: 3) { Text("\(difference.kind.rawValue) · \(difference.train)").fontWeight(.medium); Text(difference.detail).font(.caption).foregroundStyle(.secondary) }
                    } icon: { Image(systemName: difference.kind == .changed ? "arrow.left.arrow.right" : difference.kind == .added ? "plus.circle" : "minus.circle").foregroundStyle(difference.kind == .changed ? .orange : .accentColor) }
                }
            }
            .navigationTitle("运行图对比")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }.frame(minWidth: 620, minHeight: 420)
    }
}

private struct RoutingEditorView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var parsingRoutingIndex: Int?

    var body: some View {
        NavigationStack {
            List {
                Section("交路") {
                    ForEach(workspace.document.routings.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { TextField("交路名称", text: Binding(get: { workspace.document.routings[index].name }, set: { workspace.updateRoutingMetadata(at: index, name: $0) })); Button(role: .destructive) { workspace.removeRouting(at: index) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless) }
                            HStack {
                                TextField("车型", text: Binding(get: { workspace.document.routings[index].model }, set: { workspace.updateRoutingMetadata(at: index, model: $0) }))
                                TextField("担当", text: Binding(get: { workspace.document.routings[index].owner }, set: { workspace.updateRoutingMetadata(at: index, owner: $0) }))
                            }
                            if workspace.document.routings[index].entries.isEmpty {
                                Text("尚未编组列车").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text(workspace.document.routings[index].entries.map(\.trainNumber).joined(separator: " → "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            DisclosureGroup("编组明细") {
                                ForEach(workspace.document.routings[index].entries.indices, id: \.self) { entryIndex in
                                    let entry = workspace.document.routings[index].entries[entryIndex]
                                    HStack {
                                        if entry.virtual {
                                            TextField("虚拟车次", text: Binding(get: { workspace.document.routings[index].entries[entryIndex].trainNumber },
                                                                            set: { workspace.updateRoutingEntry(routingIndex: index, entryIndex: entryIndex, trainNumber: $0) }))
                                            TextField("始发站", text: Binding(get: { workspace.document.routings[index].entries[entryIndex].startStation },
                                                                           set: { workspace.updateRoutingEntry(routingIndex: index, entryIndex: entryIndex, startStation: $0) }))
                                            TextField("终到站", text: Binding(get: { workspace.document.routings[index].entries[entryIndex].endStation },
                                                                           set: { workspace.updateRoutingEntry(routingIndex: index, entryIndex: entryIndex, endStation: $0) }))
                                        } else {
                                            Text(entry.trainNumber)
                                            Spacer()
                                        }
                                        Toggle("连接", isOn: Binding(get: { workspace.document.routings[index].entries[entryIndex].link },
                                                                   set: { workspace.updateRoutingEntry(routingIndex: index, entryIndex: entryIndex, link: $0) }))
                                            .toggleStyle(.checkbox)
                                        Button(role: .destructive) { workspace.removeRoutingEntry(routingIndex: index, entryIndex: entryIndex) } label: {
                                            Image(systemName: "minus.circle")
                                        }.buttonStyle(.borderless)
                                    }
                                }
                                Button("添加虚拟车次") { workspace.addVirtualRoutingEntry(to: index) }
                            }.font(.caption)
                            Menu("编组列车") {
                                ForEach(workspace.document.trains) { train in
                                    Button { workspace.toggleTrain(train.number, inRoutingAt: index) } label: {
                                        Label(train.number, systemImage: workspace.document.routings[index].entries.contains(where: { $0.trainNumber == train.number }) ? "checkmark" : "train.side.front.car")
                                    }
                                }
                            }
                            Menu("合并交路") {
                                ForEach(workspace.document.routings.indices.filter { $0 != index }, id: \.self) { sourceIndex in
                                    Button("合并 \(workspace.document.routings[sourceIndex].name) 到当前交路") {
                                        workspace.mergeRouting(targetIndex: index, sourceIndex: sourceIndex)
                                    }
                                }
                            }
                            .disabled(workspace.document.routings.count < 2)
                            Button("从文本解析") { parsingRoutingIndex = index }.font(.caption)
                            let mileage = RoutingMetrics.mileageRows(for: workspace.document.routings[index], trains: workspace.document.trains, railways: workspace.document.railways)
                            if !mileage.isEmpty {
                                Text(mileage.compactMap { row in row.distance.map { "\(row.train) \(String(format: "%.1f", $0)) km" } }.joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    Button { workspace.addRouting() } label: { Label("添加交路", systemImage: "plus") }
                }
                Section("列车径路") {
                    ForEach(workspace.document.paths.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("径路名称", text: Binding(get: { workspace.document.paths[index].name }, set: { workspace.updatePathMetadata(at: index, name: $0) }))
                                Text(TrainRailwayBinding.validate(path: workspace.document.paths[index], railways: workspace.document.railways).isValid ? "有效" : "无效").foregroundStyle(.secondary).help("由线路、站点和行别校验得到")
                                Button(role: .destructive) { workspace.removePath(at: index) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                            TextField("起点站", text: Binding(get: { workspace.document.paths[index].startStation }, set: { workspace.updatePathMetadata(at: index, startStation: $0) }))
                            ForEach(workspace.document.paths[index].segments.indices, id: \.self) { segmentIndex in
                                HStack {
                                    Picker("线路", selection: Binding(get: { workspace.document.paths[index].segments[segmentIndex].serializedRailwayName(in: workspace.document.railways) }, set: { workspace.updatePathSegment(pathIndex: index, segmentIndex: segmentIndex, railwayName: $0) })) {
                                        ForEach(workspace.document.railways) { Text($0.name).tag($0.name) }
                                    }.labelsHidden().frame(width: 130)
                                    TextField("终点站", text: Binding(get: { workspace.document.paths[index].segments[segmentIndex].endStation }, set: { workspace.updatePathSegment(pathIndex: index, segmentIndex: segmentIndex, endStation: $0) }))
                                    TextField("公里", value: Binding(get: { workspace.document.paths[index].segments[segmentIndex].mileage }, set: { workspace.updatePathSegment(pathIndex: index, segmentIndex: segmentIndex, mileage: $0) }), format: .number.precision(.fractionLength(1))).frame(width: 70)
                                    Button(role: .destructive) { workspace.removePathSegment(pathIndex: index, segmentIndex: segmentIndex) } label: { Image(systemName: "minus.circle") }
                                }
                            }
                            HStack {
                                Button("添加区段") { workspace.addPathSegment(to: index) }
                                Button("添加径路标尺") { workspace.addPathRuler(to: index) }
                                Button("创建副本") { workspace.duplicatePath(at: index) }
                                Button("创建反向径路") { workspace.addReversePath(for: index) }
                                    .disabled(workspace.document.paths[index].segments.isEmpty)
                            }
                            ForEach(workspace.document.paths[index].rulers.indices, id: \.self) { rulerIndex in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack { TextField("径路标尺名称", text: Binding(get: { workspace.document.paths[index].rulers[rulerIndex].name }, set: { workspace.updatePathRuler(pathIndex: index, rulerIndex: rulerIndex, name: $0) })); Button(role: .destructive) { workspace.removePathRuler(pathIndex: index, rulerIndex: rulerIndex) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless) }
                                    ForEach(workspace.document.paths[index].segments.indices, id: \.self) { segmentIndex in
                                        let segment = workspace.document.paths[index].segments[segmentIndex]
                                        let candidates = workspace.document.railways.first(where: { $0.id == segment.railwayReference.resolvedID(in: workspace.document.railways) })?.rulers.map(\.name) ?? []
                                        HStack {
                                            Text("第 \(segmentIndex + 1) 段 · \(segment.railwayName)").font(.caption).foregroundStyle(.secondary)
                                            Picker("标尺", selection: Binding(get: { workspace.document.paths[index].rulers[rulerIndex].rulerNames[segmentIndex] }, set: { workspace.updatePathRuler(pathIndex: index, rulerIndex: rulerIndex, segmentIndex: segmentIndex, rulerName: $0) })) {
                                                Text("未指定").tag("")
                                                ForEach(candidates, id: \.self) { Text($0).tag($0) }
                                            }.labelsHidden()
                                        }
                                    }
                                }.padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        Menu("分配列车") {
                            ForEach(workspace.document.trains) { train in
                                Button { workspace.toggleTrain(id: train.id, inPathAt: index) } label: {
                                    Label(train.number, systemImage: workspace.document.paths[index].resolvedTrainIDs(in: workspace.document.trains).contains(train.id) ? "checkmark" : "train.side.front.car")
                                }
                            }
                        }
                    }
                    Button { workspace.addPath() } label: { Label("添加径路", systemImage: "plus") }
                }
            }
            .navigationTitle("交路与径路")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("识别虚拟车次") { workspace.identifyRoutingEntries() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .sheet(isPresented: Binding(get: { parsingRoutingIndex != nil }, set: { if !$0 { parsingRoutingIndex = nil } })) {
                if let parsingRoutingIndex { RoutingTextParseView(workspace: workspace, routingIndex: parsingRoutingIndex) }
            }
        }
        .frame(minWidth: 520, minHeight: 440)
    }
}

private struct RoutingTextParseView: View {
    @Bindable var workspace: DiagramWorkspace
    let routingIndex: Int
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        NavigationStack {
            Form {
                Text("使用空格、逗号、分号或 → 分隔车次；不存在于当前运行图的车次将标记为虚拟车次。").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $text).font(.body.monospaced()).frame(minHeight: 160)
            }
            .navigationTitle("解析交路文本")
            .onAppear { text = workspace.document.routings[routingIndex].entries.map(\.trainNumber).joined(separator: " → ") }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("应用") { workspace.replaceRoutingEntries(at: routingIndex, text: text); dismiss() } }
            }
        }.frame(minWidth: 480, minHeight: 300)
    }
}

private struct TypeRulesView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if workspace.document.typeRules.isEmpty {
                    ContentUnavailableView("没有类型规则", systemImage: "list.number", description: Text("添加规则后，“自动判定列车类型”会按从上到下的顺序匹配车次。"))
                }
                ForEach(Array(workspace.document.typeRules.enumerated()), id: \.element.id) { index, rule in
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("类型名称", text: Binding(get: { rule.category }, set: { workspace.updateTypeRule(at: index, category: $0) }))
                        TextField("正则表达式", text: Binding(get: { rule.pattern }, set: { workspace.updateTypeRule(at: index, pattern: $0) }))
                            .fontDesign(.monospaced)
                        Picker("列车属性", selection: Binding(get: { rule.passenger }, set: { workspace.updateTypeRule(at: index, passenger: $0) })) {
                            Text("货运").tag(false); Text("客运").tag(true)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .onDelete { offsets in
                    for index in offsets.sorted(by: >) { workspace.removeTypeRule(at: index) }
                }
                .onMove(perform: workspace.moveTypeRule)
                Section("类型运行线样式") {
                    ForEach(workspace.typeStyleNames, id: \.self) { name in
                        let style = workspace.document.typeStyles[name] ?? workspace.document.typeStyles["default"] ?? TrainTypeStyle(colorHex: "#0000FF", lineStyle: 1, lineWidth: 1.5)
                        HStack {
                            Text(name == "default" ? "默认" : name).frame(minWidth: 90, alignment: .leading)
                            ColorPicker("颜色", selection: Binding(get: { Color(hex: style.colorHex) ?? .blue }, set: { workspace.updateTypeStyle(named: name, colorHex: $0.hexString) }), supportsOpacity: false).labelsHidden()
                            Picker("线型", selection: Binding(get: { style.lineStyle }, set: { workspace.updateTypeStyle(named: name, lineStyle: $0) })) {
                                Text("不绘制").tag(0); Text("实线").tag(1); Text("虚线").tag(2); Text("点线").tag(3); Text("点划线").tag(4); Text("双点划线").tag(5)
                            }.labelsHidden()
                            Stepper("线宽 \(style.lineWidth, specifier: "%.1f")", value: Binding(get: { style.lineWidth }, set: { workspace.updateTypeStyle(named: name, lineWidth: $0) }), in: 0...8, step: 0.25)
                                .labelsHidden()
                        }
                    }
                }
            }
            .navigationTitle("列车类型规则")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("添加规则", systemImage: "plus") { workspace.addTypeRule() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .frame(minWidth: 540, minHeight: 400)
    }
}

private struct PageEditorView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss

    private var pageName: Binding<String> {
        Binding(get: { workspace.activePage.name }, set: { workspace.updateActivePage(name: $0) })
    }
    private var pageNote: Binding<String> {
        Binding(get: { workspace.activePage.note }, set: { workspace.updateActivePage(note: $0) })
    }
    private var startHour: Binding<Int> {
        Binding(get: { workspace.activePage.startHour }, set: { workspace.updateActivePage(startHour: $0) })
    }
    private var endHour: Binding<Int> {
        Binding(get: { workspace.activePage.endHour }, set: { workspace.updateActivePage(endHour: $0) })
    }
    private var secondsPerPixel: Binding<Double> {
        Binding(get: { workspace.activePage.secondsPerPixel }, set: { workspace.updateActivePage(secondsPerPixel: $0) })
    }
    private var pixelsPerKilometer: Binding<Double> {
        Binding(get: { workspace.activePage.pixelsPerKilometer }, set: { workspace.updateActivePage(pixelsPerKilometer: $0) })
    }
    private var secondsPerPixelY: Binding<Double> {
        Binding(get: { workspace.activePage.secondsPerPixelY }, set: { workspace.updateActivePage(secondsPerPixelY: $0) })
    }
    private var minuteMarkGapPixels: Binding<Double> {
        Binding(get: { workspace.activePage.minuteMarkGapPixels }, set: { workspace.updateActivePage(minuteMarkGapPixels: $0) })
    }
    private var verticalLine: Binding<Double> {
        Binding(get: { workspace.activePage.minutesPerVerticalLine }, set: { workspace.updateActivePage(minutesPerVerticalLine: $0) })
    }
    private var verticalSecond: Binding<Double> {
        Binding(get: { workspace.activePage.minutesPerVerticalSecond }, set: { workspace.updateActivePage(minutesPerVerticalSecond: $0) })
    }
    private var verticalBold: Binding<Double> {
        Binding(get: { workspace.activePage.minutesPerVerticalBold }, set: { workspace.updateActivePage(minutesPerVerticalBold: $0) })
    }
    private var dashSecondLevelVerticalLines: Binding<Bool> {
        Binding(get: { workspace.activePage.dashSecondLevelVerticalLines }, set: { workspace.updateActivePage(dashSecondLevelVerticalLines: $0) })
    }
    private var defaultGridWidth: Binding<Double> {
        Binding(get: { workspace.activePage.defaultGridWidth }, set: { workspace.updateActivePage(defaultGridWidth: $0) })
    }
    private var boldGridWidth: Binding<Double> {
        Binding(get: { workspace.activePage.boldGridWidth }, set: { workspace.updateActivePage(boldGridWidth: $0) })
    }
    private var gridColor: Binding<Color> {
        Binding(get: { Color(hex: workspace.activePage.gridColorHex) ?? .secondary }, set: { workspace.updateActivePage(gridColorHex: $0.hexString) })
    }
    private var textColor: Binding<Color> {
        Binding(get: { Color(hex: workspace.activePage.textColorHex) ?? .primary }, set: { workspace.updateActivePage(textColorHex: $0.hexString) })
    }
    private var backgroundColor: Binding<Color> {
        Binding(get: { Color(hex: workspace.activePage.backgroundColorHex) ?? Color(nsColor: .textBackgroundColor) }, set: { workspace.updateActivePage(backgroundColorHex: $0.hexString) })
    }
    private var inverseColors: Binding<Bool> {
        Binding(get: { workspace.activePage.inverseColors }, set: { workspace.updateActivePage(inverseColors: $0) })
    }
    private var showLinkLines: Binding<Int> {
        Binding(get: { workspace.activePage.showLinkLines }, set: { workspace.updateActivePage(showLinkLines: $0) })
    }
    private var showNonLocalLinkLines: Binding<Bool> {
        Binding(get: { workspace.activePage.showNonLocalLinkLines }, set: { workspace.updateActivePage(showNonLocalLinkLines: $0) })
    }
    private var maxLinkLineDuration: Binding<Int> {
        Binding(get: { workspace.activePage.maxLinkLineDuration }, set: { workspace.updateActivePage(maxLinkLineDuration: $0) })
    }
    private var showRulerBar: Binding<Bool> {
        Binding(get: { workspace.activePage.showRulerBar }, set: { workspace.updateActivePage(showRulerBar: $0) })
    }
    private var showMileBar: Binding<Bool> {
        Binding(get: { workspace.activePage.showMileBar }, set: { workspace.updateActivePage(showMileBar: $0) })
    }
    private var showCountBar: Binding<Bool> {
        Binding(get: { workspace.activePage.showCountBar }, set: { workspace.updateActivePage(showCountBar: $0) })
    }
    private var avoidLabelOverlap: Binding<Bool> {
        Binding(get: { workspace.activePage.avoidLabelOverlap }, set: { workspace.updateActivePage(avoidLabelOverlap: $0) })
    }
    private var baseLabelHeight: Binding<Int> {
        Binding(get: { workspace.activePage.baseLabelHeight }, set: { workspace.updateActivePage(baseLabelHeight: $0) })
    }
    private var startLabelHeight: Binding<Int> {
        Binding(get: { workspace.activePage.startLabelHeight }, set: { workspace.updateActivePage(startLabelHeight: $0) })
    }
    private var endLabelHeight: Binding<Int> {
        Binding(get: { workspace.activePage.endLabelHeight }, set: { workspace.updateActivePage(endLabelHeight: $0) })
    }
    private var stepLabelHeight: Binding<Int> {
        Binding(get: { workspace.activePage.stepLabelHeight }, set: { workspace.updateActivePage(stepLabelHeight: $0) })
    }
    private var showLineInStation: Binding<Bool> {
        Binding(get: { workspace.activePage.showLineInStation }, set: { workspace.updateActivePage(showLineInStation: $0) })
    }
    private var showFullTrainName: Binding<Bool> {
        Binding(get: { workspace.activePage.showFullTrainName }, set: { workspace.updateActivePage(showFullTrainName: $0) })
    }
    private var showTimeMark: Binding<Int> {
        Binding(get: { workspace.activePage.showTimeMark }, set: { workspace.updateActivePage(showTimeMark: $0) })
    }
    private var showStationLevel: Binding<Int> {
        Binding(get: { workspace.activePage.showStationLevel }, set: { workspace.updateActivePage(showStationLevel: $0) })
    }
    private var boldLineLevel: Binding<Int> {
        Binding(get: { workspace.activePage.boldLineLevel }, set: { workspace.updateActivePage(boldLineLevel: $0) })
    }
    private var maxPassedStations: Binding<Int> {
        Binding(get: { workspace.document.options.maxPassedStations }, set: { workspace.updateOptions(maxPassedStations: $0) })
    }
    private var periodHours: Binding<Int> {
        Binding(get: { workspace.document.options.periodHours }, set: { workspace.updateOptions(periodHours: $0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("页面") {
                    TextField("名称", text: pageName)
                    Stepper("起始时刻：\(workspace.activePage.startHour):00", value: startHour, in: 0...23)
                    Stepper("结束时刻：\(workspace.activePage.endHour):00", value: endHour, in: 1...24)
                    Stepper("横向比例：\(workspace.activePage.secondsPerPixel, specifier: "%.1f") 秒／像素", value: secondsPerPixel, in: 5...120, step: 1)
                    Stepper("纵向比例：\(workspace.activePage.pixelsPerKilometer, specifier: "%.1f") 像素／公里", value: pixelsPerKilometer, in: 0.1...100, step: 0.5)
                    Stepper("标尺纵向比例：\(workspace.activePage.secondsPerPixelY, specifier: "%.1f") 秒／像素", value: secondsPerPixelY, in: 0.1...120, step: 1)
                    Stepper("分钟标注间距：\(workspace.activePage.minuteMarkGapPixels, specifier: "%.0f") 像素", value: minuteMarkGapPixels, in: 20...1000, step: 10)
                    Stepper("顶部留白：\(workspace.activePage.margins.up) 像素", value: Binding(get: { workspace.activePage.margins.up }, set: { value in
                        var margins = workspace.activePage.margins
                        margins.up = value
                        workspace.updateActivePageMargins(margins)
                    }), in: 0...500, step: 5)
                    Stepper("底部留白：\(workspace.activePage.margins.down) 像素", value: Binding(get: { workspace.activePage.margins.down }, set: { value in
                        var margins = workspace.activePage.margins
                        margins.down = value
                        workspace.updateActivePageMargins(margins)
                    }), in: 0...500, step: 5)
                    Stepper("线路间距：\(workspace.activePage.margins.gapBetweenRailways) 像素", value: Binding(get: { workspace.activePage.margins.gapBetweenRailways }, set: { value in
                        var margins = workspace.activePage.margins
                        margins.gapBetweenRailways = value
                        workspace.updateActivePageMargins(margins)
                    }), in: 0...500, step: 5)
                    Stepper("纵线间隔：\(workspace.activePage.minutesPerVerticalLine, specifier: "%.0f") 分钟", value: verticalLine, in: 1...60, step: 1)
                    Stepper("次级纵线：\(workspace.activePage.minutesPerVerticalSecond, specifier: "%.0f") 分钟", value: verticalSecond, in: 1...60, step: 1)
                    Stepper("加粗纵线：\(workspace.activePage.minutesPerVerticalBold, specifier: "%.0f") 分钟", value: verticalBold, in: 1...60, step: 1)
                    Toggle("次级纵线使用虚线", isOn: dashSecondLevelVerticalLines)
                    Stepper("普通网格线宽：\(workspace.activePage.defaultGridWidth, specifier: "%.1f")", value: defaultGridWidth, in: 0.1...10, step: 0.1)
                    Stepper("加粗网格线宽：\(workspace.activePage.boldGridWidth, specifier: "%.1f")", value: boldGridWidth, in: 0.1...10, step: 0.1)
                    ColorPicker("网格颜色", selection: gridColor, supportsOpacity: false)
                    ColorPicker("文字颜色", selection: textColor, supportsOpacity: false)
                    ColorPicker("背景颜色", selection: backgroundColor, supportsOpacity: false)
                    Toggle("反色显示", isOn: inverseColors)
                    Toggle("显示排图标尺栏", isOn: showRulerBar)
                    Toggle("显示里程栏", isOn: showMileBar)
                    Toggle("显示客货对数栏", isOn: showCountBar)
                    Toggle("车次标签自动避让", isOn: avoidLabelOverlap)
                    Stepper("始发标签高度：\(workspace.activePage.startLabelHeight)", value: startLabelHeight, in: 0...80)
                    Stepper("终到标签高度：\(workspace.activePage.endLabelHeight)", value: endLabelHeight, in: 0...80)
                    Stepper("标签基础高度：\(workspace.activePage.baseLabelHeight)", value: baseLabelHeight, in: 0...80)
                    Stepper("标签递增高度：\(workspace.activePage.stepLabelHeight)", value: stepLabelHeight, in: 0...80)
                    Picker("车次标签颜色", selection: Binding(get: { workspace.activePage.trainLabelColor }, set: { workspace.updateActivePage(trainLabelColor: $0) })) {
                        Text("随运行线").tag(0)
                        Text("随页面文字").tag(1)
                    }
                    Picker("车次标记样式", selection: Binding(get: { workspace.activePage.trainNameMarkStyle }, set: { workspace.updateActivePage(trainNameMarkStyle: $0) })) {
                        Text("端点标签").tag(0)
                        Text("交路接续线").tag(1)
                    }
                    Toggle("终点显示车次", isOn: Binding(get: { workspace.activePage.showEndTrainName }, set: { workspace.updateActivePage(showEndTrainName: $0) }))
                    Toggle("隐藏始发标签", isOn: Binding(get: { workspace.activePage.hideStartLabelStarting }, set: { workspace.updateActivePage(hideStartLabelStarting: $0) }))
                    Toggle("隐藏非始发标签", isOn: Binding(get: { workspace.activePage.hideStartLabelNonStarting }, set: { workspace.updateActivePage(hideStartLabelNonStarting: $0) }))
                    Toggle("隐藏终到标签", isOn: Binding(get: { workspace.activePage.hideEndLabelTerminal }, set: { workspace.updateActivePage(hideEndLabelTerminal: $0) }))
                    Toggle("隐藏非终到标签", isOn: Binding(get: { workspace.activePage.hideEndLabelNonTerminal }, set: { workspace.updateActivePage(hideEndLabelNonTerminal: $0) }))
                    Toggle("隐藏交路接续末端标签", isOn: Binding(get: { workspace.activePage.hideEndLabelLink }, set: { workspace.updateActivePage(hideEndLabelLink: $0) }))
                    Toggle("显示站内停时线", isOn: showLineInStation)
                    Toggle("显示完整车次", isOn: showFullTrainName)
                    Picker("交路接续线", selection: showLinkLines) {
                        Text("不显示").tag(0); Text("仅选中列车").tag(1); Text("始终显示").tag(2)
                    }
                    Toggle("允许跨线路接续", isOn: showNonLocalLinkLines)
                        .disabled(workspace.activePage.showLinkLines == 0)
                    Stepper("最长接续时间：\(workspace.activePage.maxLinkLineDuration == 0 ? "不限" : "\(workspace.activePage.maxLinkLineDuration) 分钟")", value: maxLinkLineDuration, in: 0...1_440, step: 5)
                        .disabled(workspace.activePage.showLinkLines == 0)
                    Picker("接续线标签", selection: Binding(get: { workspace.activePage.linkLineLabelType }, set: { workspace.updateActivePage(linkLineLabelType: $0) })) {
                        Text("不显示").tag(0); Text("后续车次").tag(1); Text("交路名称").tag(2)
                    }
                    .disabled(workspace.activePage.showLinkLines == 0)
                    Picker("接续线颜色", selection: Binding(get: { workspace.activePage.linkLineColor }, set: { workspace.updateActivePage(linkLineColor: $0) })) {
                        Text("随运行线").tag(0); Text("随页面文字").tag(1)
                    }
                    .disabled(workspace.activePage.showLinkLines == 0)
                    Toggle("接续线浮动避让", isOn: Binding(get: { workspace.activePage.floatingLinkLine }, set: { workspace.updateActivePage(floatingLinkLine: $0) }))
                        .disabled(workspace.activePage.showLinkLines == 0)
                    Stepper("接续线基础高度：\(workspace.activePage.baseLinkHeight)", value: Binding(get: { workspace.activePage.baseLinkHeight }, set: { workspace.updateActivePage(baseLinkHeight: $0) }), in: 0...80)
                        .disabled(workspace.activePage.showLinkLines == 0 || !workspace.activePage.floatingLinkLine)
                    Stepper("接续线层间距：\(workspace.activePage.stepLinkHeight)", value: Binding(get: { workspace.activePage.stepLinkHeight }, set: { workspace.updateActivePage(stepLinkHeight: $0) }), in: 0...80)
                        .disabled(workspace.activePage.showLinkLines == 0 || !workspace.activePage.floatingLinkLine)
                    Picker("停站时刻", selection: showTimeMark) {
                        Text("不显示").tag(0); Text("仅选中列车").tag(1); Text("全部列车").tag(2)
                    }
                    Picker("秒数标记", selection: Binding(get: { workspace.activePage.secondRoundOption }, set: { workspace.updateActivePage(secondRoundOption: $0) })) {
                        Text("30 秒进位").tag(0); Text("直接截断").tag(1)
                    }
                    .disabled(workspace.activePage.showTimeMark == 0)
                    Stepper("显示车站等级：\(workspace.activePage.showStationLevel)", value: showStationLevel, in: 1...9)
                    Stepper("加粗站线等级：\(workspace.activePage.boldLineLevel)", value: boldLineLevel, in: 1...9)
                    TextEditor(text: pageNote)
                        .font(.body)
                        .frame(minHeight: 72)
                        .overlay(alignment: .topLeading) {
                            if workspace.activePage.note.isEmpty {
                                Text("页面说明（可选）").foregroundStyle(.tertiary).padding(8).allowsHitTesting(false)
                            }
                        }
                    Button("创建当前页面副本") { workspace.duplicateActivePage() }
                    Button("将显示设置应用到所有页面") { workspace.applyActivePageDisplaySettingsToAllPages() }
                        .disabled(workspace.document.pages.count <= 1)
                    Button("删除当前页面", role: .destructive) { workspace.removeActivePage() }.disabled(workspace.document.pages.count <= 1)
                }
                Section("显示线路") {
                    ForEach(workspace.document.railways) { railway in
                        Toggle(railway.name, isOn: Binding(get: { workspace.activePage.railwayNames.contains(railway.name) }, set: { enabled in
                            workspace.setRailway(railway.name, includedInActivePage: enabled)
                        }))
                        .disabled(workspace.activePage.railwayNames.contains(railway.name) && workspace.activePage.railwayNames.count <= 1)
                    }
                }
                if !workspace.trainCategories.isEmpty {
                    Section("页面显示的列车类型") {
                        ForEach(workspace.trainCategories, id: \.self) { category in
                            Toggle(category, isOn: Binding(
                                get: { !workspace.activePage.hiddenCategories.contains(category) },
                                set: { workspace.setCategory(category, hiddenOnActivePage: !$0) }
                            ))
                        }
                        Text("此设置写入当前运行图页面；隐藏类型不会参与画布命中检测或 PNG/PDF 导出。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("运行图选项") {
                    Stepper(workspace.document.options.maxPassedStations < 0 ? "自动绑定：关闭" : "最大通过站数：\(workspace.document.options.maxPassedStations)", value: maxPassedStations, in: -1...20)
                    Stepper("运行周期：\(workspace.document.options.periodHours) 小时", value: periodHours, in: 1...72)
                    Text("设为 -1 可关闭无径路列车的自动绑定；周期用于跨日时刻与天窗冲突。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("运行图页面")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("新建页面") { workspace.addPage() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .frame(minWidth: 420, minHeight: 380)
    }
}

private struct RailwayEditorView: View {
    @State private var stationOrderAutoscroll = StationOrderAutoscroll()
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var rulerIndex: Int?
    @State private var showingSpeedRuler = false
    @State private var showingSmartRuler = false
    @State private var showingJoinRailway = false
    @State private var joinRailwayName = ""
    @State private var joinBefore = false
    @State private var joinReverseCurrent = false

    var body: some View {
        let intervals = RailwayTrackGroup.rows(workspace.activeRailway.stations)
        NavigationStack {
            List {
                Section("线路") {
                    TextField("线路名称", text: Binding(
                        get: { workspace.activeRailway.name },
                        set: { workspace.renameActiveRailway(to: $0) }
                    ))
                    LabeledContent("车站数量", value: "\(workspace.activeRailway.stations.count)")
                    RailwayTrackSummary(workspace: workspace, intervals: intervals)
                }
                Section("车站") {
                    HStack {
                        Text("车站作业权限").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Menu("全线统一设置") {
                            Button("全线允许会让") { workspace.setStationOperationPolicies(railwayID:workspace.activeRailway.id,meeting:true,overtaking:nil) }
                            Button("全线禁止会让") { workspace.setStationOperationPolicies(railwayID:workspace.activeRailway.id,meeting:false,overtaking:nil) }
                            Divider()
                            Button("全线允许超越") { workspace.setStationOperationPolicies(railwayID:workspace.activeRailway.id,meeting:nil,overtaking:true) }
                            Button("全线禁止超越") { workspace.setStationOperationPolicies(railwayID:workspace.activeRailway.id,meeting:nil,overtaking:false) }
                        }.accessibilityLabel("全线车站作业权限")
                    }
                    ForEach(workspace.document.railways[workspace.activeRailwayIndex].stations.indices, id: \.self) { index in
                        let position = StationOrderPosition(workspace: workspace, ownerID: workspace.activeRailway.id,
                                                            list: .railway, index: index)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("站名", text: Binding(
                                    get: { workspace.document.railways[workspace.activeRailwayIndex].stations[index].name },
                                    set: { workspace.renameStation(at: index, to: $0) }
                                ))
                                StationMileageField(workspace: workspace, index: index)
                                StationOrderHandle(name: workspace.activeRailway.stations[index].name, position: position,
                                                   canMoveUp: index > 0, canMoveDown: index + 1 < workspace.activeRailway.stations.count,
                                                   railwayStation: workspace.activeRailway.stations[index]) {
                                    workspace.moveStation(from: index, by: $0)
                                }
                                Button(role: .destructive) { workspace.removeStation(at: index) } label: { Image(systemName: "minus.circle") }
                            }
                            .buttonStyle(.borderless)
                            HStack {
                                TextField("股道（; 分隔）", text: Binding(get: { workspace.activeRailway.stations[index].tracks.joined(separator: ";") }, set: { workspace.updateStation(at: index, tracks: $0.split(separator: ";").map(String.init).filter { !$0.isEmpty }) }))
                                Toggle("客运", isOn: Binding(get: { workspace.activeRailway.stations[index].passenger ?? true }, set: { workspace.updateStation(at: index, passenger: $0) })).toggleStyle(.checkbox)
                                Toggle("货运", isOn: Binding(get: { workspace.activeRailway.stations[index].freight ?? true }, set: { workspace.updateStation(at: index, freight: $0) })).toggleStyle(.checkbox)
                                Picker("方向", selection: Binding(get: { workspace.activeRailway.stations[index].direction ?? 3 }, set: { workspace.updateStation(at: index, direction: $0) })) {
                                    Text("不通过").tag(0); Text("下行").tag(1); Text("上行").tag(2); Text("上下行").tag(3)
                                }.labelsHidden().frame(width: 76)
                            }.font(.caption)
                            HStack {
                                Stepper("等级 \(workspace.activeRailway.stations[index].level ?? 4)", value: Binding(get: { workspace.activeRailway.stations[index].level ?? 4 }, set: { workspace.updateStation(at: index, level: $0) }), in: 1...9)

                                Toggle("显示", isOn: Binding(get: { workspace.activeRailway.stations[index].visible ?? true }, set: { workspace.updateStation(at: index, visible: $0) })).toggleStyle(.checkbox)
                            }.font(.caption)
                            HStack {
                                Toggle("允许会让",isOn:Binding(
                                    get:{workspace.activeRailway.stations[index].allowsMeeting},
                                    set:{workspace.setStationOperationPolicy(railwayID:workspace.activeRailway.id,stationName:workspace.activeRailway.stations[index].name,meeting:$0,overtaking:nil)}))
                                    .accessibilityLabel("\(workspace.activeRailway.stations[index].name) 允许会让")
                                Toggle("允许超越",isOn:Binding(
                                    get:{workspace.activeRailway.stations[index].allowsOvertaking},
                                    set:{workspace.setStationOperationPolicy(railwayID:workspace.activeRailway.id,stationName:workspace.activeRailway.stations[index].name,meeting:nil,overtaking:$0)}))
                                    .accessibilityLabel("\(workspace.activeRailway.stations[index].name) 允许超越")
                                Spacer()
                            }.font(.caption).toggleStyle(.checkbox)
                            if let group = intervals[index] {
                                IntervalTrackPicker(workspace: workspace, index: index, group: group)
                            }
                        }
                        .padding(.vertical, 4)
                        .modifier(StationOrderDropTarget(position: position, workspace: workspace,
                                                            autoscroll: stationOrderAutoscroll))
                    }
                    Button { workspace.addStation() } label: { Label("添加车站", systemImage: "plus") }
                }
                Section("标尺") {
                    Picker("排图标尺", selection: Binding(get: { workspace.activeRailway.ordinateRulerName ?? "" }, set: { workspace.setActiveOrdinateRuler($0.isEmpty ? nil : $0) })) {
                        Text("按公里").tag("")
                        ForEach(workspace.activeRailway.rulers) { ruler in
                            Text(ruler.name).tag(ruler.name)
                        }
                    }
                    ForEach(workspace.activeRailway.rulers.indices, id: \.self) { index in
                        Button { rulerIndex = index } label: { LabeledContent(workspace.activeRailway.rulers[index].name, value: "\(workspace.activeRailway.rulers[index].intervals.count) 区间") }
                    }
                    Button { workspace.addRuler() } label: { Label("添加标尺", systemImage: "plus") }
                    Button { showingSmartRuler = true } label: { Label("智能标尺推定…", systemImage: "wand.and.stars") }
                        .disabled(workspace.document.trains.isEmpty)
                    Button { showingSpeedRuler = true } label: { Label("按速度生成标尺", systemImage: "speedometer") }
                }

            }
            .navigationTitle("线路编辑")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("添加线路") { workspace.addRailway() } }
                ToolbarItem(placement: .primaryAction) { Button("创建基线副本") { workspace.duplicateActiveRailway() } }
                ToolbarItem(placement: .primaryAction) { Button("反排线路") { workspace.reverseActiveRailway() } }
                ToolbarItem(placement: .primaryAction) { Button("拼接线路") { showingJoinRailway = true } }
                ToolbarItem(placement: .destructiveAction) { Button("删除当前线路", role: .destructive) { workspace.removeActiveRailway() }.disabled(workspace.document.railways.count <= 1) }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .sheet(isPresented: Binding(get: { rulerIndex != nil }, set: { if !$0 { rulerIndex = nil } })) {
                if let rulerIndex { RulerDetailEditor(workspace: workspace, rulerIndex: rulerIndex) }
            }
            .sheet(isPresented: $showingSpeedRuler) { SpeedRulerView(workspace: workspace) }
            .sheet(isPresented: $showingSmartRuler) { SmartRulerView(workspace: workspace) }
            .sheet(isPresented: $showingJoinRailway) {
                NavigationStack {
                    Form {
                        Picker("选择线路", selection: $joinRailwayName) {
                            ForEach(workspace.document.railways.filter { $0.name != workspace.activeRailway.name }) { railway in
                                Text(railway.name).tag(railway.name)
                            }
                        }
                        Picker("连接顺序", selection: $joinBefore) {
                            Text("置于本线之后").tag(false)
                            Text("置于本线之前").tag(true)
                        }
                        Toggle("反排当前线路", isOn: $joinReverseCurrent)
                        Text("与 Qt 一致：拼接仅更新当前线路基线站表；标尺与天窗保留当前线路数据，被选线路不会删除。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .navigationTitle("拼接线路")
                    .onAppear { if joinRailwayName.isEmpty || joinRailwayName == workspace.activeRailway.name { joinRailwayName = workspace.document.railways.first(where: { $0.name != workspace.activeRailway.name })?.name ?? "" } }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { showingJoinRailway = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("拼接") { if workspace.joinActiveRailway(with: joinRailwayName, placingSourceBefore: joinBefore, reverseCurrent: joinReverseCurrent) { showingJoinRailway = false } }.disabled(joinRailwayName.isEmpty) }
                    }
                }.frame(minWidth: 380, minHeight: 240)
            }
        }
        .frame(minWidth: 560, minHeight: 520)
    }

}

private struct SpeedRulerView: View {
    @Bindable var workspace: DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var speed = 120.0
    @State private var startAllowance = 0
    @State private var stopAllowance = 0

    var body: some View {
        NavigationStack {
            Form {
                Text("根据相邻车站的里程差和目标速度自动计算区间运行秒数。")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("速度（km/h）", value: $speed, format: .number.precision(.fractionLength(1)))
                Stepper("起步附加：\(startAllowance) 秒", value: $startAllowance, in: 0...3_600, step: 10)
                Stepper("停车附加：\(stopAllowance) 秒", value: $stopAllowance, in: 0...3_600, step: 10)
            }
            .navigationTitle("按速度生成标尺")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("生成") { workspace.addRulerFromSpeed(speedKPH: speed, startAllowance: startAllowance, stopAllowance: stopAllowance); dismiss() }.disabled(speed <= 0) }
            }
        }.frame(minWidth: 360, minHeight: 250)
    }
}

private struct RulerDetailEditor: View {
    @Bindable var workspace: DiagramWorkspace
    let rulerIndex: Int
    @Environment(\.dismiss) private var dismiss
    @State private var mergeOverwrite = false

    private var rulerName: Binding<String> {
        Binding(get: { workspace.activeRailway.rulers[rulerIndex].name },
                set: { workspace.updateRuler(at: rulerIndex, name: $0) })
    }

    private var rulerDifferent: Binding<Bool> {
        Binding(get: { workspace.activeRailway.rulers[rulerIndex].different },
                set: { workspace.updateRuler(at: rulerIndex, different: $0) })
    }

    private func intervalBinding<Value>(at index: Int,
                                        _ keyPath: WritableKeyPath<RulerInterval, Value>) -> Binding<Value> {
        Binding(get: { workspace.activeRailway.rulers[rulerIndex].intervals[index][keyPath: keyPath] },
                set: { value in
                    var interval = workspace.activeRailway.rulers[rulerIndex].intervals[index]
                    interval[keyPath: keyPath] = value
                    workspace.updateRulerInterval(rulerIndex: rulerIndex, intervalIndex: index, to: interval)
                })
    }

    var body: some View {
        NavigationStack {
            List {
                Section("标尺") {
                    TextField("名称", text: rulerName)
                    Toggle("上下行数据不同", isOn: rulerDifferent)
                    Text("关闭时，上行缺失的区间数据沿用对应下行数据。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("合并数据") {
                    Toggle("源数据覆盖当前非零值", isOn: $mergeOverwrite)
                    Menu("从其他标尺合并") {
                        ForEach(workspace.activeRailway.rulers.indices.filter { $0 != rulerIndex }, id: \.self) { sourceIndex in
                            Button(workspace.activeRailway.rulers[sourceIndex].name) { workspace.mergeRuler(targetIndex: rulerIndex, sourceIndex: sourceIndex, overwrite: mergeOverwrite) }
                        }
                    }
                    .disabled(workspace.activeRailway.rulers.count < 2)
                    Text("默认仅补齐运行、起步或停车附加时分为 0 的字段。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("区间（运行、起步、停车均为秒）") {
                    ForEach(workspace.document.railways[workspace.activeRailwayIndex].rulers[rulerIndex].intervals.indices, id: \.self) { index in
                        HStack {
                            TextField("发站", text: intervalBinding(at: index, \.from))
                            TextField("到站", text: intervalBinding(at: index, \.to))
                            TextField("运行", value: intervalBinding(at: index, \.runtime), format: .number).frame(width: 58)
                            TextField("起", value: intervalBinding(at: index, \.startAllowance), format: .number).frame(width: 44)
                            TextField("停", value: intervalBinding(at: index, \.stopAllowance), format: .number).frame(width: 44)
                            Button(role: .destructive) { workspace.removeRulerInterval(rulerIndex: rulerIndex, intervalIndex: index) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button { workspace.addRulerInterval(at: rulerIndex) } label: { Label("添加区间", systemImage: "plus") }
                }
            }
            .navigationTitle("编辑标尺")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("创建副本") { workspace.duplicateRuler(at: rulerIndex) } }
                ToolbarItem(placement: .destructiveAction) { Button("删除标尺", role: .destructive) { workspace.removeRuler(at: rulerIndex); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .frame(minWidth: 690, minHeight: 420)
    }
}

/// The dedicated menu entry edits only the active page's chosen railway.
/// All existing window settings, manual creation and train-line selection
/// stay together; the main line editor no longer duplicates this content.
private struct ForbidEditorView:View {
    let workspace:DiagramWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var showingForbidGap=false

    var body:some View {
        NavigationStack {
            List {
                Section("当前线路") {Text(workspace.activeRailway.name)}
                Section("天窗") {
                    ForEach(["综合维修", "综合施工"], id: \.self) { name in
                        let settings = workspace.activeRailway.forbidSettings[name] ?? ForbidDisplaySettings()
                        DisclosureGroup(name) {
                            Toggle("旧版天窗上下行分别设置（关闭则双向共用）", isOn: Binding(get: { settings.different }, set: { workspace.updateForbidDisplaySettings(named: name, different: $0) }))
                            Toggle("显示下行天窗", isOn: Binding(get: { settings.downShow }, set: { workspace.updateForbidDisplaySettings(named: name, downShow: $0) }))
                            Toggle("显示上行天窗", isOn: Binding(get: { settings.upShow }, set: { workspace.updateForbidDisplaySettings(named: name, upShow: $0) }))
                                .disabled(!settings.different && !workspace.activeRailway.forbids.contains(where:{$0.name==name && $0.fourClock != nil}))
                        }
                    }
                    if workspace.activeRailway.forbids.isEmpty { Text("当前线路未设置天窗").foregroundStyle(.secondary) }
                    if workspace.activeRailway.forbids.contains(where:{$0.fourClock != nil || $0.unknownFourClockPayload != nil}) {
                        Text("四时刻为新版Mac扩展；旧版仅能读取保守矩形，部分整周期配置不兼容。请勿用旧版排图。").font(.caption).foregroundStyle(.orange)
                    }
                    ForEach(workspace.document.railways[workspace.activeRailwayIndex].forbids.indices, id: \.self) { index in
                        ForbidEditor(forbid: workspace.document.railways[workspace.activeRailwayIndex].forbids[index],railway:workspace.activeRailway,periodHours:workspace.document.options.periodHours) {
                            workspace.updateForbid(at: index, to: $0)
                        } onRemove: {
                            workspace.removeForbid(at: index)
                        }
                    }
                    Button { workspace.addForbid() } label: { Label("手动输入天窗", systemImage: "plus") }
                    Button { showingForbidGap=true } label: { Label("按两条运行线设置天窗…",systemImage:"line.diagonal") }
                        .disabled(workspace.document.trains.isEmpty)
                }
            }
            .navigationTitle("天窗编辑")
            .toolbar {
                ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}
            }
            .sheet(isPresented:$showingForbidGap){ForbidGapView(workspace:workspace)}
        }.frame(minWidth:620,minHeight:480)
    }
}

private struct ForbidEditor: View {
    let forbid: ForbidWindow
    let railway: Railway
    let periodHours:Int
    let onUpdate:(ForbidWindow)->Void
    let onRemove:()->Void
    @State private var fs=""
    @State private var fe=""
    @State private var ts=""
    @State private var te=""
    @State private var message=""
    @State private var rulerID:UUID?
    @State private var terminalCycle:Int64?
    private var period:Int64 {TrainTimeCalculations.periodSeconds(periodHours) ?? 86400}
    private func display(_ seconds:Int64)->String {TrainTimeCalculations.display(FourClockEnvelope.modulo(seconds,period))}
    private func parse(_ text:String)->Int64? {
        let parts=text.split(separator:":",omittingEmptySubsequences:false)
        guard (2...3).contains(parts.count),let hour=Int64(parts[0]),let minute=Int64(parts[1]),
              hour>=0,hour<Int64(periodHours),(0..<60).contains(minute) else{return nil}
        let sec=parts.count==3 ? Int64(parts[2]):0
        guard let sec,(0..<60).contains(sec) else{return nil}
        return hour*3600+minute*60+sec
    }
    private func reload() {
        fs=display(forbid.fourClock?.fromStart ?? Int64(forbid.start)*60)
        fe=display(forbid.fourClock?.fromEnd ?? Int64(forbid.end)*60)
        if let e=forbid.fourClock,!e.rectangular {ts=display(e.toStart);te=display(e.toEnd);terminalCycle=FourClockEnvelope.floorDiv(e.toStart,e.period)}
        else {ts="";te="";terminalCycle=nil}
        if !railway.rulers.contains(where:{$0.id==rulerID}) {rulerID=railway.rulers.first?.id}
        message=""
    }
    private func edit(_ keyPath:WritableKeyPath<ForbidWindow,String>)->Binding<String> {
        Binding(get:{forbid[keyPath:keyPath]},set:{var updated=forbid;updated[keyPath:keyPath]=$0;onUpdate(updated)})
    }
    private func envelope()->FourClockEnvelope? {
        guard let a=parse(fs),let b=parse(fe),let c=parse(ts.isEmpty ? fs:ts),let d=parse(te.isEmpty ? fe:te) else{return nil}
        return FourClockEnvelope.manual(a,b,c,d,period:period,toStartCycle:ts.isEmpty ? nil:terminalCycle)
    }
    private func apply() {
        guard TrainTimeCalculations.periodSeconds(periodHours) != nil,let e=envelope(),!e.empty,let fallback=e.conservativeQt else{message="时刻不合法、边界不清或旧格式无法安全保存。";return}
        guard let from=TrainRailwayBinding.stationIndex(named:forbid.from,on:railway),let to=TrainRailwayBinding.stationIndex(named:forbid.to,on:railway),from != to,
              e.rectangular || RailwayLeg.chain(railway.stations,down:from<to).contains(RailwayLeg(from:from,to:to)) else{message="斜天窗只能设置在实际相邻区间";return}
        var updated=forbid
        if forbid.fourClock == e || (forbid.fourClock == nil && e.rectangular && e.fromStart == Int64(forbid.start)*60 && e.fromEnd % period == Int64(forbid.end)*60) {return}
        updated.sharedLegacy = forbid.sharedLegacy || (forbid.fourClock == nil && railway.forbidSettings[forbid.name]?.different == false)
        updated.fourClock=e;updated.start=Int(fallback.begin/60);updated.end=Int(fallback.end/60)
        onUpdate(updated);message="已更新时刻（尚未保存）"
    }
    private func infer() {
        guard let a=parse(fs),let b=parse(fe),let r=railway.rulers.first(where:{$0.id==rulerID}) else{message="请先选择标尺并输入起端时刻";return}
        let matched=r.intervals.filter{$0.from==forbid.from && $0.to==forbid.to}
        let rows=matched.isEmpty && !r.different ? r.intervals.filter{$0.from==forbid.to && $0.to==forbid.from}:matched
        guard rows.count==1,let row=rows.first,row.runtime>0,Int64(row.runtime)<period else{message="没有唯一有效的通通标尺";return}
        ts=display(a+Int64(row.runtime));te=display(b+Int64(row.runtime));terminalCycle=FourClockEnvelope.floorDiv(a+Int64(row.runtime),period);message="已按通通时分推定，可继续编辑"
    }
    var body:some View {
        VStack(alignment:.leading) {
            HStack {Picker("类别",selection:edit(\.name)){Text("综合维修").tag("综合维修");Text("综合施工").tag("综合施工")}.disabled(forbid.unknownFourClockPayload != nil);Button(role:.destructive,action:onRemove){Image(systemName:"minus.circle")}.buttonStyle(.borderless)}
            HStack {
                TextField("发站",text:edit(\.from));TextField("到站",text:edit(\.to))
                if let i=TrainRailwayBinding.stationIndex(named:forbid.from,on:railway),let j=TrainRailwayBinding.stationIndex(named:forbid.to,on:railway),i != j {
                    let shared=forbid.sharedLegacy || RulerDepartureAdvice.isSingle(railway,from:i,to:j) || (forbid.fourClock==nil && railway.forbidSettings[forbid.name]?.different==false)
                    Text(shared ? "双向":(i<j ? "下行":"上行")).foregroundStyle(.secondary)
                    Button("反向"){var updated=forbid;updated.from=forbid.to;updated.to=forbid.from;updated.fourClock=forbid.fourClock?.reversed();onUpdate(updated)}.disabled(shared)
                }
            }.disabled(forbid.unknownFourClockPayload != nil)
            if forbid.unknownFourClockPayload != nil {Text("未知四时刻格式，数据已保留；无法编辑。").foregroundStyle(.orange)}
            else {
                HStack {Text("起端");TextField("开始",text:$fs);TextField("结束",text:$fe)}
                HStack {Text("终端");TextField(fs,text:$ts);TextField(fe,text:$te)}
                HStack {
                    Button("同步终端"){ts="";te="";terminalCycle=nil}
                    Picker("终端跨期",selection:$terminalCycle) {
                        Text("自动").tag(Int64?.none);Text("上周期").tag(Optional(Int64(-1)));Text("同周期").tag(Optional(Int64(0)));Text("下周期").tag(Optional(Int64(1)))
                    }.disabled(ts.isEmpty)
                    Picker("标尺",selection:$rulerID){Text("请选择").tag(UUID?.none);ForEach(railway.rulers){Text($0.name).tag(Optional($0.id))}}
                    Button("按标尺推定",action:infer)
                    Button("应用时刻",action:apply)
                }
                if !message.isEmpty {Text(message).font(.caption).foregroundStyle(.secondary)}
            }
        }.onAppear(perform:reload).onChange(of:forbid){reload()}
    }
}

private struct AnalysisView: View {
    let document: DiagramDocument
    let railway: Railway
    let bindings: DocumentBindingResult
    let lineCheck: RunningLineMonitor
    let session: DocumentSession
    let onExportPairCSV: ([IntervalPairCount], String, Bool) -> Void
    let onStationPolicy: (UUID, String, Bool?, Bool?) -> Void
    let onHeadwayRules:(UUID,RailwayHeadwayRules?)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var trackingInput = "180"
    @State private var clearanceInput = "120"
    @State private var headwayFeedback = ""
    @State private var sectionKilometer = 0.0
    @State private var selectedStation = ""
    @State private var sectionDirection: EventDirection?
    @State private var stationDirection: EventDirection?
    @State private var stationActivity: StationActivity?
    @State private var pairAsSource = true
    @State private var pairPassengerStationsOnly = false
    @State private var pairFreightStationsOnly = false
    @State private var pairBusinessOnly = false
    @State private var pairStopOnly = false
    @State private var pairCategory = ""
    private var intervalCounts: [IntervalCount] {
        DiagramAnalysis.intervalCounts(on: railway, trains: document.trains, paths: document.paths,
                                       allRailways: document.railways,
                                       maxPassedStations: document.options.maxPassedStations, bindings: bindings)
    }
    private var intervalPairCounts: [IntervalPairCount] {
        DiagramAnalysis.intervalPairCounts(on: railway, trains: document.trains,
                                           centerStation: selectedStation, asSource: pairAsSource,
                                           passengerStationsOnly: pairPassengerStationsOnly,
                                           freightStationsOnly: pairFreightStationsOnly,
                                           businessOnly: pairBusinessOnly, stopOnly: pairStopOnly,
                                           category: pairCategory.isEmpty ? nil : pairCategory,
                                           paths: document.paths, allRailways: document.railways,
                                           maxPassedStations: document.options.maxPassedStations,
                                           periodHours: document.options.periodHours, bindings: bindings)
    }
    private func directionPicker(_ direction: Binding<EventDirection?>) -> some View {
        Picker("行别", selection: direction) {
            Text("全部").tag(EventDirection?.none)
            Text("下行").tag(EventDirection.down as EventDirection?)
            Text("上行").tag(EventDirection.up as EventDirection?)
        }.pickerStyle(.segmented)
    }

    private var sectionPane: some View {
        let events = DiagramAnalysis.sectionEvents(on: railway, trains: document.trains, at: sectionKilometer,
            periodHours: document.options.periodHours, bindings: bindings, direction: sectionDirection)
        return VStack(spacing: 10) {
            HStack {
                Text("断面里程")
                Slider(value: $sectionKilometer, in: sectionRange)
                Text(String(format: "%.1f km", sectionKilometer)).monospacedDigit()
            }.padding(.horizontal)
            HStack {
                directionPicker($sectionDirection)
                Text("\(events.count) 条").monospacedDigit().foregroundStyle(.secondary)
            }.padding(.horizontal)
            List(events) { event in
                HStack {
                    Text(event.direction.title).foregroundStyle(.secondary)
                    Text(event.train).fontWeight(.medium)
                    Text("\(event.from) → \(event.to)").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(TrainTimeCalculations.display(event.departureSeconds)) – \(TrainTimeCalculations.display(event.arrivalSeconds))").monospacedDigit()
                }
            }.overlay { if events.isEmpty { Text("该断面暂无符合条件的事件").foregroundStyle(.secondary) } }
        }
    }

    private var stationPane: some View {
        let events = DiagramAnalysis.stationEvents(on: railway, trains: document.trains, station: selectedStation,
            periodHours: document.options.periodHours, bindings: bindings, mode: .traffic,
            direction: stationDirection, activity: stationActivity)
        return VStack(spacing: 10) {
            HStack {
                Picker("车站", selection: $selectedStation) {
                    ForEach(railway.stations) { Text($0.name).tag($0.name) }
                }
                Text("\(events.count) 条").monospacedDigit().foregroundStyle(.secondary)
            }.padding(.horizontal)
            if let station = session.document.railways.first(where: { $0.id == railway.id })?.stations.first(where: { $0.name == selectedStation }) {
                HStack(spacing: 20) {
                    Toggle("允许会让", isOn: Binding(get: { session.document.railways.first(where:{$0.id==railway.id})?.stations.first(where:{$0.name==selectedStation})?.allowsMeeting ?? station.allowsMeeting }, set: { onStationPolicy(railway.id, selectedStation, $0, nil) }))
                    Toggle("允许超越", isOn: Binding(get: { session.document.railways.first(where:{$0.id==railway.id})?.stations.first(where:{$0.name==selectedStation})?.allowsOvertaking ?? station.allowsOvertaking }, set: { onStationPolicy(railway.id, selectedStation, nil, $0) }))
                    Spacer()
                }.toggleStyle(.checkbox).padding(.horizontal)
                Text("会让指单线接续的对向列车在站交会；超越指同向列车在站改变先后顺序。关闭后限制自动排图。").font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }
            HStack(spacing: 16) {
                directionPicker($stationDirection)
                Picker("事件", selection: $stationActivity) {
                    Text("全部").tag(StationActivity?.none)
                    Text("到达").tag(StationActivity.arrival as StationActivity?)
                    Text("出发").tag(StationActivity.departure as StationActivity?)
                    Text("通过").tag(StationActivity.pass as StationActivity?)
                }.pickerStyle(.segmented)
            }.padding(.horizontal)
            List(events) { event in
                HStack {
                    Text(event.direction.title).foregroundStyle(.secondary)
                    Text(event.train).fontWeight(.medium)
                    Text(event.kind).foregroundStyle(.secondary)
                    Spacer()
                    Text(TrainTimeCalculations.display(event.timeSeconds)).monospacedDigit()
                }
            }.overlay { if events.isEmpty { Text("该站暂无符合条件的事件").foregroundStyle(.secondary) } }
        }
    }

    private var sectionRange: ClosedRange<Double> {
        let first = railway.stations.first?.kilometer ?? 0
        let last = railway.stations.last?.kilometer ?? 1
        return min(first, last)...max(first, last == first ? first + 1 : last)
    }

    private var intervalPairPane: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("查询车站", selection: $selectedStation) {
                    ForEach(railway.stations) { Text($0.name).tag($0.name) }
                }
                Picker("查询方式", selection: $pairAsSource) {
                    Text("作为出发站").tag(true)
                    Text("作为到达站").tag(false)
                }
            }
            HStack {
                Toggle("仅办客车站", isOn: $pairPassengerStationsOnly)
                Toggle("仅办货车站", isOn: $pairFreightStationsOnly)
                Toggle("仅营业车次", isOn: $pairBusinessOnly)
                Toggle("仅停车车次", isOn: $pairStopOnly)
            }.toggleStyle(.checkbox)
            Picker("列车类型", selection: $pairCategory) {
                Text("全部类型").tag("")
                ForEach(Array(Set(document.trains.map(\.category))).sorted(), id: \.self) { Text($0).tag($0) }
            }
            Text("两端都须有图定时刻；跨越但未列入时刻表的车站不参与此查询。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("导出 CSV…") {
                    onExportPairCSV(intervalPairCounts, selectedStation, pairAsSource)
                }
            }
            List(intervalPairCounts) { row in
                DisclosureGroup {
                    if row.trains.isEmpty { Text("没有符合条件的列车").foregroundStyle(.secondary) }
                    ForEach(Array(row.trains.enumerated()), id: \.offset) { _, train in
                        HStack {
                            Text(train.number)
                            Spacer()
                            Text("\(TrainTimeCalculations.display(train.departureSeconds)) → \(TrainTimeCalculations.display(train.arrivalSeconds))\(train.dayOffset > 0 ? " +\(train.dayOffset)周期" : "")")
                                .monospacedDigit()
                        }.textSelection(.enabled)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Text(row.station); Spacer(); Text("\(row.total) 列").monospacedDigit() }
                        Text("始发 \(row.startCount) · 终到 \(row.endCount) · 始发终到 \(row.startEndCount)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.padding(.horizontal)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("诊断").tag(0); Text("断面对数").tag(1); Text("区间对数").tag(2); Text("断面事件").tag(3); Text("车站事件").tag(4)
                }.pickerStyle(.segmented).padding()
                if tab == 0 {
                    let currentRail=session.document.railways.first(where:{$0.id==railway.id}) ?? railway
                    let configured=DiagramAnalysis.configuredHeadwayConflicts(in:session.document,railway:currentRail)
                    let oldConflicts=DiagramAnalysis.conflicts(in:document,bindings:bindings)
                    let conflicts=(configured ?? []) + oldConflicts.filter{$0.kind == .forbid}
                    let issues = DiagramAnalysis.validate(document)
                    List {
                        Section("运行图概览") {
                            LabeledContent("列车", value: "\(document.trains.filter(\.visible).count) / \(document.trains.count)")
                            LabeledContent("车站", value: "\(document.railway.stations.count)")
                            LabeledContent("间隔冲突", value: "\(conflicts.count)")
                        }
                        RunningLineDiagnosis(report: lineCheck.result(session))
                        Section("线路间隔规则") {
                            let effective=currentRail.headwayRules ?? .legacyDiagnostic
                            Text("当前：最小追踪间隔 \(effective.trackingSeconds) 秒、最小车站间隔 \(effective.stationClearanceSeconds) 秒（与自动排图同步）")
                            HStack {
                                Text("最小追踪间隔")
                                TextField("秒",text:$trackingInput).textFieldStyle(.roundedBorder).frame(width:65)
                                Text("秒 · 最小车站间隔")
                                TextField("秒",text:$clearanceInput).textFieldStyle(.roundedBorder).frame(width:65)
                                Text("秒")
                            }
                            HStack {
                                Button("高密度地铁 90/30") {trackingInput="90";clearanceInput="30";onHeadwayRules(railway.id,.highDensityMetro);headwayFeedback=""}
                                Button("应用") {
                                    if let tracking=Int64(trackingInput),let clearance=Int64(clearanceInput) {
                                        let rules=RailwayHeadwayRules(trackingSeconds:tracking,stationClearanceSeconds:clearance)
                                        if rules.valid {onHeadwayRules(railway.id,rules);headwayFeedback=""}
                                        else{headwayFeedback="两项间隔各须为 1–3600 秒。"}
                                    }else{headwayFeedback="请输入整数秒。"}
                                }
                                Button("恢复旧规则") {onHeadwayRules(railway.id,nil);trackingInput="180";clearanceInput="120";headwayFeedback=""}
                            }
                            if !headwayFeedback.isEmpty {Text(headwayFeedback).foregroundStyle(.red)}
                            Text("分项规则只作运行图规划预警；双线对向交会不视为同向追踪。车站净间隔小于用户设置值时触发红色警报；同样用于连续运行线缓冲。").font(.caption).foregroundStyle(.secondary)
                        }
                        Section("间隔与占用冲突") {
                            if configured == nil {
                                Text("线路事件数据不完整，不能核查分项间隔。").foregroundStyle(.orange)
                            } else if conflicts.isEmpty {
                                ContentUnavailableView("未发现间隔或占用冲突", systemImage: "checkmark.seal", description: Text(configured == nil ? "按旧版间隔规则检查。":"按本线路分项规则检查。"))
                            } else {
                                ForEach(conflicts) { conflict in
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(conflict.location).fontWeight(.medium)
                                            if configured != nil && conflict.stationGapAlarm {Label("最小车站间隔警报",systemImage:"exclamationmark.octagon.fill").font(.caption.bold()).foregroundStyle(.red)}
                                            else if configured != nil && conflict.kind != .forbid {Text("间隔约束未满足").font(.caption).foregroundStyle(.orange)}
                                        }
                                        Text(conflict.message).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        Section("数据诊断") {
                            if issues.isEmpty { Label("未发现数据问题", systemImage: "checkmark.circle").foregroundStyle(.green) }
                            ForEach(issues) { issue in
                                Label { VStack(alignment: .leading) { Text(issue.subject); Text(issue.message).font(.caption).foregroundStyle(.secondary) } }
                                icon: { Image(systemName: issue.severity == .error ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill").foregroundStyle(issue.severity == .error ? .red : .orange) }
                            }
                        }
                    }
                } else if tab == 1 {
                    List(intervalCounts) { row in
                        HStack { Text("\(row.direction) · \(row.from) → \(row.to)"); Spacer(); Text("\(row.total) 列").monospacedDigit() }
                            .overlay(alignment: .bottomLeading) { Text(row.byCategory.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).offset(y: 13) }
                            .padding(.bottom, 12)
                    }
                } else if tab == 2 {
                    intervalPairPane
                } else if tab == 3 {
                    sectionPane
                } else {
                    stationPane
                }
            }
            .navigationTitle("运行图分析")
            .onAppear {
                sectionKilometer = railway.stations.first?.kilometer ?? 0
                selectedStation = railway.stations.first?.name ?? ""
                syncHeadwayInputs()
            }
            .onChange(of:session.document.railways.first(where:{$0.id==railway.id})?.headwayRules) { syncHeadwayInputs() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .frame(minWidth: 560, minHeight: 480)
    }

    private func syncHeadwayInputs() {
        let rule=session.document.railways.first(where:{$0.id==railway.id})?.headwayRules ?? .legacyDiagnostic
        trackingInput=String(rule.trackingSeconds)
        clearanceInput=String(rule.stationClearanceSeconds)
        headwayFeedback=""
    }

    private func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
}
