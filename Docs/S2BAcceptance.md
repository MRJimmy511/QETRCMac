# S2-B：文档事务、状态身份与快照历史验收

日期：2026-10-15（Asia/Shanghai）。基线 `ea0f231`，开始时工作区干净。S1 实际 Qt GUI 往返仍待验，本批次不处理。

## 实施范围及文件

| 文件 | 职责变化 |
|---|---|
| DocumentTransaction.swift（新增） | 不落盘的 DocumentStateID、DocumentRevision 和事务描述/changed/unchanged 结果 |
| DocumentSession.swift | 唯一权威文档、唯一快照历史、事务提交、状态身份、generation、保存检查点及旧命令桥 |
| DocumentHistory.swift | 原有有界快照历史保留，条目增加状态 ID/操作名称；原值快照 API 包装同一组栈；支持观察历史状态 |
| DiagramWorkspace.swift | 8 个实际编辑入口迁移；撤销重做、脏状态和检查点转发；其余业务命令保留兼容实现 |
| DocumentTransactionTests.swift（新增） | 18 项事务回归，含 8 种真实编辑及 7 种无变化/无效输入参数化用例 |
| DocumentSessionTests.swift | 仅更新两处与本阶段新保存状态语义冲突的断言，增加状态身份断言 |
| Docs/S2BAcceptance.md（新增） | 本记录 |

没有新增 UndoManager、文件服务或窗口生命周期实现，没有修改 Domain、时间模型、绑定、Renderer、兼容编解码或业务算法文件，没有 UI 扩展。

## 状态和事务语义

- `currentStateID` 是 UUID 包装值，表示当前文档状态；撤销/重做恢复快照原有 ID，分支编辑产生新 ID。
- `generation` 从 0 开始，在提交、撤销、重做、打开/新建替换或兼容写入时递增，不因恢复旧状态回退。它不是编辑次数，也不用于判断脏状态。
- `DocumentRevision` 包含 stateID 与 generation，用于拒绝过期的保存完成标记。即使撤销回同一状态 ID，旧 generation 的标记也会被拒绝。
- `savedStateID` 表示已确认检查点；`isDirty` 仅由 currentStateID 与 savedStateID 比较得出。初始化/打开/新建接受的基准也设为干净，初始化基准不代表文件已经写入磁盘。
- 事务在临时值候选上执行。闭包只能编辑该候选，并根据自己拥有的字段明确返回 changed/unchanged；throw、unchanged 或事务拒绝不提交候选、不记录历史、不清空 redo。已迁移入口使用字段/规则数组比较，没有逐输入 JSON 全量比较。
- 嵌套事务返回拒绝。若闭包通过兼容接口写了权威文档或替换文档，generation 校验阻止过期候选覆盖它；这种越界写入本身不受事务回滚保护。
- 只有成功提交才在原快照历史记入旧状态、清空 redo、发布新文档和身份。8 个入口均检查提交结果后才设置成功状态/选择。
- 事务值候选和历史快照不是第二份权威文档，不存在需要同步的第二套文档所有者。应用源码只有 Session 创建 DocumentHistory，Workspace 不再持有历史实例；只有 DocumentHistory 内的一组 undoStack/redoStack。

例：保存 B 后撤销恢复 B，generation 继续增加，但文档应干净：

| 操作 | currentStateID | generation | savedStateID | isDirty |
|---|---|---|---|---|
| 初始化 | A | 0 | A | false |
| 编辑 | B | 1 | A | true |
| 保存 B 成功 | B | 1 | B | false |
| 再编辑 | C | 2 | B | true |
| 撤销 | B | 3 | B | false |
| 重做 | C | 4 | B | true |
| 再撤销 | B | 5 | B | false |
| 分支编辑 | D | 6 | B | true（清空 redo C） |

快照仍按原上限 100 条保留；截断历史不改保存检查点，不靠计数或内容相似来误认旧状态。

## 已迁移的真实业务入口（完整名单）

| Workspace 方法 | 比较及提交边界 |
|---|---|
| updateTrainPresentation | 校验空车次/重复车次；比较归一化后的实际编辑字段；车次、交路与径路引用更新作为一个事务 |
| addTrain | 添加列车作为一个事务；成功提交后才改选中列车 |
| setAllTrainVisibility | 已全部相同时直接返回；实际显隐变化提交一次；showAllTrains 通过此入口 |
| addTypeRule | 一次规则追加，一条历史 |
| updateTypeRule | 无效索引或同值规则不提交 |
| removeTypeRule | 无效索引不提交 |
| moveTypeRule | 校验索引/目标范围，比较移动后的规则数组；原位移动不提交、不清空 redo |
| updateTypeStyle | 比较实际目标样式，保留原有限值及缺省样式语义；同值不提交 |

这些入口通过测试验证每次成功编辑 generation 恰好加 1、存在事务名称、一次 undo 恢复原 stateID、一次 redo 恢复编辑 stateID。不是只增加事务类型或只测试人工构造闭包。

## 旧操作与可写接口的兼容边界

**除上述名单外，不能宣称其他编辑已获得原子事务、失败回滚或无变化保护。**

1. 原有 `captureUndo()` 转到 `session.captureLegacyUndo()`，与事务使用同一个快照栈；它仍提前记录，旧命令失败或无变化时仍可能产生无效历史并清空 redo。例如页面/线路/站点/标尺/天窗/交路/径路/标签/筛选器、大部分批量操作、复制删除、时刻调整等尚未事务化。
2. autoSetBusinessStops、correctAllTimetables、greedyPlanSelectedTrain 的算法未改变，只将“操作前快照、操作后记录”改为带原状态 ID 的兼容快照。无变化或失败的原地借用仍可能被保守标脏，不保证回滚或保持 redo。
3. TRF、车站 CSV、标尺 CSV、天窗 CSV 导入等原先未建立历史的路径仍未补成事务；直接写入会标脏并失效 redo，但不会凭空制造可撤销步骤。时刻表/基本信息 CSV 导入仍走原来的先解析、再兼容捕获路径。
4. `session.document`、`workspace.document` 和直接文档 Binding 仍可写。每次直接赋值或借用保守生成新状态、递增 generation 并清空 redo；同值写入也可能标脏，不能自动判别无变化或补齐 undo。此接口被明确标注为兼容逃生口，不是统一事务入口。
5. Workspace.isDirty 的旧写入口仍保留：true 桥接保守标脏，false 接受当前修订为检查点。它没有磁盘验证能力，新业务不得用它代替实际保存成功通知；本次实际保存路径改用带修订验证的标记。
6. 事务闭包必须只改候选值并准确报告 changed；未深拷贝 `[String: Any]` 中任意外部可变引用对象，也不回滚闭包自行执行的外部副作用。现有迁移只编辑明确的值字段，不修改此类对象。

这些边界避免为剩余命令全面改写 Workspace。状态管理/历史所有权已经统一，不等于所有业务入口均已安全事务化。

## 保存、打开与撤销接入

文件编码、`.atomic` 写入、保存面板和 sourceURL 管理均留在原 Workspace。本次只在原写入前取 DocumentRevision，成功写入后调用 markSaved(ifCurrent:)；失败不移动检查点、不清空历史。旧修订标记会被拒绝，不把当前新文档误置干净。

打开只有在原解码成功后替换 Session 文档，产生新状态、递增 generation、清空同一历史并接受新基准；失败保留原文档和历史。新建同样重置。Undo/Redo 通过 Session 恢复文档与原 ID，Workspace 仍按原行为清除列车选择、选择首个页面及更新状态文案，不再无条件置脏。

## 测试与证据

- 修改前完整基线：212 项通过，0 失败，无跳过，启用两个既有 Qt 探针。
- 先建立事务/检查点/实际业务测试；S2-A 缺少接口时不能编译通过。实际业务迁移前，3 个测试函数共复现 20 个失败断言，涉及无效历史、redo 丢失以及缺少事务元数据。
- Session 核心定向：11 项通过。最初带 `^` 的过滤器没有匹配测试，未计为通过，修正过滤方式后才取得该结果。
- 列车组迁移后，实际业务定向剩余类型移动的 6 个失败断言；类型规则组迁入后，与 S2-A/既有编辑历史联合 35 项通过。
- 最终审查补充过期候选和嵌套拒绝测试：先复现嵌套 addTrain 被拒绝后仍修改成功文案的问题；8 个入口检查提交结果后，最终定向 30 项通过。
- **最终完整 swift test：230 项通过，0 失败，无跳过；两个 Qt 探针均启用，测试执行约 0.806 秒，增量构建约 2.87 秒。** 230 = 212 个既有函数 + 18 个新增函数；参数化输入不另行累加。
- 新测试覆盖异常/无变化候选不发布、redo 保留、身份恢复与 generation、分支编辑、历史截断、检查点干净状态、过期检查点拒绝、打开/新建失效、直接写入边界、8 个实际入口及 7 类无效/同值输入、引用同步、混合新旧历史、真实临时文件保存成功与失败。
- S2-A 两处“undo/redo 后永远脏”的断言改成精确的“回到检查点则干净”，并同时断言 currentStateID==savedStateID；原测试函数、文档内容、文件输出、Session 身份及其他断言保留。没有删除或跳过既有测试，没有放宽业务结果。
- 测试只写 UUID 临时文件/目录；没有覆盖真实文件，未执行 GUI 操作。Qt 探针仍不能替代实际 Qt GUI。

最终日志：`/private/tmp/qetrc-s2b-verification.BardPn/final-full-swift-test.log`。同目录保留 baseline.log、workspace-before.log、session-targeted.log、rejection-before.log、final-targeted.log；临时文件可能被系统清理。

```sh
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe \
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe \
swift test
```

探针路径是既有临时构建产物；需要重新构建时使用原 Tests/QtReference 脚本。没有为本批次修改探针或 upstream。

## 范围、哈希与最终结论

upstream 710/710 SHA-256 一致，legacy-mac 工作区干净。对除计划改动的 Workspace、Session、History、DocumentSessionTests 外的既有 Sources/Tests/Package.swift 共 35 个保护文件，修改前后 SHA-256 全部一致，包括 Domain.swift、TrainRailwayBinding、DiagramCanvas、DiagramExport、TrainOperations、TimetableInterpolation、全部其他业务算法、UI/App、S1 测试与兼容层。`git diff --check` 通过。

**S2-B 本批次的事务基础和 8 个入口分组迁移验收通过。** 所有权与历史统一、状态身份/修订/检查点行为有自动化证据；旧命令及可写逃生口未全面事务化，仍有上文明确列出的风险，不宣称“所有修改都已受保护”。S1 实际 Qt GUI 往返继续待验。

独立本地提交仅包含本记录列出的 7 个文件，提交号见交付报告及 Git 历史；不推送远端。提交后立即停止，S2-C 至 S2-F、其余命令迁移及其他修复均等待新授权。
