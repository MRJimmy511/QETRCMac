# E2：导入诊断保留与原始来源覆盖保护验收

实施日期：2026-10-16；收尾复核：2026-10-17（Asia/Shanghai）。基线 `57bb8a5`，开始时 Git 工作区干净。结论：**E2 限定范围自动化验收通过**。没有进入 E3–E6，没有启动应用或声称完成新的 GUI 验收；S1 实际 Qt GUI 往返仍待验。

## 文件与职责

以下路径相对于 `Sources/QETRCMac/`：

| 文件 | 修改目的 |
|---|---|
| Application/DocumentLoadService.swift（新增） | 文件读取、有限结构预检、带诊断解码及暂存加载结果；成功后才提交替换 |
| Application/ImportedDocumentSource.swift（新增） | 会话级来源路径、解析路径、卷号/文件号及诊断/策略元数据 |
| Compatibility/ImportSafetyPolicy.swift（新增） | 独立于 Severity 的覆盖策略与受保护来源错误 |
| Compatibility/ImportStructureValidator.swift（新增） | 拒绝已确认会被旧解码路径静默清空/跳过的错误结构 |
| Compatibility/ImportDiagnostic.swift | 诊断代码改为开放 RawRepresentable 类型，保留未来代码并保守处理 |
| DocumentSession.swift | 保留成功加载的安全元数据，提供统一写目标验证；替换文档时重置 |
| DiagramWorkspace.swift | open 使用加载服务；保存受保护来源时要求另存；共享导出边界检查 |
| Application/DocumentSaveService.swift | 编码前和实际写盘前验证来源保护；不改变 FIFO 和检查点语义 |
| Application/DocumentLifecycleSaveAdapter.swift | 受保护来源改走现有可注入另存目标选择，不改变 E1 状态机 |

其他新增：`Tests/QETRCMacTests/ImportSafetyTests.swift`、`Tests/Fixtures/Compatibility/E2/` 下三个 JSON 夹具及说明、本文档。既有测试没有修改。

## 数据流和安全策略

Workspace.open → DocumentLoadService → 结构预检 → decodeWithDiagnostics → 暂存文档及 DocumentImportMetadata → Session.replaceDocument。任何读取、JSON 解析、预检、解码或来源身份捕获失败，都不提交替换。错误状态栏可以更新，但文档、documentID、revision、检查点、Undo/Redo、sourceURL 和窗口选择保留。

Session 是唯一权威文档所有者。LoadedDocument 是提交前暂存结果，不建立第二套可变文档。importMetadata 是只读会话元数据，不写入 JSON、不加入快照历史、不伪造脏状态。编辑、直接写入和 Undo/Redo 不清除保护；成功另存只改变活动保存目标，仍保留原始来源保护。打开另一份文档替换元数据，新建文档清空元数据。

| 诊断 | 策略 |
|---|---|
| unknownPassenger | 提示，原始整数保留，允许正常保存 |
| legacyTypeConfig | 提示，完成兼容迁移，允许正常保存 |
| conflictingTypeConfig | 要求另存，禁止覆盖原始来源 |
| skippedTrain / skippedTimetableStop / defaultedTime | 要求另存，禁止覆盖原始来源 |
| 未知代码 | 保守要求另存，禁止覆盖原始来源 |
| 结构或解码无法建立可信文档 | 拒绝加载，保留原会话 |

未知代码在策略测试和真实 Session/保存服务测试中通过构造未来诊断注入；不声称当前解码器已经产生不存在的新诊断。无诊断只表示未发现当前已知保护条件，不等于所有可能数据均已证明无损。

## 静默丢弃复现与有限修复

修改前先使用已有接口运行两项复现：损失性导入后直接调用保存服务会覆盖原文件；错误 trains 容器被当作空数组并替换当前会话。两项测试共出现 **5 个失败断言**，记录于 `/private/tmp/qetrc-e2-before.log`。修复后两项通过。

`invalid-structures.json` 提供 **37 个实际 JSON 文档**，每个包含预期错误字段路径。覆盖 trains/timetable、line/lines/stations/tracks、rulers/nodes、forbid/nodes、pages/config/railways、routings/circuits/order、paths/segments/rulers、filters 字符串列表、tag_manager/tags，以及 config/margins/options/UI/checi/tags 的错误容器和关键记录缺项。天窗时间使用原 minutes 解析判断会被跳过的记录，未修改时间算法。

预检只处理明确的已知容器和会被 compactMap 丢弃的关键记录。字段缺省与显式错误分开：合法缺省、空容器、未知扩展、ordinate:null、显式零值继续允许；已知容器显式 null 不等同合法缺省。列车缺车次、时刻缺站名仍走已有 skipped 诊断并允许查看/另存，没有改成全面拒绝所有损失性导入。

`valid-defaults.json` 三组夹具和 `diagnostics.json` 七组夹具提供正例与策略对照。S1 八组稀疏配置经新的实际加载/保存路径验证，包括零线宽/线型、部分画笔、未知字段与配置保留。

## 保存、另存与导出证据

- 普通保存受保护原文件会请求另存；选择原路径被服务拒绝；取消不改变检查点、URL 或历史。
- 直接调用 Session.saveService 也受保护：编码前拒绝，实际写盘前再次检查；测试在编码期间把安全目标换成原文件符号链接，确认 writer 没有调用。
- 六组真实文件别名测试覆盖同路径、规范化路径、文件符号链接、目录符号链接、符号链接与点路径、硬链接。断言要求具体 ImportSafetyError，不以其他 I/O 失败冒充保护成功，原始字节不变。
- 捕获的文件移动后仍按文件身份受保护；加载用的符号链接重新指向其他文件时，捕获来源和当前逻辑来源均受保护。
- 成功另存到其他文件后新目标正常保存，但旧来源仍被拒绝。另存不会删除来源元数据或 Undo/Redo。
- 七种扩展名的导出负载通过实际共享 writeExport 边界测试（TRC/TRF/CSV/PNG/PDF/JSON/PYETGR），禁止覆盖来源的硬链接别名；其他目标允许，且不推进完整保存检查点。这里验证的是导出写入边界，不冒充七种格式 GUI 导出的端到端验收。
- 保护失败后再保存安全副本能够恢复并按原序列完成，未改变 S2-C 顺序与确认语义。E1 保存适配器选择安全目标并走真实服务测试通过，E1 核心状态机没有修改。

## 测试与审计

新增 **19 个测试函数**，包含参数化场景；数量按函数计，不将 37 个结构输入重复累加。定向 19 项通过。完整 **327 项通过，0 失败、0 跳过**，原 308 项全部保留。所有文件写入均为独立 UUID 临时目录，测试后清理，无真实运行图写入、随机延时或 GUI 操作。

两个 Qt 探针实际启用：

- `QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe`
- `QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe`

`s1ActualQtTypeManagerRoundTrip`、`matchesOriginalQtConfigGeometryFixtures` 通过；E0 桥接、E1 状态机及 S2-A/B/C/D 原回归继续通过。探针不等于实际 Qt GUI 往返。

日志（临时目录可能被系统清理）：

- 修改前完整基线：`/private/tmp/qetrc-e2-baseline.log`，308 项。
- 失败复现：`/private/tmp/qetrc-e2-before.log`。
- 初步修复：`/private/tmp/qetrc-e2-core.log`。
- 别名具体错误验证：`/private/tmp/qetrc-e2-alias-exact.log`。
- 最终定向：`/private/tmp/qetrc-e2-targeted.log`，19 项。
- 最终完整：`/private/tmp/qetrc-e2-final-full.log`，327 项，约 1.216 秒。

upstream **710/710 SHA-256 一致**。修改前记录 55 个既有源码/测试/Package/Packaging 文件哈希；上述 5 个既有源码按计划修改，另外 **50 个保护文件全部一致**。Domain、时间/绑定/业务算法、Renderer/Canvas/Export、WindowState、事务/历史、E0 桥、E1 核心和全部旧测试未变。git diff --check 通过。

2026-10-17 收尾复核：HEAD 仍为 `57bb8a5`，最终完整与定向日志可读取，两个探针的通过记录可核验；源码、测试代码和 JSON 夹具均未在最终测试后修改，仅补充文档，因此不重复运行已通过的完整测试。重新校验 upstream 710 项及 50 个保护文件均一致。legacy-mac 没有已跟踪修改，但出现未跟踪的 `.DS_Store`；保持原状，不删除、不纳入提交。主仓库忽略的 Tests/.DS_Store 亦不纳入提交。

## 保留边界与阶段结论

1. 本阶段仅为 Session 级来源保护。另一 Session 未持有该来源元数据时不受此策略限制；有显式测试记录此边界，但不实际跨 Session 覆盖文件。E3 才处理全局文件登记与写入预约。
2. 文件身份使用 Foundation 路径解析与卷号/文件号，覆盖可确认别名，不提供外部进程并发改名/替换时的原子身份校验与写入协调；检查与实际写盘之间仍有外部竞争窗口。
3. 预检是有限防线，不是完整格式验证器。直接使用旧 QETRCFileDecoder 仍是旧宽松 API；完整 Workspace.open 已经过加载服务，未全面迁移部分合并/业务导入接口。没有声称所有标量默认值或未来字段语义均无损。
4. 读取时预检与旧解码器各解析一次 JSON，保留现有兼容实现；TRC 保持原解码与另存流程，未宣称已建立全面 TRC 诊断。
5. 未接入 E4 原生保存/放弃/取消流程，未实现 E5 多文档退出；E0 行为和 E1 核心语义不变。S1 Qt GUI 待验保留。

**E2 满足本轮限定验收标准。** 创建独立本地提交，不推送；提交号见 Git 历史及最终交付报告。提交后立即停止，不进入 E3–E6。
