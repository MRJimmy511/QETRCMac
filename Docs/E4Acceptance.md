# S2-E4 验收报告：限定范围通过

日期：2026-10-17。实施基线 `37c52d6`。本次提交包含此前保留的 E4 实现，以及本轮明确授权的两项 GUI 阻塞修复；仅本地提交，不推送。

## 最终结论

原 E4 的窗口关闭保护已通过实际 GUI 验证；原先失败的保存后替换，及放弃/取消替换、全屏、最小化、已有分析 Sheet 边界，本轮已实际完成。**E4 达到限定范围验收标准**。UI-UNDO-001 与重复默认列车名崩溃的已确认路径已修复，没有隐藏 Inspector、禁用撤销或跳过绘图。

最终完整测试 **376 项通过、0 失败、0 跳过**；两个 Qt 探针均实际启用。相比 HEAD 352 项新增 24 项（E4 接线 21 + 本轮崩溃回归 3）。不是整应用无 bug 或 Qt GUI 兼容性全面通过的承诺。

首次失败报告保留在 [AcceptanceBeforeFixes](Evidence/E4/AcceptanceBeforeFixes.md)，原始 GUI 成败证据在 [GUIRecord](Evidence/E4/GUIRecord.md)，本轮复现、修复、后续操作与截图在 [FixesAndGUIContinuation](Evidence/E4/FixesAndGUIContinuation.md)。

## 修改文件及调用关系

新增：

- `Platform/DocumentWindowLifecycleController.swift`：应用共享 E1 协调器的窗口适配、一次性关闭授权、受控 performClose、预加载和替换预约。
- `Platform/NativeDocumentLifecycleUI.swift`：原生保存/放弃/取消 NSAlert、真实 NSSavePanel、错误提示及可选 JSONL 事件记录。
- `Tests/QETRCMacTests/NativeDocumentLifecycleTests.swift`：21 项 E4 回归测试。
- `Tests/QETRCMacTests/GUIRegressionTests.swift`：3 项独立崩溃回归及正常行为测试。
- 本报告和 `Docs/Evidence/E4/` 的原始测试日志、GUI 事件、截图及保护清单。

修改（源码均在 Sources/QETRCMac）：

- `Application/OpenDocumentRegistry.swift`：只允许冲突检查排除本次替换精确持有的有效 open permit。
- `DiagramWorkspace.swift`：挂接真实窗口后的 open/requestOpen 转发；提取原有成功加载提交；保留无窗口兼容入口。
- `Platform/RegistryWindowAttachment.swift`：共用 E3 windowID 注册；只有真正 willClose 才释放登记。
- `Platform/WindowLifecycleBridge.swift`：注入统一关闭决策，原 Delegate 同意后最终复核授权；保留转发和首次激活前保护。
- `QETRCMacApp.swift`：接入窗口关闭策略，不改变退出接线。
- **本轮新增授权修改** `WorkspaceView.swift`：Inspector 时刻表延迟读取使用当前 Train 的值快照，不使用旧索引读取变化后的文档；不改 Undo/Redo。
- **本轮新增授权修改** `DiagramCanvas.swift`：仅 routingLinks 名称查找的字典构造容许重复键，确定性首项匹配，不删列车、不改绑定和 Renderer 架构。

## 实际关闭和替换语义

红钮、Command-W、菜单及正规 performClose 进入同一原生桥。首次请求先拒绝，交给唯一 DocumentLifecycleCoordinator。授权绑定真实 windowID、Session 身份、documentID、stateID 和 generation；一次消费后受控 performClose，原 Delegate 返回后再次核验。没有直接调用 NSWindow.close。

保存通过既有 DocumentLifecycleSaveAdapter / DocumentSaveService；未命名或 E2 受保护来源要求另存。保存失败、另存取消、E3 占用或修订变化不放行。放弃只针对确认时修订，不修改检查点/历史/文件。取消保留文档、窗口及登记。关闭完成才清理 E3 登记。

当前窗口替换先取得 E3 预约、完整预加载与结构验证，再询问保存/放弃/取消；已打开目标优先激活现有窗口。授权消费时复核旧修订、预约与目标磁盘版本后提交。真实 NSOpenPanel 结束时序用下一主线程回合和公开 Sheet 结束/更新通知处理，不依赖应用中的随机延时。E1、Session、保存 FIFO 和检查点语义没有改变。

## 自动化证据

先失败后修复：

- [panel-before.log](Evidence/E4/panel-before.log)：面板回调时序丢失打开动作。
- [delegate-before.log](Evidence/E4/delegate-before.log)：原 Delegate 在初步授权后编辑导致授权过期。
- [duplicate-before.log](Evidence/E4/duplicate-before.log)：独立绘图回归在旧唯一键实现实际 SIGTRAP。
- Inspector 原生确定性崩溃堆栈、原始报告 SHA-256 和修复后实测详见续验记录。

最终 [swift-test-fixed.log](Evidence/E4/swift-test-fixed.log) 为 376 项通过。覆盖真实 Session 身份/修订、保存成功失败、另存取消、E2/E3、edit/Undo/Redo、相同 stateID 不同 generation、迟到与重复请求、文档替换、目标变更、原 Delegate 与首次激活前保护。所有既有测试保留且未弱化。

两个实际 Qt 探针测试通过：`matchesOriginalQtConfigGeometryFixtures`、`s1ActualQtTypeManagerRoundTrip`，环境变量分别指定已有 config_probe 和 type_config_probe。没有开展实际 Qt GUI 往返。

## GUI 结论与边界

原 E4 实际通过：红钮/Command-W/菜单关闭分别保存、放弃、取消；取消后继续编辑；未命名 Save As 取消；真实权限失败保留窗口及文件、恢复后重试；两窗口隔离和拒绝关闭保留登记。原失败证据未删除。

本轮修复后临时应用 PID 85302、版本 0.1.0-E4F：

- Inspector 可见时新增选中列车再撤销，及真实 Undo/Redo 均不再崩溃。
- 连续新增两趟默认同名列车，Inspector/Canvas 正常；另外验证默认 5 站运行图同名新增。
- 保存后替换：旧文件实际保存为 4 趟，目标文档正常显示。放弃旧文件仍 3 趟；取消保留旧文档及未保存编辑。
- 全屏关闭取消后保持可用；最小化关闭时系统还原并提示，取消和再次关闭正常。
- 已有分析 Sheet 拦截 Command-W、父关闭按钮禁用、没有父 close-request；正常完成 Sheet 后父关闭提示和取消正常。**不将 Sheet 拦截宣称为父窗口关闭保护回调通过。**

本轮未重复九个关闭组合的全部 GUI；沿用原 E4 的实际证据，因为两项局部修复没有改动关闭接线，并重新执行完整自动化。E2/E3 所有冲突组合使用其既有专项证据及本轮回归，不伪称全部重做 GUI。

## 哈希、恢复与提交范围

- upstream **710/710**，清单 `Docs/Baselines/upstream-s0.sha256`。
- 原 64 项保护中两项明确授权修改，剩余 [62/62 一致](Evidence/E4/protected-after-fixes.sha256)；修复前 64 项清单保留，不伪称 UI/绘图文件未改。
- 基线 69 个被审计跟踪文件中共 7 项预期修改，其他 62 项未改。Domain、时间、绑定、Session、保存服务、历史、E1/E2 核心及全部既有测试未修改。
- `git diff --check` 通过；legacy-mac 原有未跟踪 `.DS_Store` 未改。
- 修复前恢复归档及 SHA-256 见续验记录。没有 reset、丢弃原改动、覆盖真实用户文件或推送。
- 各日志虽匹配仓库 *.log 忽略规则，仅本轮明确列出的验收日志作为证据纳入，不修改忽略规则或加入构建产物。
- 提交中的两份完整测试日志仅去除 Qt 输出的行末空格，以通过 whitespace 审计；未改变测试输出内容，原始日志保留在临时恢复目录及原 E4 日志路径。

## 遗留风险与停止条件

重复名称依然语义歧义，首项匹配只是已确认崩溃路径的局部确定性处理，不是全局身份或 Qt 歧义输入语义重设计。Inspector 修复针对已复现的失效数组访问，不保证覆盖所有潜在 UI 缺陷。

**E5 多文档退出保护仍未实现，Command-Q 不能宣称安全。** E6 未启动，S1 Qt GUI 往返仍待验；外部进程写入竞争等 E3 既定边界未消除。

验收完成后只创建本轮独立本地提交并检查工作区，立即停止，不进入下一阶段。
