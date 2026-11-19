# S2-C：完整文档保存服务与磁盘检查点验收

日期：2026-10-15（Asia/Shanghai）。基线 `d40e4b9`；开始时 Git 工作区干净。已阅读 S2-A/S2-B 实现及验收记录。本批次只处理保存服务和必要的保存边界保护，S1 Qt GUI 往返仍待验。

## 修改文件及最小范围

| 文件 | 实际用途 |
|---|---|
| Application/DocumentSaveRequest.swift（新增） | 不可变编码请求、成功写盘凭据、当前状态确认结果 |
| Application/DocumentSaveService.swift（新增） | Session 内同步 FIFO、编码、原子写入、原错误传递、成功凭据及过期结果分流 |
| DocumentSession.swift | 文档身份、唯一保存服务、sourceURL、最近已确认凭据与磁盘检查点 |
| DiagramWorkspace.swift | 保留 save/saveAs 接口，转发 sourceURL，接入服务和目标选择；保护旧脏标记桥；导出与完整保存分离 |
| Domain.swift | 仅编码返回处新增 3 行 JSON 合法性检查，防止已复现的 NaN 导致进程异常退出 |
| Tests/QETRCMacTests/DocumentSaveTests.swift（新增） | 26 个保存回归测试函数，含参数化路径和确定性交错 |
| Docs/S2CAcceptance.md（新增） | 本记录 |

最初计划不改 Domain；实际 NaN 编码复现触发 Foundation 的 NSException（测试进程 signal 6），Swift catch 无法捕获。按本轮编码失败要求，追加上述 3 行最小校验，将非法 JSON 转为 EncodingError；不拆模型、不改字段/算法，原复现测试保留。没有搬迁其他文件或改 Package.swift。

## 调用关系和所有权

Workspace.save/saveAs → Session 唯一 DocumentSaveService → 捕获修订及值快照 → 既有 QETRCFileEncoder → 不可变编码 Data → Data.write(options: .atomic) → 磁盘凭据 → Session 确认检查点 → Workspace 状态文案。

Session 仍是唯一可变 DiagramDocument 所有者，DocumentHistory 原样保留，保存不入栈、不清空任何历史。队列仅持有不可变请求 Data 和元数据；编码用的临时值快照不成为第二个权威文档。sourceURL 的存储移到 Session，Workspace 原接口计算转发，不维护第二份 URL。

每个 Session 创建并持有不可替换的保存服务。其 writer 默认使用 Foundation 原子写入，编码器默认使用既有完整 qETRC JSON 编码器；注入依赖仅用于确定性失败/交错测试。写入期间按 macOS API 申请并释放 URL 的 security-scoped resource 访问，不新增书签、文件协调或权限绕过。

## 请求和身份

一个保存请求包含 request UUID、FIFO sequence、文档身份 documentID、DocumentRevision（stateID + generation）、目标 URL 及已经编码的不可变 Data。完整保存只接受本地 .pyetgr/.json 目标。正常保存使用当前 sourceURL；未命名或从 TRC 打开的文档进入现有另存面板。

documentID 在 Session 初始化时创建，每次打开/新建替换文档时更新；普通编辑、撤销和重做不变。Session 对象不变也不能让旧保存结果归属到新文档。

另存面板开启时绑定 documentID；用户选定目标后才创建保存请求，捕获那一刻的当前内容和修订。同文档在面板期间的编辑按确认时内容保存；取消不建立请求。若面板期间打开/新建了另一文档，旧面板回调失效。

成功写入后，凭据保留写出的 documentID、原修订、目标、请求序号和字节数，不把原请求 generation 改成当前值。服务的 lastDiskWrite 记录最近物理写入，即使写完时窗口已换文档；Session.lastConfirmedSave 只接受属于当前文档、序号更新且 generation 不来自未来的凭据。

## generation、磁盘事实与脏状态

S2-B 的 `markSaved(ifCurrent:)` **保持原严格约束不变**：必须 stateID 和 generation 均匹配。旧 generation 不获得 currentRevision 确认，既有拒绝过期标记的测试未修改。

新增 `confirmDiskWrite` 处理的输入是服务已经实际写入成功的凭据，而不是未经写盘的修订声明。它先校验文档身份、序号和 generation，再区分：

| 写入结束时状态 | 确认类别 | 检查点与结果 |
|---|---|---|
| 同文档、stateID/generation 均未变 | currentRevision | 严格 markSaved 接受；savedStateID=写出的状态，干净 |
| B 写出成功、当前已编辑为 C | interveningChanges(false) | 记录磁盘 B；C 仍脏，sourceURL 指向确实写入的目标 |
| B 写出成功、期间撤销到 A | interveningChanges(false) | 磁盘 B 成为检查点；当前 A 脏，而不是错误沿用旧 A 检查点而显示干净 |
| A 写出成功、期间重做到 B | interveningChanges(false) | 磁盘 A 是检查点，当前 B 脏 |
| B 写出成功，编辑 C 再撤销回 B，generation 已变 | interveningChanges(true) | 旧修订声明仍拒绝；单独记录真实写盘 B。当前内容确为 B，因而与磁盘一致而干净，不冒称 generation 未变化 |
| 期间打开/新建另一文档 | differentDocument | 仅服务保留旧磁盘凭据；新文档 URL、检查点、修订、历史和文案不受影响 |
| 重复/较早序号或未来 generation 的凭据 | superseded | 不改当前检查点 |

因此 savedStateID 表示活动完整文件实际写出的状态，而 generation 用于识别交错和过期声明；不能将二者合并成一个“保存成功”布尔值。当前脏状态仍按 currentStateID 与 savedStateID 比较，撤销回真实保存状态即可恢复干净。

初始化/打开接受的初始基准仍沿用原来的干净语义；它不等同于发生过完整文档写盘，lastConfirmedSave 可为空。

## 串行与取消的边界

实现为 **MainActor 同步 FIFO**，没有后台 Task、异步文件 I/O 或跨线程并行能力。

- 调用先预留队列位置，再编码该次捕获的快照。编码器重入发起后续请求时，尚未准备完成的队首阻止后续请求抢先写盘。
- 活跃写入期间的再次保存立即捕获并编码为不可变 Data，加入队列；isWriting 保证实际 writer 深度最大为 1。完成回调结束后再处理下一请求，保持提交/完成次序。
- 同 URL 按 B→C 写入，最终是 C；不同 URL 各自写入请求内容，活动 sourceURL 和检查点归属最后成功请求。前一个文件仍保留其成功写出的内容。
- 编码或写入失败按原 Error 完成该请求，继续处理后续队列，不错误更新 URL/检查点。
- 已排队但尚未写盘的旧 documentID 请求在替换文档后取消；已经在 writer 内完成的旧写入记录为事实，不把结果套到新文档。
- 默认同步写入会阻塞当前 MainActor，用户不能像后台异步 I/O 那样一边写盘一边正常操作同一 UI。编辑/撤销/打开交错由同步测试钩子确定性触发，证明边界逻辑，不宣称验证了真实后台并发。

没有使用 sleep、随机延时或只靠调用恰好先后执行来声称并发保护。

## 保存、错误及导出

普通保存与另存使用同一服务；只有写入 API 成功返回后才确认 sourceURL/检查点。另存失败不把新 URL 记成来源；另存取消不改文档、URL、修订、检查点或历史。写入成功但当前仍有修改时，原状态栏明确保留“当前仍有未保存修改”的提示。

编码器先验证实际待编码根对象，非法 JSON 抛 Swift 错误且不调用 writer。服务传递原编码/写入 Error；原子写入不预先删除或截断现有目标。测试在独立临时目录真实设置父目录权限 0500，验证 Cocoa fileWriteNoPermission、原文件字节完整、检查点不变；测试结束恢复 0700 后清理。

TRC/TRF/CSV、图片/PDF及 .pyetgr 部分投影导出通过独立 writeExport 边界，完全不调用完整保存确认，不推进 URL、检查点、generation 或历史。为避免投影写盘却留下失真检查点，导出拒绝覆盖当前活动 .pyetgr/.json 文件（标准化并解析符号链接后比较路径）；用户需选其他导出目标。原投影/绘图/CSV/TRC 编码算法未变。

## 旧兼容写入覆盖

- 保存以 Session 的真实文档和 revision 为依据，不使用 Workspace 手动脏标记决定要写哪些内容。
- 旧页面命令、旧站点命令、线路导入合并实际走兼容捕获/写入；测试在 writer 边界执行这些真实入口，保存原快照、记录旧写盘状态，当前新状态保持脏。
- session.document、workspace.document 直接写入，以及 legacy isDirty=true 标脏均已交错测试。S2-B 的借用/赋值修订追踪继续生效。
- 旧 isDirty=false 写桥改为忽略，不能未经磁盘写入推进检查点。修改前测试复现 2 个失败断言，修改后通过。
- 旧命令没有全面事务化；其失败回滚、同值借用保守标脏、无效历史等 S2-B 风险仍存在，保存服务不声称修复这些编辑问题。

## 测试、复现与结果

| 要求 | 自动化证据 |
|---|---|
| 正常保存、首次保存 | Workspace.save 实际调用服务，读取临时文件并核对内容/修订/检查点 |
| 另存成功/失败/取消 | 注入面板选择回调；校验旧文件、目标、URL、文档、检查点和 Undo/Redo |
| 旧文件面板 | 新建后执行旧回调，不产生文件或误保存新文档 |
| 不可写路径/原子失败 | 真实父目录权限拒绝，验证原字节保留及原 Cocoa 错误 |
| 编码失败 | 真实 NaN 输入原先导致 NSException；新增 3 行校验后返回错误，writer 调用数为 0，原文件不变 |
| 写入异常/目标状态 | 原错误注入传播；真实目录、缺失父目录、父路径是文件三组失败 |
| 保存期间编辑 | 事务、旧页面、旧站点、导入合并、Session 直写、Workspace 直写、旧标脏 7 组 |
| 保存期间 undo/redo | 写出的旧内容与 savedStateID 一致，当前不同状态脏；返回实际保存状态后干净 |
| 同 stateID、不同 generation | 严格旧 API 拒绝；结果明确分类 interveningChanges(true)，凭据仍保留原 generation |
| 连续同/不同 URL 请求 | writer 重入真实排队，写入序列 B→C、writer 最大深度 1、最终文件与目标正确 |
| 编码重入 | 先预留位置，确保编码中的后续请求不能抢先写盘 |
| 首次失败、队列续跑 | 首次 writer 错误，后续请求仍成功且最终数据为 C |
| 保存时 open/new | 活跃旧请求成功只记磁盘事实；队列旧请求未写入即取消；新文档状态不变 |
| 历史保持 | 保存时同时存在 undo 和 redo，保存后均保留，往返检查点正确 |
| 导出隔离 | TRC/TRF/CSV/PNG/PDF/pyetgr 投影共同写入边界不改检查点；同路径覆盖另有 2 组先失败后通过复现 |
| S1 保存兼容 | 8 组原始稀疏 config 经真实文件保存，未知根字段、部分画笔扩展、缺失字段、显式零值保持 |

面板测试执行的是实际 Workspace 的注入选择/取消回调，没有打开原生面板，不计为人工 GUI 验收。导出格式参数测试使用固定负载验证共享写入边界和检查点隔离，不冒充图片/PDF 视觉验收；原有编码/绘图测试仍在完整回归中运行。

修改前基线 **230 项通过，0 失败、无跳过**（约 0.860 秒）。保存核心定向 13 项通过；初次全部保存测试 25 项通过；补充投影覆盖复现 4 个失败断言后，最终保存定向 **26 项通过**（约 0.070 秒）。

**最终完整 swift test：256 项通过，0 失败、无跳过；两个既有 Qt 探针均启用。** 测试执行约 0.883 秒、增量构建约 0.44 秒。256=既有 230+新增 26 个测试函数，参数化输入不另外累加。既有测试文件均未修改，未删除、跳过或放宽任何断言。

完整日志在 `/private/tmp/qetrc-s2c-verification.9P9eiV/full-swift-test.log`；同目录保留 baseline.log、legacy-bridge-before.log、export-overwrite-before.log、final-save-targeted.log。NaN 初始 signal 6 可见工具执行记录，复现测试保留；service-targeted.log 为修复后的定向结果。临时文件可能被系统清理。

```sh
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe \
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe \
swift test
```

探针是既有临时构建产物，来源未变化的 upstream；缺失时使用原 QtReference 构建脚本。Qt GUI 仍未执行，本批次没有修改 upstream/legacy-mac 或启动 GUI。

## 哈希、提交与验收结论

upstream 710/710 SHA-256 一致，legacy-mac 工作区干净。除计划修改的 Workspace、Session 和按本批次编码失败保护要求追加的 Domain 编码检查外，既有 Sources/Tests/Package.swift 共 **38 个保护文件**逐项 SHA-256 与修改前一致，包括 History、Transaction、全部既有测试、时间/绑定/Renderer/其他算法、兼容层、View/App 和 Package。

Domain 唯一差异为编码返回前的 3 行校验：修改前 SHA-256 `aa2c6573e5814ff3cdd9192a39465a7d0bd7e51ee1907b9d7e6a3540b6a96c53`，修改后 `98599b7428c53a97c1dba25735d8f28ea8445a834008a3f65aedcec047c5d752`。不把这个有意变更宣称为哈希一致。

`git diff --check` 通过。独立本地提交仅包含上述 7 个文件，提交号见交付报告及 Git 历史；不推送远端。

**S2-C 在限定的同步保存范围内达到验收标准。** 剩余边界：不提供真实异步/后台保存、跨 Session 同路径写入协调、外部文件变更监控、完整文件协调/版本浏览/自动保存或窗口关闭退出改造；未做断电/磁盘耗尽等文件系统故障实验。服务按 Session 所有权使用，不独立于 Session 生命周期持有。直接注入可变引用对象的模型内容仍不具有通用深拷贝/事务回滚保证；常规 JSON 与现有值字段已验证。原生面板交互及 S1 Qt GUI 往返仍待相应验收。

提交完成后立即停止，不进入 S2-D 至 S2-F，不继续修复其余编辑或业务问题。
