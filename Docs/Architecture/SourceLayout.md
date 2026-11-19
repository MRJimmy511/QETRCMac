# 源码与资料布局

所有 Swift 文件仍属于同一个 Swift Package target；本次按职责分目录，没有拆分模块或更改业务实现。

|源码目录|职责|
|---|---|
|`App/`|应用入口、菜单和窗口装配|
|`Application/`|Workspace、Session、事务、历史、保存及生命周期协调|
|`Domain/`|运行图、列车、线路与基础时间值|
|`Compatibility/`|Qt JSON 和交换格式的兼容转换|
|`Binding/`|列车、线路、径路及站点绑定|
|`Algorithms/`|插值、纠错、标尺和排图|
|`Analysis/`|统计、指标与运行图比较|
|`Rendering/`|场景、几何、绘制、导出和打印|
|`Interaction/`|运行线拖动等交互|
|`UI/`|SwiftUI 页面与 Inspector|
|`Platform/`|AppKit 与系统接口桥接|

`Tests/QETRCMacTests` 保持原测试组织，避免改变夹具定位方式。Qt 对照源码与 CMake 配方统一放在 `Tests/QtReference`，不再从历史审计目录取构建配方。

构建入口见 [Scripts](../../Scripts/README.md)，当前打包资源见 [Packaging](../../Packaging/README.md)。

## 本次源码路径调整

|原文件|当前位置|
|---|---|
|`Sources/QETRCMac/QETRCMacApp.swift`|`Sources/QETRCMac/App/QETRCMacApp.swift`|
|`Sources/QETRCMac/WorkspaceView.swift`|`Sources/QETRCMac/UI/WorkspaceView.swift`|
|`Sources/QETRCMac/DiagramWorkspace.swift`|`Sources/QETRCMac/Application/DiagramWorkspace.swift`|
|`Sources/QETRCMac/DocumentSession.swift`|`Sources/QETRCMac/Application/DocumentSession.swift`|
|`Sources/QETRCMac/DocumentHistory.swift`|`Sources/QETRCMac/Application/DocumentHistory.swift`|
|`Sources/QETRCMac/DocumentTransaction.swift`|`Sources/QETRCMac/Application/DocumentTransaction.swift`|
|`Sources/QETRCMac/WindowState.swift`|`Sources/QETRCMac/Application/WindowState.swift`|
|`Sources/QETRCMac/Domain.swift`|`Sources/QETRCMac/Domain/Domain.swift`|
|`Sources/QETRCMac/TrainFilter.swift`|`Sources/QETRCMac/Domain/TrainFilter.swift`|
|`Sources/QETRCMac/RoutingTextParser.swift`|`Sources/QETRCMac/Domain/RoutingTextParser.swift`|
|`Sources/QETRCMac/Exchange.swift`|`Sources/QETRCMac/Compatibility/Exchange.swift`|
|`Sources/QETRCMac/TRCExchange.swift`|`Sources/QETRCMac/Compatibility/TRCExchange.swift`|
|`Sources/QETRCMac/TRFExchange.swift`|`Sources/QETRCMac/Compatibility/TRFExchange.swift`|
|`Sources/QETRCMac/TrainRailwayBinding.swift`|`Sources/QETRCMac/Binding/TrainRailwayBinding.swift`|
|`Sources/QETRCMac/AlgorithmRulerLookup.swift`|`Sources/QETRCMac/Algorithms/AlgorithmRulerLookup.swift`|
|`Sources/QETRCMac/GreedyEventAxis.swift`|`Sources/QETRCMac/Algorithms/GreedyEventAxis.swift`|
|`Sources/QETRCMac/GreedyPaintEngine.swift`|`Sources/QETRCMac/Algorithms/GreedyPaintEngine.swift`|
|`Sources/QETRCMac/GreedyPlanner.swift`|`Sources/QETRCMac/Algorithms/GreedyPlanner.swift`|
|`Sources/QETRCMac/InterpolationGeometry.swift`|`Sources/QETRCMac/Algorithms/InterpolationGeometry.swift`|
|`Sources/QETRCMac/RulerSynthesis.swift`|`Sources/QETRCMac/Algorithms/RulerSynthesis.swift`|
|`Sources/QETRCMac/TimetableCorrection.swift`|`Sources/QETRCMac/Algorithms/TimetableCorrection.swift`|
|`Sources/QETRCMac/TimetableInterpolation.swift`|`Sources/QETRCMac/Algorithms/TimetableInterpolation.swift`|
|`Sources/QETRCMac/TrainOperations.swift`|`Sources/QETRCMac/Algorithms/TrainOperations.swift`|
|`Sources/QETRCMac/RailNetwork.swift`|`Sources/QETRCMac/Algorithms/RailNetwork.swift`|
|`Sources/QETRCMac/DiagramAnalysis.swift`|`Sources/QETRCMac/Analysis/DiagramAnalysis.swift`|
|`Sources/QETRCMac/DiagramComparison.swift`|`Sources/QETRCMac/Analysis/DiagramComparison.swift`|
|`Sources/QETRCMac/TrainMetrics.swift`|`Sources/QETRCMac/Analysis/TrainMetrics.swift`|
|`Sources/QETRCMac/RoutingMetrics.swift`|`Sources/QETRCMac/Analysis/RoutingMetrics.swift`|
|`Sources/QETRCMac/DiagramCanvas.swift`|`Sources/QETRCMac/Rendering/DiagramCanvas.swift`|
|`Sources/QETRCMac/DiagramCGPainter.swift`|`Sources/QETRCMac/Rendering/DiagramCGPainter.swift`|
|`Sources/QETRCMac/DiagramCounterProjection.swift`|`Sources/QETRCMac/Rendering/DiagramCounterProjection.swift`|
|`Sources/QETRCMac/DiagramDecorations.swift`|`Sources/QETRCMac/Rendering/DiagramDecorations.swift`|
|`Sources/QETRCMac/DiagramDrawing.swift`|`Sources/QETRCMac/Rendering/DiagramDrawing.swift`|
|`Sources/QETRCMac/DiagramExport.swift`|`Sources/QETRCMac/Rendering/DiagramExport.swift`|
|`Sources/QETRCMac/DiagramForbidGeometry.swift`|`Sources/QETRCMac/Rendering/DiagramForbidGeometry.swift`|
|`Sources/QETRCMac/DiagramLabels.swift`|`Sources/QETRCMac/Rendering/DiagramLabels.swift`|
|`Sources/QETRCMac/DiagramOrdinateGeometry.swift`|`Sources/QETRCMac/Rendering/DiagramOrdinateGeometry.swift`|
|`Sources/QETRCMac/DiagramOutputEvents.swift`|`Sources/QETRCMac/Rendering/DiagramOutputEvents.swift`|
|`Sources/QETRCMac/DiagramPagination.swift`|`Sources/QETRCMac/Rendering/DiagramPagination.swift`|
|`Sources/QETRCMac/DiagramPresentation.swift`|`Sources/QETRCMac/Rendering/DiagramPresentation.swift`|
|`Sources/QETRCMac/DiagramPrinting.swift`|`Sources/QETRCMac/Rendering/DiagramPrinting.swift`|
|`Sources/QETRCMac/DiagramRasterDash.swift`|`Sources/QETRCMac/Rendering/DiagramRasterDash.swift`|
|`Sources/QETRCMac/DiagramScene.swift`|`Sources/QETRCMac/Rendering/DiagramScene.swift`|
|`Sources/QETRCMac/DiagramTypography.swift`|`Sources/QETRCMac/Rendering/DiagramTypography.swift`|
|`Sources/QETRCMac/DiagramViewport.swift`|`Sources/QETRCMac/Rendering/DiagramViewport.swift`|
|`Sources/QETRCMac/DiagramDrag.swift`|`Sources/QETRCMac/Interaction/DiagramDrag.swift`|

## 本地资料与恢复

原始运行资料在 `Data/Private`；官方和旧版参考目录在 `Local/References`；过程报告及原始证据在 `Local/Archives`；最终应用和 DMG 在 `dist`。这些目录不进入新的 Git 提交。

`map`、`upstream`、`legacy-mac`、`Docs/Evidence` 和旧图标资源入口保留本地兼容链接。历史证据原文保持不变；旧路径按移动清单查找。

整理前的状态、源码备份、47,296 项输入哈希与逐项移动清单保存在本机 `Local/Organization/20261119-112854/`。原有未提交修改一并保留，没有按旧 HEAD 重建工程。Git 仅取消跟踪过程档案，不删除本地文件，也不清理既有 Git 历史。
