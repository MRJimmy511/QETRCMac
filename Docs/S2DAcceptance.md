# S2-D：WindowState 窗口交互状态分离验收

日期：2026-10-15（Asia/Shanghai）。修改前 HEAD 为 `6b2cfdf`，Git 工作区干净。已核查 S2-A/B/C 源码和验收记录。修改前启用两个既有 Qt 探针运行完整测试：256 项通过。S1 实际 Qt GUI 往返继续待验，本批次不处理。

## 文件及范围

| 文件 | 作用 |
|---|---|
| Sources/QETRCMac/WindowState.swift（新增） | MainActor/Observable 的独立窗口状态；只读取传入的文档值快照来校正选择，不持有文档 |
| Sources/QETRCMac/DiagramWorkspace.swift | 原有 24 个状态字段改为计算属性转发；撤销、重做、删除及页面移除线路后校正失效选择 |
| Tests/QETRCMacTests/WindowStateTests.swift（新增） | 13 项窗口状态、Binding、Observation、选择校正和保存/导出回归 |
| Docs/S2DAcceptance.md（新增） | 本验收记录 |

没有修改 SwiftUI View、App、DocumentSession、DocumentHistory、DocumentSaveService、Domain、时间、绑定、Renderer、导出算法或其他业务算法。没有迁移旧编辑命令到事务，没有改关闭/退出或文件协调，没有 GUI 操作、依赖安装、真实运行图写入或远端推送。

## 逐字段归属审查与迁移清单

下列 24 个字段在原 Workspace 中均为临时内存状态，既有完整文档编码器不读取它们；本次仅移动其存储位置，默认值不变。

| 字段 | 归属依据与处理 |
|---|---|
| selectedTrainID | 窗口选择，不是列车业务属性 → WindowState |
| selectedPageID | 窗口选择，不是页面定义 → WindowState |
| selectedRailwayName | 当前页面中的操作线路选择，不是线路名称定义 → WindowState |
| scale | 当前画布缩放，不是页面 secondsPerPixel 等业务比例 → WindowState |
| searchText | 当前窗口搜索条件 → WindowState |
| activeCategories、activeTags | 当前列表/画布临时筛选，不改变列车 visible → WindowState |
| isInspectorVisible | 窗口 Inspector 显隐 → WindowState |
| isImporting | 原生导入面板呈现状态 → WindowState |
| isOpenConfirmationPresented、pendingOpenURL | 原有打开确认交互状态，不是 Session.sourceURL；流程原样保留 → WindowState |
| isAnalysisPresented | 分析 Sheet 显隐 → WindowState |
| isRailwayEditorPresented、isPageEditorPresented | 线路/页面编辑 Sheet 显隐 → WindowState |
| isRoutingEditorPresented、isRouteFinderPresented | 交路/径路相关 Sheet 显隐 → WindowState |
| isBatchOperationsPresented、isComparisonPresented | 批量操作/比较 Sheet 显隐 → WindowState |
| isIntervalExchangePresented、isTimetableAdjustPresented | 区间交换/时刻调整 Sheet 显隐 → WindowState |
| isTypeRulesPresented、isTagEditorPresented、isSavedFilterEditorPresented | 类型规则/标签/筛选器 Sheet 显隐，不是其中的业务数据 → WindowState |
| status | 当前窗口反馈文案，不是保存状态的权威标志 → WindowState |

保留的边界：

- DocumentSession 仍唯一拥有 DiagramDocument、sourceURL、修订、检查点、历史和保存服务。WindowState 没有文档字段、历史、文件服务或可编码接口，也没有持有 Session。
- Train.visible、DiagramPage.hiddenCategories/时间范围/比例/颜色/栏位配置、Document.savedFilters/标签/类型规则仍是持久化业务数据。applyTrainFilter 仍改变业务显隐、产生原有历史，不改为临时窗口筛选。
- filteredTrains、canvasTrains、activePage、activeRailway 等仍即时派生，不建立副本缓存；comparisonResults 是原有临时分析输出，保留 Workspace 存储，不提升成权威业务数据。
- **滚动例外：当前没有 Workspace/应用层存储的滚动偏移字段**。DiagramCanvas 内的双向原生 ScrollView 自行维护滚动状态。本轮不修改 Renderer，不新增无人使用的 scrollOffset，不声称已实现滚动位置的集中管理或恢复。
- Sheet 内局部 @State 编辑草稿、范围选择、局部二级面板显隐继续留在各自 View；不为集中状态而搬迁所有表单输入，不改变草稿提交/取消行为。
- 没有将跨文档应用偏好迁入 WindowState；当前相关 View/App 中未发现需要移动的 @AppStorage/UserDefaults 设置。

## 所有权、响应式和选择校正

每个 Workspace 初始化并持有一个不可替换的 WindowState；现有 WindowGroup 仍每窗口创建自己的 Workspace，未改变多窗口文档协调策略。Workspace 的原可写公开属性通过 get/set 访问 WindowState，已有 `$workspace.xxx` Binding 不需要修改 View。Observation 经计算属性访问追踪到嵌套 WindowState 的真实字段。

窗口字段写入不访问 document 的可写接口、不调用事务、不设置 isDirty，也不推进 generation 或保存检查点。DiagramDocument 是值模型，不存在可比较的文档对象引用；测试比较编码内容、documentID、Session 对象身份以及 revision，未伪称文档为引用模型。

WindowState.reconcileSelections 仅接收临时文档值，按身份检查：

- 列车仍存在则保留，不存在清空；nil 不主动恢复选择。
- 页面仍存在则保留，不存在退回首个页面；无页面则 nil。
- 线路必须仍存在且属于当前有效页面，否则清空，让原 activeRailway 回退规则继续决定有效线路。
- 搜索、缩放、临时筛选和面板状态不被文档撤销历史恢复或清空。

校正接入 Workspace.undo/redo、removeActivePage、removeSelectedTrain、removeActiveRailway 和 setRailway。单车删除原有的“选中首个剩余列车”规则不变；撤销删除后该有效选择保留，不跳到被恢复实体。新增实体被撤销时只清理已失效选择；重做不会抢走当前有效选择。合并列车命令原有的选中结果列车规则保持不变。

打开成功仍选择首车、首页及首页首线路；新建仍清空列车选择并选择首页/首线路。两者按原规则**保留**搜索、缩放、临时筛选及面板状态，不实施全量重置。打开失败仍不改变文档和选择，沿用现有失败状态提示。

## 测试顺序与结果

1. 修改前：完整 256 项通过，两个 Qt 探针启用。
2. 先增加 8 项仅使用既有接口的测试，再运行；得到 6 个失败断言，覆盖撤销/重做清空有效选择、删除页面遗留失效线路选择。日志 `/private/tmp/qetrc-s2d-before.log`。
3. 最小迁移及选择校正后：8 项定向通过；首次完整回归 264 项通过。日志 `/private/tmp/qetrc-s2d-after.log`、`/private/tmp/qetrc-s2d-interim-full.log`。
4. 增加独立存储、全部 15 个 Bool 面板接口的双向 Binding、跨门面 Observation、空文档校正及持久化边界测试；最终 13 项定向全部通过。日志 `/private/tmp/qetrc-s2d-targeted.log`。
5. **最终完整 swift test：269 项通过，0 失败、0 跳过；新增 13 项测试函数，既有 256 项没有修改、删除或弱化。** 测试执行约 0.720 秒。日志 `/private/tmp/qetrc-s2d-final-full.log`。

覆盖内容：

- 窗口交互前后文档内容、documentID、Session 身份、revision、savedStateID、Undo/Redo 和干净状态不变。
- 两个 Workspace 的 WindowState 彼此独立；同一窗口编辑、撤销、重做和新建后仍使用原 Session 和 WindowState 实例。
- 合法选择保留、失效选择清理、删除实体、撤销新增实体、重做恢复实体及空文档边界。
- 原公开属性和 WindowState 双向读写、SwiftUI Bindable 写回、嵌套 Set 写回、Observation 通知及不误通知文档订阅者。
- 打开/新建按原规则处理窗口状态。
- 完整保存与临时筛选/缩放无关，实际临时文件字节与编码结果一致；TRC 输出字节及导出写盘不推进完整文档检查点。
- 持久化列车显隐、页面隐藏分类/业务比例及保存筛选器往返不变；既有 S1 稀疏配置/零值/未知字段/部分画笔及 S2-A/B/C 回归继续通过。

最终命令：

```sh
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe \
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe \
swift test
```

两个探针均实际启用，matchesOriginalQtConfigGeometryFixtures、s1ActualQtTypeManagerRoundTrip 和稀疏配置对照通过。异常/稀疏配置用例中出现 Qt TypeManager 原有 fallback 警告，不是测试失败，不改其行为。探针不等于实际 Qt GUI；本轮也不声称做过 SwiftUI 人工 GUI 验收。

## 范围审计与结论

- upstream 清单 **710/710 SHA-256 一致**，legacy-mac 工作区干净；未写入两者。
- 修改前保存除 Workspace 外全部既有 Sources/Tests/Package.swift 的 **43 个保护文件 SHA-256**，最终逐项全部相同，包括 Session、History、SaveService、Domain、绑定、Renderer、所有业务算法、View/App、兼容层及全部旧测试。
- git diff --check 通过。本地独立提交仅包含上表 4 个文件，提交号见 Git 历史及交付报告；不推送远端。

**S2-D 已有应用层窗口状态分离及上述选择校正规则验收通过。** 原生滚动和局部表单状态有意保留原有实现，不宣称已经集中迁移全部 SwiftUI 内部状态。

保留风险：直接调用低层 Session.undo/redo 或任意直接 document 替换/删除可绕过 Workspace 的选择校正，调用方需显式校正；没有为捕获所有底层写入而增加全局观察回路。现有兼容写入口、比较结果失效策略、窗口退出/关闭生命周期及跨窗口文件协调没有在本阶段解决。未做新增 GUI 或滚动恢复验收；S1 实际 Qt GUI 往返仍待验。

完成提交后停止；不进入 S2-E/F 或其他阶段。
