import SwiftUI

private struct DiagramWorkspaceFocusKey: FocusedValueKey {
    typealias Value = DiagramWorkspace
}

private extension FocusedValues {
    var diagramWorkspace: DiagramWorkspace? {
        get { self[DiagramWorkspaceFocusKey.self] }
        set { self[DiagramWorkspaceFocusKey.self] = newValue }
    }
}

private struct DiagramWindow: View {
    @Environment(\.openWindow) private var openWindow
    @State private var workspace = DiagramWorkspace(document: .preview)

    var body: some View {
        WorkspaceView(workspace: workspace)
            .background(WindowLifecycleAttachment(
                shouldClose: { DocumentWindowLifecycleController.shared.shouldClose($0) },
                confirmClose: { DocumentWindowLifecycleController.shared.confirmCloseAfterOriginal($0) }
            ).frame(width: 0, height: 0))
            .background(RegistryWindowAttachment(workspace: workspace).frame(width: 0, height: 0))
            .frame(minWidth: 1_120, minHeight: 720)
            .focusedSceneValue(\.diagramWorkspace, workspace)
            .onAppear {
                let action = openWindow
                ApplicationFileOpenRouter.shared.createWindow = { action(id: "diagram") }
            }
    }
}

@main
struct QETRCMacApp: App {
    @NSApplicationDelegateAdaptor(ApplicationLifecycleBridge.self) private var lifecycleDelegate
    var body: some Scene {
        WindowGroup(id: "diagram") {
            DiagramWindow()
        }
        // Native file-open routing explicitly creates/activates the target.
        // Do not let SwiftUI also create an unbound external-event window.
        .handlesExternalEvents(matching: [])
        .commands { WorkspaceCommands(); E0LifecycleProbeCommands() }
    }
}

private struct WorkspaceCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.diagramWorkspace) private var workspace

    private func view(_ action:DiagramViewportAction) {workspace?.windowState.viewportRequest = .init(action:action)}
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建运行图") { openWindow(id: "diagram") }
                .keyboardShortcut("n")
            Button("打开运行图…") { workspace?.isImporting = true }
                .keyboardShortcut("o")
                .disabled(workspace == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("保存") { workspace?.save() }.keyboardShortcut("s").disabled(workspace == nil)
            Button("另存为…") { workspace?.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(workspace == nil)
        }
        CommandGroup(after: .newItem) {
            Button("关闭窗口") {
                NSApp.sendAction(#selector(NSWindow.performClose(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("w")
        }
        CommandGroup(after: .saveItem) {
            Menu("导入") {
                Button("导入 TRC 运行图…") { workspace?.isImporting = true }
                Button("从运行图导入线路…") { workspace?.importRailways() }
                Button("从运行图导入列车…") { workspace?.importTrainsFromDiagram() }
                Button("导入列车时刻表 CSV…") { workspace?.importTimetableCSV() }
                Button("导入列车基本信息 CSV…") { workspace?.importTrainInfoCSV() }
                Button("批量导入列车 TRF…") { workspace?.importTRF() }
                Button("导入线路车站 CSV…") { workspace?.importStationCSV() }
                Button("导入标尺 CSV…") { workspace?.importRulerCSV() }
            }
            Menu("导出") {
                Button("导出列车时刻表 CSV…") { workspace?.exportTimetableCSV() }
                Button("导出列车基本信息 CSV…") { workspace?.exportTrainInfoCSV() }
                Button("导出线路车站 CSV…") { workspace?.exportStationCSV() }
                Button("导出列车事件表 CSV…") { workspace?.exportEventCSV() }
                Button("导出断面对数表 CSV…") { workspace?.exportIntervalCountCSV() }
                Button("导出当前标尺 CSV…") { workspace?.exportRulerCSV() }
                Divider()
                Button("导出当前运行图页面…") { workspace?.exportActivePage() }
                Button("导出当前线路运行图…") { workspace?.exportActiveRailway() }
                Button("导出 TRC 运行图…") { workspace?.exportTRC() }
                Menu("导出完整页面") {
                    Button("PNG 图片…") { workspace?.exportDiagramPNG(scope:.fullPage) }
                    Button("向量 PDF…") { workspace?.exportDiagramPDF(scope:.fullPage) }
                    Button("分页向量 PDF（每页4小时）…") { workspace?.exportPagedDiagramPDF() }
                }
                Menu("导出当前视图") {
                    Button("PNG 图片…") { workspace?.exportDiagramPNG(scope:.currentView) }
                    Button("向量 PDF…") { workspace?.exportDiagramPDF(scope:.currentView) }
                }
            }
        }
        CommandGroup(replacing: .printItem) {
            Button("打印完整页面…") { workspace?.printDiagram() }.keyboardShortcut("p").disabled(workspace == nil)
            Button("分页打印完整页面…") { workspace?.printDiagram(pagination:.tileVertically) }.disabled(workspace == nil)
            Button("打印当前视图…") { workspace?.printDiagram(scope:.currentView) }.disabled(workspace == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("撤销") { workspace?.undo() }.keyboardShortcut("z").disabled(workspace == nil)
            Button("重做") { workspace?.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(workspace == nil)
        }
        CommandMenu("视图") {
            Button("整体放大") {view(.zoom(.page,1.1))}.keyboardShortcut("+",modifiers:.command)
            Button("整体缩小") {view(.zoom(.page,1/1.1))}.keyboardShortcut("-",modifiers:.command)
            Button("恢复100%") {view(.reset)}.keyboardShortcut("0",modifiers:.command)
            Button("适应窗口") {view(.fit)}.keyboardShortcut("9",modifiers:.command)
            Button("聚焦运行图") {view(.focus)}.keyboardShortcut("d",modifiers:[.command,.shift])
            Button("显示全部列车运行线") { workspace?.showAllTrains() }
                .disabled(workspace == nil)
            Button("隐藏全部列车运行线") { workspace?.setAllTrainVisibility(false) }
                .disabled(workspace == nil)
        }
        CommandMenu("运行图") {
            Button("重新铺画") { workspace?.refresh() }
                .keyboardShortcut("r")
                .disabled(workspace == nil)
            Divider()
            Button("页面设置…") { workspace?.isPageEditorPresented = true }
                .disabled(workspace == nil)
            Button("运行图分析") { workspace?.isAnalysisPresented = true }
                .disabled(workspace == nil)
            Button("运行图对比…") { workspace?.compareDiagram() }
                .disabled(workspace == nil)
        }
        CommandMenu("线路") {
            Button("编辑当前线路…") { workspace?.isRailwayEditorPresented = true }
                .disabled(workspace == nil)
            Button("添加线路…") {
                workspace?.addRailway()
                workspace?.isRailwayEditorPresented = true
            }
            .disabled(workspace == nil)
            Divider()
            Button("查看标尺…") { workspace?.windowState.isRulerCatalogPresented = true }
                .disabled(workspace == nil)
            Button("智能标尺推定…") { workspace?.windowState.isSmartRulerPresented = true }
                .disabled(workspace?.document.trains.isEmpty != false)
            Divider()
            Button("天窗编辑…") { workspace?.windowState.isForbidEditorPresented = true }
                .disabled(workspace?.pageRailways.isEmpty != false)
            Button("导入天窗 CSV…") { workspace?.importForbidCSV() }
                .disabled(workspace?.pageRailways.isEmpty != false)
            Button("导出天窗 CSV…") { workspace?.exportForbidCSV() }
                .disabled(workspace?.pageRailways.isEmpty != false)
        }
        CommandMenu("列车") {
            Button("新增列车…") { workspace?.windowState.isRulerPaintPresented = true }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(workspace == nil)
            Button("列车径路…") { workspace?.isRouteFinderPresented = true }
                .disabled(workspace == nil)
            Button("按方向标尺插值…") { workspace?.windowState.isRulerInterpolationPresented = true }
                .disabled(workspace?.document.trains.isEmpty != false)
            Button("编辑所选列车…") {
                workspace?.isInspectorVisible = true
                workspace?.windowState.inspectorFocusRequest = UUID()
            }
            .disabled(workspace?.selectedTrain == nil)
            Button("前往检查器的批量操作") {
                workspace?.isInspectorVisible = true
                workspace?.windowState.batchInspectorFocusRequest = UUID()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(workspace == nil)
            Button("调整所选列车时刻…") { workspace?.isTimetableAdjustPresented = true }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(workspace?.selectedTrain == nil)
            Button("区间换线…") { workspace?.isIntervalExchangePresented = true }
                .disabled(workspace == nil)
            Button("贪心排图（所选列车）") { workspace?.greedyPlanSelectedTrain() }
                .disabled(workspace?.selectedTrain == nil)
            Divider()
            Button("车次字头说明…") { workspace?.windowState.isTrainPrefixGuidePresented = true }
                .disabled(workspace == nil)
            Button("列车类型规则…") { workspace?.isTypeRulesPresented = true }
                .disabled(workspace == nil)
            Button("交路编辑…") { workspace?.isRoutingEditorPresented = true }
                .disabled(workspace == nil)
            Button("识别交路虚拟车次") { workspace?.identifyRoutingEntries() }
                .disabled(workspace == nil)
        }
    }
}
