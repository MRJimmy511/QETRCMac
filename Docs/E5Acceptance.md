# S2-E5：多文档应用退出保护验收

日期：2026-10-18（Asia/Shanghai）。基线 `e70d431`。本轮恢复此前额度中断的未提交 E5，不重新实施已有架构。结论：**E5 限定范围自动化及必要真实 GUI 验收通过**。

## 恢复点与修改范围

恢复时 HEAD 为 e70d431，保留原 4 个跟踪源码修改及新增调度器/测试文件。先建立恢复归档 `/private/tmp/qetrc-e5-resume.xY39tJ/resume-worktree.tgz`，SHA-256 `863c13ef593f0761b76aa05a7eae20a937622f1442ac6f378ec01bb1b817c0a8`；未 reset、清理或丢弃已有实现。

此前日志可核验 376 项基线及首批 30 项定向通过。获准恢复运行后发现扩展测试两处 throws/#expect 编译错误；只修正新测试表达式。之后新增原生测试夹具的构造/类型推断也经编译修正。拒绝审核的命令未执行，不算测试失败；没有更换规避审核方式。

实际文件：

| 文件（源码位于 Sources/QETRCMac） | 作用 |
| --- | --- |
| Application/ApplicationTerminationCoordinator.swift（新增） | 应用级一轮退出调度、逐窗收集 E1 授权、最终 roster/文件操作复核、一次 reply |
| Application/DocumentLifecycleCoordinator.swift | 新增按 requestID 精确取消和原子消费 applicationExit 授权批次；普通关闭/替换状态机不重写 |
| Application/OpenDocumentRegistry.swift | 只读全量活动窗口及全局 pending 文件操作清单，不新增文档所有权 |
| Platform/DocumentWindowLifecycleController.swift | 把同一 E1 协调器、既有 UI/保存适配器接给退出调度；当前窗口优先；退出期间拒绝普通关闭/替换；只读修订证据 |
| Platform/ApplicationLifecycleBridge.swift | 现有 DelegateAdaptor 接线 terminateNow/later/cancel 和原生 reply；注入测试配对入口；退出事件记录 |
| Tests/QETRCMacTests/ApplicationTerminationTests.swift（新增） | 34 项确定性回归，真实 Session/保存服务/Registry，加原生窗口适配测试 |
| 本文及 Docs/Evidence/E5/ | 测试、原始 GUI 事件、逐轮摘要、截图、哈希清单 |

未改 Workspace、App/WindowGroup、DocumentSession、WindowState、保存服务、保存检查点、历史、领域模型、时间、绑定、Renderer 或既有测试。没有重做 E4，没有进入 E6。

## 退出状态与所有权

原生 `applicationShouldTerminate` → E4 控制器提供既有统一 E1 实例及会话借用接口 → ApplicationTerminationCoordinator。

1. 退出前结束字段编辑；已有 Sheet、E4 关闭/替换操作或文件冲突则保守 terminateCancel，不偷取原提示。
2. Registry 收集所有活动文档窗口，不以 visible/key 状态过滤。当前 key 文档优先，其他按 windowID 稳定排序。
3. 全部干净且无保存/文件操作时同步 terminateNow，不注册额外 reply。
4. 需要决策时先建立唯一 Round，返回 terminateLater，再下一调度回合逐窗调用 E1 applicationExit。Round 只存窗口/Session/document 身份、E1 授权、请求 ID 和临时阶段，不持有 DiagramDocument、历史或脏标记。
5. E1 仍是唯一保存/放弃/取消决策实现。保存走原 DocumentLifecycleSaveAdapter、DocumentSaveService、E2 另存策略、E3 写入许可。放弃只存临时授权，不执行 performLeave、不关闭窗口，不修改检查点。
6. 任一取消、保存失败、另存取消、身份/修订失效或冲突，精确清理本轮 E1 请求，一次 reply(false)，恢复普通关闭能力。先前磁盘成功不回滚。
7. 全部授权收集完毕，重新核验 Registry roster（窗口、Session、documentID）、全局文件操作，以及各 E1 授权对应的 stateID+generation、dirty 和保存状态。
8. E1 批量消费先完成可注入检查，再最终纯修订核验，失败不部分消费；成功一次性移除全部授权，不调用逐窗 executor。随后同一 MainActor 回合 reply(true)，无等待间隙、没有提前关窗。

重复退出加入当前唯一轮次，不建立新回调/新队列；每轮最多一次 reply。旧提示、目标选择或请求回调无法跨 Round 使用。已授权 A 在 B 提示期间编辑、Undo/Redo 或回到同 stateID 但不同 generation，最终批次仍拒绝。

## E4 和退出的协调

E4 关闭/替换在先：本次退出取消，原 E4 请求不变，不显示第二份提示。退出在先：正常关闭/替换返回拒绝，不提前销毁队列成员。退出取消后正常关闭恢复。外部已经发生的窗口关闭/Session 替换由 E1 身份核验及最终 roster 变化使退出失效；新窗口同样使本轮取消，重新退出再收集。

正式 App 仍通过同一个 WindowGroup、DocumentSession、E1、保存服务和 Registry；新增的 Round 不是第二套保存/放弃/取消状态机。E0 测试探针只可额外否决，不能用探针放行绕过真实文档保护。applicationWillTerminate 仅记日志，不用于阻止退出。

## 自动化验收

新增 **34 项**；完整 **410 项通过、0 失败、0 跳过**（376+34）。[最终日志](Evidence/E5/qetrc-e5-final-full.log) 中两个 Qt 探针均实际通过：s1ActualQtTypeManagerRoundTrip、matchesOriginalQtConfigGeometryFixtures。使用已有 QETRC_QT_TYPE_CONFIG_PROBE 与 QETRC_QT_CONFIG_PROBE 可执行路径，不是 Qt GUI。

覆盖：干净直接退出；单/双文档保存、放弃、取消；A 保存 B 取消、A 放弃 B 失败；真实写盘与失败重试；Save As 取消；E2 受保护来源、E3 活动文件占用；保存回调重入编辑；A 决策后编辑/撤销/重做/同 stateID 不同 generation；先前干净或已保存授权过期；新增/移除窗口、Session/文档替换；incoming open 即使无窗口也阻止直接退出；旧回调、重复请求；批量失败不部分消费及不能重复消费；原生 Delegate 的 later/reply 一轮配对；退出与 E4 关闭/替换冲突；后台/最小化窗口登记。

使用确定性队列和回调，不用随机 sleep 证明正确性；文件操作都在独立临时目录。既有 E0–E4、S1/S2、两项 E4 崩溃修复测试全部保留。初始缺接口与恢复时编译失败日志如实保留，不冒充原生 GUI 行为复现。34 项中的最后 3 项在 GUI 后补强测试断言，没有改变 GUI 应用源码；最终完整测试包含它们。

原始完整日志 SHA-256：`6a2644a2c50051ca33d470b67b1bcfa0387b11416195e70b8075ba549421d37f`。提交副本只清理 Qt 行末空格；原始未整理文件仍在 `/private/tmp/qetrc-e5-final-full.log`。

## 真实 GUI 验收

详细步骤、PID、文件、预期/实际结果及失败尝试见 [GUIRecord](Evidence/E5/GUIRecord.md)。真实单窗口 Command-Q 与菜单退出的保存/放弃/取消全部完成；多窗口第二个取消、实际权限保存失败、恢复重试、A 保存 B 取消、最小化、真实 Save As 取消及普通关闭恢复均通过。

[events.jsonl](Evidence/E5/events.jsonl) 原始 SHA-256：`fa621c3f8ff79221165569adeeab001e67a9045b41b36dc2f7c35c3eefa02b6a`。逐轮 [rounds.json](Evidence/E5/rounds.json) 可验证 12 轮异步退出各有且仅有一个 reply（7 取消、5 允许），每轮统一回复前 window-closed=0。

重复按键在本机被 AppKit 抑制时没有新 Delegate 请求；没有将此冒充多次 Delegate 调用。真正重复代理调用和普通关闭冲突由确定性测试另验证。没有系统注销、关机、强制终止实验；只验证共用的正常终止代理路径，不虚报操作系统端到端通过。

## 哈希、Git 与风险

- upstream **710/710** 一致，`Docs/Baselines/upstream-s0.sha256`。
- 实施前 73 个跟踪源码/测试/打包文件中仅计划内 4 项修改，其余 [69/69 保护文件](Evidence/E5/protected.sha256) 一致；全部既有测试、E4 UI/绘图修复、保存语义和业务算法未改。
- git diff --check 通过；legacy-mac 原有未跟踪 .DS_Store 保持原状。日志仅显式纳入本轮证据，不改忽略规则、不加入构建产物。
- 实际 GUI 仍有 NSTableView 重入警告，未崩溃，不擅自扩大修复；macOS 14、其他系统/Space 组合及所有 Sheet 草稿未全面实测。
- 文件写入仍为 S2-C 同步 MainActor FIFO；外部进程竞争/文件协调的 E3 已知边界未消除。没有宣称真实后台异步 I/O 并发验收。
- 已有业务 Sheet 或 E4 操作时采用先取消退出、用户结束当前操作后重试，不自动强制关闭 Sheet。
- S1 实际 Qt GUI 往返仍待验；E6 和 S3–S6 未开始，不宣称整应用无 bug。

通过限定验收后创建独立本地提交（提交号见 Git 与交付报告），不推送；随后立即停止，等待新的明确授权。
