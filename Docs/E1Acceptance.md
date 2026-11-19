# E1：DocumentLifecycleCoordinator 文档离开状态机验收

日期：2026-10-16（Asia/Shanghai）。实施基线 `1e72328`，开始时工作区干净。结论：**E1 限定的纯状态机、真实 Session/保存服务适配及确定性回归验收通过。** 没有接入原生关闭/退出事件、三按钮 Sheet 或多文档退出队列，不将本结果作为 E4 GUI 关闭保护验收。

## 文件和修改范围

| 文件 | 用途 |
|---|---|
| Application/DocumentLifecycleRequest.swift（新增） | 请求意图/阶段、会话与文档身份、完整修订、一次性授权、结果及提示/保存/执行协议 |
| Application/DocumentLifecycleCoordinator.swift（新增） | 同一协调器按窗口管理离开决策、重复合并、意图冲突、回调失效及授权消费 |
| Application/DocumentLifecycleSaveAdapter.swift（新增） | 注入目标选择，调用 Session 唯一 DocumentSaveService；保存队列空闲后交回结构化结果 |
| Application/DocumentSaveService.swift | 仅增加只读 hasPendingRequests、whenIdle 及 drain 结束后的通知；21 行新增、1 行替换 |
| Tests/QETRCMacTests/DocumentLifecycleCoordinatorTests.swift（新增） | 31 项测试函数，含确定性交错及真实临时文件写入 |
| Docs/E1Acceptance.md（新增） | 本记录 |

上表 Application 文件位于 Sources/QETRCMac/Application。没有移动已有文件。没有修改 DocumentSession、Workspace、WindowState、事务、保存检查点、历史、Domain、Renderer、绑定、任何业务算法、App、E0 桥接或既有测试。

## 所有权和协议边界

Coordinator 只保存请求元数据、回调、授权以及弱 Session 引用，不持有 DiagramDocument、Undo 栈或独立 isDirty。Executor 负责按 windowID 借用当前 Session；测试实现使用弱引用映射，不建立第二份文档。Saved/dirty、URL 和历史继续由既有 Session/服务负责。

该类是 E1 的统一决策实现，同一实例可以处理多个窗口，当前没有在 App 中实例化或接线。后续原生接入应使用应用级同一协调器，不为同一窗口另建独立决策器。本轮 E0 的显式测试探针及默认放行行为保持原样。

- DocumentLifecyclePrompting：提交一个提示请求，返回 save/discard/cancel；dismiss 使用 requestID，不能影响其他请求。
- DocumentLifecycleSaving：保存适配接口；DocumentLifecycleSaveAdapter 使用真实保存服务，不凭空推进检查点。isCurrent 用于拒绝取消/替换/修订变化后的迟到目标选择。
- DocumentLifecycleExecuting：解析目标窗口的当前 Session，并在授权消费后同步接收 performLeave；本阶段只有测试执行器，不调用 NSWindow/NSApplication。
- hasConflictingOperation：为未来外部冲突状态保留只读检查入口；当前默认 false，不是 E3 文件登记。保存服务自身的在途状态始终另外检查。

## 请求、阶段和转换

每个新接受请求包含 UUID requestID、UUID windowID、ObjectIdentifier(Session)、documentID、DocumentRevision(stateID+generation)、意图和阶段。意图为 closeWindow、replaceDocument(URL)、applicationExit。替换意图只携带目标 URL，不读取或保存待替换文档。

| 当前状态/输入 | 转换与结果 |
|---|---|
| 无活动请求 | 解析当前 Session，建立 evaluating 请求 |
| 目标不存在 | unavailable/denied，不留忙状态 |
| 有在途保存或已知冲突操作 | denied(conflictingFileOperation)，清除请求 |
| 干净且无冲突 | authorized，返回一次性能力；尚不执行离开 |
| 有未保存修改 | awaitingDecision，提交一份提示 |
| save | 关闭对应测试提示，进入 saving，选择合法完整目标并实际保存 |
| discard | 验证身份和完整 revision，返回 discarded 授权；不改文档/历史/检查点/文件 |
| cancel | 清除请求并取消对应提示；不执行离开 |
| 保存成功且版本仍相同、已确认检查点、队列空闲 | 返回 saved 授权 |
| 保存失败/目标选择取消/保存未确认 | 失败或取消结果，清除请求，可重试 |
| 提示期间文档或修订变化 | invalidated，清除请求；旧决定不能套到新内容 |
| 保存期间文档或修订变化 | invalidatedDuringSave，同时保留实际 save outcome，不授权 |
| 授权消费成功 | 清除能力后同步交给执行器，防止执行器重入重复消费 |
| 授权过期/目标变化/新增冲突 | 拒绝消费，清除本条旧请求；不误删重入创建的新请求 |

字典中没有条目即空闲，不另设长期 canClose。授权本身仍占有活动条目，必须消费或显式 cancel；若调用方放弃使用授权，可以取消回收。依赖未回调时也可 cancel，不依赖计时器或 sleep 解锁。

## 保存与修订语义

流程为 Coordinator → SaveAdapter → Session.saveService → 原编码器/原子写入/原凭据确认 → whenIdle → Coordinator 核验。

普通完整来源 .pyetgr/.json 使用现有 URL；未命名或 TRC 来源使用注入的目标选择器。本阶段没有原生保存面板适配器，不改变现有 Workspace.save/saveAs 的面板行为。目标选择回调只接受一次，迟到回调在发起实际写盘前核验请求身份与修订。

保存完成后必须同时满足：原 Session 仍属于该窗口、documentID 相同、完整 revision 相同、receipt 属于原文档和原修订、receipt 等于 Session.lastConfirmedSave、确认不是 differentDocument/superseded、当前干净且无在途冲突操作。不会因为收到 success 就关闭。

保存期间编辑、撤销、重做或替换文档：生命周期请求失效，但真实成功写盘的 B 及其磁盘凭据仍由 S2-C 记录。invalidatedDuringSave 携带失效原因和 saved/failed/cancelled/invalidated 原结果，能区分“B 已保存、当前已变更”和“保存失败”。失败同时发生修订变化时，原 Error 也不会丢失。

同 stateID 但 generation 变化时，本实现采用保守策略：拒绝本次旧请求，不把原请求改绑新 revision。S2-C 仍可以正确记录 interveningChanges(contentMatches:true) 并让当前文档干净；重新发起请求时按新 revision 立即授权，不再提示未保存。这没有绕过 markSaved(ifCurrent:) 或修改检查点语义。

若同一 FIFO 后面还有保存，适配器等待整个服务空闲。后续保存成为最新凭据时，不能把前一个请求的 receipt 冒充最新保存结果；本请求返回 unconfirmedSave，之后可按最新干净状态重新申请。

取消生命周期请求不能撤销已经完成的磁盘写入。已取消请求的迟到保存回调不能授权或再次完成请求，但既有服务记录的真实磁盘结果不会被回滚。

## 保存服务的最小适配

原完成回调发生在 drain 内，isWriting 此时仍为 true，并可能存在排队请求。因此添加：

- hasPendingRequests：包括编码准备、队列、写入和 drain 内完成回调。
- whenIdle：已经空闲则立即调用，否则等待到原队列处理结束。
- notifyIdle：在原 isWriting=false 边界通知，尚有未准备好的队首则继续等待。

没有调整已有 save completion 顺序、FIFO、捕获版本、编码、Data.write(.atomic)、错误传播或 Session.confirmDiskWrite。测试验证 writer 重入的顺序 write1→complete1→write2→complete2→idle；编码重入中队首尚未准备好也不能提前 idle。普通调用未注册观察者时，原保存行为不变。

## 重复请求、冲突和重入

相同窗口、会话、文档、revision 与意图的重复请求 joined 到同一个 requestID；所有调用方分别收到一次完成结果，共享同一份一次性能力。已有授权时也只能消费一次。不同意图立即返回 conflict/denied，保留原请求和原提示，不把 close 升格为 applicationExit，也不借用另一替换 URL 的授权。

已有请求版本过期时，先使它失效，再解析最新请求；requestID+phase 共同过滤迟到、重复提示及保存回调。取消、失败和失效在回调用户代码前清理条目，避免旧请求长期占用窗口。

授权消费在 MainActor 同步核验并交给执行器，中间没有 await。外部操作检查也可能同步重入：测试先复现 2 组共 6 个失败断言，发现检查期间编辑或取消/新请求可导致旧授权误执行/误删新请求。修复后在外部检查之后重新验证 revision 和当前 Entry 实例，再消费。提示 dismiss 引起的编辑/重入也有独立测试。

这里没有应用级退出队列。applicationExit 仅表示一个窗口文档的离开意图，完整多文档收集决定/取消整轮退出的调度留待 E5；测试执行器不真正退出应用。

## 测试和证据

| 覆盖要求 | 自动化证据 |
|---|---|
| 干净/保存/放弃/取消 | 绑定真实 Session 身份、documentID、revision、检查点及一次性消费 |
| 真正保存 | 调用原服务写 UUID 临时目录；读回编码内容、来源 URL、磁盘凭据及历史 |
| 保存失败/重试 | 注入编码/写入原错误，验证已有文件完整、检查点不移；恢复依赖后重试成功 |
| 首次保存/另存取消 | 注入目标回调，取消不变；重复目标回调不多写文件 |
| 保存交错 | 8 组：实际编辑、undo、redo、回到同 stateID、新建、打开、直接写入、旧 addPage 命令；核对实际写出原快照 |
| generation | 相同 stateID 不同 generation 拒绝旧请求，保留真实已保存状态；新请求可恢复 |
| 消费前状态变化 | 编辑、undo、redo、同状态往返、新文档、换 Session 共 6 组拒绝旧授权 |
| 重复与冲突 | 提示中、目标选择中及真实 writer 中重入，单提示；close/exit/replace 不混用 |
| 过期回调 | 取消后旧提示、目标选择、真实保存结果及重复回调不影响新请求 |
| 能力与执行 | 新构造的相似能力不能匹配；一次消费；消费回调中再发请求不被旧请求清理 |
| 取消不改窗口/文档 | 文档字节、URL、检查点、Undo/Redo、选择、缩放、搜索、Inspector、状态栏及 WindowState/Session 身份一致 |
| 失败后恢复 | 取消、保存失败、版本失效、冲突解除后均能重新请求，无永久 busy |
| 所有权/窗口隔离 | Session 弱引用可释放；目标消失可清理；两窗口与替换意图独立 |
| 保存准备/队列边界 | 真正的 encoder/writer 重入；未准备的队首不误报空闲，排队后续保存不提前授权 |
| 保存事实不丢失 | 保存成功/失败同时请求失效分别保留 receipt/confirmation 或原 Error |

测试数量按函数计算，参数化输入不重复累加。最终新增 **31 项**，包含多组参数化场景。所有文件仅写独立 UUID 临时目录并在测试后清理；无随机延时、sleep、原生 Sheet 或 GUI 驱动。

实施记录：先写 6 项关键测试，基线缺少 E1 接口时不能编译；实现后 6 项通过。扩展到 21、29 项均通过。保存结果接口补强先通过测试确认缺少对应结构化结果，再增加保留磁盘事实的分支和失败交错测试。最终消费重入复现失败后修复，**31 项定向通过（约 0.049 秒）**。

**最终完整 swift test：308 项通过，0 失败、0 跳过；277 个既有测试函数全部保留，新增 31 项。两个 Qt 探针均实际启用。** s1ActualQtTypeManagerRoundTrip、matchesOriginalQtConfigGeometryFixtures 及原稀疏配置对照继续通过，E0 的全部 8 项桥接回归通过。最终测试约 1.057 秒。S2-A/B/C/D 和 E0 源码/旧测试未弱化。

日志：

- 修改前 `/private/tmp/qetrc-e1-baseline.log`（277 项）。
- 初始缺接口 `/private/tmp/qetrc-e1-before.log`；首批 `/private/tmp/qetrc-e1-core.log`。
- 消费重入失败 `/private/tmp/qetrc-e1-reentry-before.log`（2 组、6 个失败断言）。
- 最终定向 `/private/tmp/qetrc-e1-targeted-final.log`；完整 `/private/tmp/qetrc-e1-final-full.log`。

临时日志可能被系统清理。测试中的提示/目标选择/执行器均为确定性测试实现；保存成功验证走真实服务与临时文件，不能据此声称正式 AppKit 关闭保护或 E4 GUI 已通过。本轮没有启动应用或执行 GUI 操作。

## 范围审计、提交及保留边界

upstream **710/710 SHA-256 一致**，legacy-mac 工作区干净。修改前记录 51 个既有 Sources/Tests/Package/Packaging 文件；除明确允许的 DocumentSaveService 外，**50 个保护文件全部一致**，包括 Session、WindowState、Workspace、App、E0 三个桥接/探针文件、全部旧测试、Domain、Renderer、时间/绑定及其他业务算法。git diff --check 通过。

本地独立提交仅包含上表 6 个文件；提交号见 Git 历史及交付报告，不推送远端。

E1 在限定范围内通过验收。保留边界：

- 原生关闭/退出仍维持 E0 默认行为，尚未使用该协调器；正式三按钮提示和原生执行器未实现。
- 未提供多文档退出调度、文件身份登记、导入诊断保护、外部变更协调或跨 Session 文件锁。
- 协调器的取消不取消已进入原保存服务的写盘；它只能使离开请求和迟到目标选择失效。同步 MainActor I/O 及兼容写入口风险沿用原基线，不声称真实后台并发已验证。
- 外部冲突检查当前只是注入点，未来需接入真实文件操作状态；依赖应遵守 MainActor 和回调协议。未回调请求由显式 cancel 回收，不引入自动超时。
- 旧公开写入口未迁移为事务；直接写入修订追踪和历史限制不变。请求失效采取重新申请策略，不自动替用户重复提示或丢弃新编辑。
- S1 实际 Qt GUI 往返、E0 其他系统版本及 Sheet 草稿边界保持原待验状态。

完成提交后立即停止，不进入 E2–E6。
