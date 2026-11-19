# S3 前置审查与最小实施建议

日期：2026-10-20（Asia/Shanghai）。本轮仅只读审查与规划归档。

## 1. 结论与当前状态

**具备制定 S3 分批实施合同的基础；本轮没有启动实现，也没有完成 S3 验收。** 既定方向可确认为秒级时间模型。仓库中未找到独立、完整的 Astra S0–S6 原始路线图或 S3 批次合同，无法据此认定全部消费方迁移、异常输入政策和阶段退出门槛已经得到负责人批准。本报告后半部分是建议，待下一轮明确授权。

S1 已由负责人在本对话“ S1 阶段最终验收与签收意见”中正式限定签收。磁盘 `S1FinalAcceptance.md` 保留最初阻塞审计，末尾为修复完成、等待确认；`S1Close001Fix.md` 也停留在确认前。本报告记录后续签收事实，不覆盖这些历史报告，不重新打开已关闭的 S1。签收未承诺完整算法、全格式及全 GUI 等价。

S2-A/B/C/D、E0–E6 已按各自限定范围归档；S2 保存与生命周期安全是 S3 应继承的基础。原 S2 文档中“S1 GUI 尚待验”是当时状态，后续 S1 报告和负责人签收已更新这一事实。

### 工作区与来源身份

| 项目 | 本轮实际核验 |
| --- | --- |
| 主 HEAD | `ffcd778c3018982f89c89d23c55043e8a57e8ba8` |
| 暂存区 | 空，`git diff --cached --stat/--raw` 无输出 |
| 已跟踪差异 | 7 文件，287 行增加、72 行删除；全部为开始前已有修改 |
| 未跟踪文件 | 开始时 1242 个；逐文件清单见 `S3PreflightWorkspaceInventory.txt`，其中包括历轮证据及新增源码/测试 |
| 官方基准 | `8c83b979046224fa6152b1c45b43c61c5fedaf16`，1.9.10 / R81，官方 SARibbon v2.5.7；来源证明见 `S1GUI01ReferenceEnvironment.md` |
| upstream | `Baselines/upstream-s0.sha256` 本轮重新计算 710/710 匹配；未查远端最新版本、未更新冻结源码 |
| 当前源码/测试 | `Evidence/S1Close001/final-source-test-inputs.sha256` 的 94/94 项匹配 |
| 旧保护清单 | `Evidence/S1GUI/protected.sha256` 78 项：71 一致、7 项既有授权变化，无新增保护范围变化 |
| legacy-mac | 原有 `?? .DS_Store` 保持原状 |
| 差异格式 | `git diff --check` 通过 |

七个已跟踪修改是 `QETRCTypeConfigCompatibility.swift`、`DiagramWorkspace.swift`、`Domain.swift`、`WorkspaceView.swift`、`QETRCMacTests.swift`、`S1CompatibilityTests.swift`、`Tests/QtReference/README.md`。未跟踪的重要实现包括页面兼容层、Inspector 删除测试、S1 Closure/GUI/Endpoint 测试及夹具和配置语义探针，不能用 HEAD 单独代表当前验收源码。

本轮仅新增本文和工作区清单；没有操作真实运行图、启动 GUI、运行业务测试、改动源码/测试、提交或推送。

## 2. 证据核验及有效范围

最终完整回归引用历史实际执行结果 **448 通过、0 失败、0 跳过**，本轮没有重跑。当前 94 项输入逐一匹配，日志身份如下：

- `Evidence/S1Close001/full.log` SHA-256：`12d086851e8dcf594d863e9ac42e6ee28be895298ab6a861174cdcd578505192`。
- 94 项输入清单 SHA-256：`d9b257373a4187e94b96667a3226eec913076d2d8ec7812d6c21463ac44a10c8`。
- `Commands.md` 记录两个既有 Qt 探针、配置语义探针及官方端点/股道事件 harness；`full.log` 保留实际相应测试执行结果。`audit-delivery.json` 记录原 439 个测试均在、增加 9 项端点回归。本轮核验记录，没有重新运行或证明临时探针环境仍随时可用。
- 最后端点修复没有重建旧独立 GUI 应用。不得将早期 Inspector 截图称为包含端点补丁的最终二进制测试。

历史 evidence 清单本轮实际重新计算：

| 清单 | 匹配 |
| --- | --- |
| S1B2InspectorFinal | 51/51 |
| S1Close001 | 276/276 |
| S1CompatClosure | 113/113 |
| S1FinalAudit | 41/41 |
| S1GUI | 72/72 |
| S1GUI01 | 93/93 |
| S1GUI03 | 33/33 |
| S1InspectorLayout | 170/170 |
| S1GUI02 | 118/119；唯一差异为已记录的报告追加 |

S1GUI02 原报告备份 SHA `da7e9e54f397911ebe9edd7a09ead01164539c2f1a702a51d345c0796daf3749`，本轮确认现报告仍以原文为完整前缀，追加 1034 字节。没有重写旧清单掩盖变化。S1FinalGUI 的配置/页面截图通过既有报告索引保留，本轮不声称对未列入上述清单的每一截图单独进行视觉复验。

已修复、已有证据的项目：类型默认与部分画笔、页面配置继承、Inspector 布局和删除确认、全新 PageMissing 2→2→2 与比例 62→63、B2 实际 Inspector 选择、缺失 sfz/zdz 的读取/保存及无关编辑保护。索引为 `S1CompatibilityClosure.md`、`S1InspectorLayoutAcceptance.md`、`S1B2InspectorAcceptance.md`、`S1Close001Fix.md`、`S1FinalAcceptance.md`。历史失败仍保留。

## 3. S3 已定范围与尚缺合同

依据：既有对话多次明确“S3 秒级时间模型、S4 统一绑定、S5 核心算法、S6 Renderer”；仓库 `Evidence/E6/FinalArchive/RiskAcceptance.md:31` 同样定义阶段，`S1GUIAcceptance.md:39,57` 和 `S1GUI02Acceptance.md:79,107` 明确时间算法等价未在 S1 证明。

可确定目标：

1. 以冻结官方时间语义为依据，消除“分钟负责计算、秒仅用于保存”的割裂。
2. 保持 Qt JSON 时刻格式与 S1 有效配置/端点语义，迁移不应把未编辑内容错误改写。
3. 沿用 Session 单一所有权、现有事务/历史、保存检查点和文件保护。
4. 用官方对照建立秒级、跨周期、编辑和保存重开的证据。

不能从现有文档确定：

- 是否本阶段迁移全部统计/插值/排图消费者，还是只完成基础类型和明确的编辑入口。
- 无效时间应保留无效状态、拒绝导入还是诊断后回退；旧文件/交换格式各自的边界。
- 计算用展开时间与周期内时刻的存储合同，以及 period_hours=0 的合法保留与计算拒绝策略。
- 是否需要新增用户可输入秒偏移的业务 UI，还是先保持现有分钟偏移界面。
- 正式 S3 退出门槛和分批确认点。

建议限定 S3 为“时间值、编解码、直接编辑和必要消费适配”，完整绑定及算法重新设计仍留后续阶段；凡需要改变算法策略才能通过的场景另列依赖，不能悄悄作为时间类型替换的一部分。

## 4. 当前数据流与官方合同

当前：Qt JSON → `QETRCFileDecoder.clockParts` → `TimetableStop(arrival, departure, arrivalSecond, departureSecond)` → Session 文档 → Workspace 编辑/各算法 → DocumentSaveService 捕获修订和编码数据 → encoder.clock → JSON。

UI `WorkspaceView.swift:510–555` 同时编辑分钟和秒，但各消费方并不一致；`DiagramAnalysis.normalised:338` 已按全秒比较跨周期，其他调用仍可能丢弃秒。不是所有时间实现都缺失秒支持。

官方：

- `upstream/src/data/common/traintime.h`、`traintime.cpp:8–170`：唯一整数秒，默认 -1 表示 null；`isValid(maxHour)` 独立检查范围；允许构造超过 24 小时时刻。
- `TrainTime::secsTo` 是有符号差；`addSecs/addMins` 用传入周期归一化；另有不归一化 API。不能用一个“总是取模”的函数替代全部操作。
- `upstream/src/util/utilfunc.h:37` 的 `qeutil::secsTo` 在负差时补一个周期，与无限 while 展开或普通取模并非任意输入下都等价。
- `upstream/src/util/utilfunc.cpp:46`、`trainstation.cpp:20–53`：官方解析入口及保存；无效时刻可保存空串，不能等同真实午夜。
- `trainstation.h:66`、`trainstation.cpp:60`：停站按完整时间不等判定，停站时长以秒和文档周期计算。

建议 Domain 中建立纯值秒类型，另有明确的时长/展开序列概念。兼容层负责 Qt 解析与表示策略；分钟属性如需暂留，必须是单一值的计算投影，不能继续维护两份权威可变时间。具体类型命名和无效态表达须在首批合同中落定。

## 5. 按风险排序的发现

以下“源码确认”是本轮静态推导，未新增测试、未运行新的失败复现，也不冒充 GUI 结果。

### P1-A：区间交换保留边界时只恢复分钟，可能写出混合时刻

- Swift：`TrainOperations.swift` 的 `exchangeInterval`（约 123–141 行），交换完整站记录后，includeStart/includeEnd=false 仅恢复 arrival/departure，没有对应 second。
- 官方：`upstream/src/data/train/train.cpp:692`，交换的是完整 TrainTime 后再拼接站记录。
- 最小复现：A 起点到达 08:00:10，B 为 09:00:50，交换且不包含起点到达；Swift 静态结果 A 为 08:00:50，官方应仍 08:00:10。终点出发对称。
- 风险：真实业务编辑后持久化错误秒值。原有整数分钟测试通过不能覆盖。
- 验收：四种 include 组合、不同秒、跨周期、长度不同区间、保存重开及一次 Undo/Redo；对照官方实际 Train::intervalExchange。不顺带更改端点更新政策，另行记录其与官方的差异。

### P1-B：宽松解析与秒夹断可能无诊断改变有效时间

- Swift：`Domain.swift:619` 用 split+compactMap，秒夹到 0…59；`834` 保存再夹断。`414–429` 仅解析返回 nil 才发 defaultedTime。
- 官方：`traintime.cpp:8–13,70–86` 由整数秒构造，不独立夹断秒；`parseTrainTime` 同样逐字符解析。
- 最小复现：`08:00:60` 官方构造为 08:01:00，Swift 为 08:00:59，且非 nil，不触发来源保护诊断；`08:00:xx` 等还存在丢弃无效分量后的解释差异。
- 状态：源码可确定此输入结果不同；该类超范围输入属于已披露的异常输入覆盖缺口，不冒称已实测 Qt GUI 合法编辑入口产生它，也不推翻 S1 限定签收。
- 验收：正常 HH:mm[:ss]、25/47 小时、边界59/60、空/null/缺失、非法分隔和超大整数。检查解析值、诊断、覆盖许可和实际保存结果。异常政策确认前不能直接收紧所有旧文件。

### P1-C：同一分钟不同秒在部分业务判定中被忽略

- Swift：`TrainOperations.autoBusiness` 仅比较分钟；`DiagramAnalysis.swift:85–88,329–332` 部分事件生成只按分钟决定是否追加出发；`TrainMetrics.swift:19` 区间时分仅减分钟，速度据此计算。
- 官方：`trainstation.h:66` 全秒停站；`train.cpp:1089` autoBusinessWithoutBound 使用 isStopped；`data/diagram/trainline.cpp:191` 区间运行时间使用 secsTo。
- 复现：中间站 08:00:10 到、08:00:50 发，官方停车40秒，部分 Swift 消费当成通过；区间 08:00:50→08:01:10 为20秒，Swift运行时间为1分钟。
- 验收：停站/通过、业务标记、事件数量、时长和速度分别对照；分钟展示的舍入独立于业务计算。autoBusiness 的其他规则差异不在该单项顺手重写。

### P1-D：周期和秒值在派生算法中丢失，迁移边界必须明确

- `RulerSynthesis.swift:20–23` 默认24小时展开，再用分钟差乘60；`TrainMetrics.swift:14` 未传文档周期。
- `TimetableInterpolation.swift:29–36` 分钟插值、生成秒0；官方 `data/diagram/trainline.cpp:452–483,1707` 简单插值按全秒差和纵坐标比例计算、round 后 addSecs，且秒差等于零时也补一周期。这与 Swift 只在分钟差小于零时补周期还存在独立边界差异。
- `TrainOperations.correctTimetable` 固定加1440且分钟比较；官方 `data/algo/timetablecorrector.cpp:38` 起是带文档周期的另一套纠错流程，绝不能称只替换单位即可算法等价。
- 复现建议：48小时图47:59:50→00:00:10；一分钟内跨周期；等距插值08:00:10→08:01:10，应核对中点秒值；非默认周期标尺生成。
- 处理：S3 先建立调用方清单，区分机械单位适配与算法差异。纠错策略、绑定匹配、插值几何来源分别可能依赖 S4/S5；在未授权前保留实现并明确不能宣称完整秒级算法对齐。

### P1-E：新时间输入若仍逐字符写文档，可能产生多次无效历史

- `WorkspaceView.swift:543–555` 每个可解析输入直接 onUpdate；`DiagramWorkspace.swift:776` updateStop 直接 captureUndo，没有同值提前退出。
- `DocumentSession.swift:40–49` 直接写入逃生口会递增修订并失效 redo；`71–90` 已有事务可以保护 changed/unchanged。
- 复现建议：已有 redo 时重复提交相同时刻，输入半成品/非法值，再取消或失焦，检查历史、generation、保存检查点；这属于旧兼容编辑边界，未认定本轮实际发生新丢失。
- 建议仅将 S3 触及的时间提交做本地草稿校验与一次提交，复用现有事务；不用全面迁移 Workspace。失败/同值不得清空 redo，保存期间编辑仍必须保留脏状态。

### P2：展示与交换路径的风险应保留清单

- `DiagramComparison.swift:37,44` 差异文字只显示 HH:mm，秒差可能被识别却显示成相同文字；需核对用户可理解性。
- CSV/TRC/TRF 已有秒读写路径及既有测试，不应全盘重写；要覆盖24/48小时和无效态映射。
- Renderer 及部分命中检测已有秒测试（如 `QETRCMacTests.swift:826`），旧夹断行为还被测试固定。迁移类型不能盲目改断言，也不能改 Renderer 总体设计；仅在明确冲突时提交单独适配范围。
- 天窗 `Domain.swift:604` 使用 minutes，标尺本身 runtime 已是秒。不能把所有 Int 一律乘60，须逐字段标注单位、周期及持久化来源。
- `removeConsecutiveDuplicateStops` 合并时只调整 departure 分钟，秒来源需独立用例核实；完整去重算法留 S5，时间成对赋值属于待批准的 S3 必要适配候选。

## 6. 建议最小实施顺序、文件和验收门槛

下表是下一轮可批准的批次建议，不是本轮已经授权实施的任务。

| 顺序 | 内容/拟涉及文件 | 验收与回退门槛 |
| --- | --- | --- |
| S3-0 | 新时间语义合同及只读调用方清单；新增专用时间夹具、Qt 对照测试（后续授权后） | 固定当前94项输入；基线448不丢失；确认异常/周期政策与 S3/S5边界；新测试先证明上述差异 |
| S3-1 | 新 `Domain/TrainTime.swift`，必要时 `Compatibility/QETRCTimeCompatibility.swift`；专用测试 | 纯值秒/无效态、有符号差、周期运算及未归一化运算分开；24/36/48小时、负偏移、秒进位、等值；直接链接冻结 TrainTime 对照 |
| S3-2 | `Domain.swift` 的站时刻与 decoder/encoder；CSV/TRC/TRF 必要适配 | 无编辑/无关编辑/显式编辑三类真实保存；S1类型/页面/端点不回归；不存在分钟/秒两份权威值；不重新设计JSON |
| S3-3 | `TrainOperations.swift` 明确的时间复制/平移/区间边界，Workspace相关入口和时间编辑器最小适配 | P1-A及同值/失败/Undo/Redo；一次用户提交一次历史；保存失败、保存交错、E2/E3保护测试保持 |
| S3-4 | 根据获准清单适配统计与派生消费者；每次只处理一组 | 停站40秒、运行20秒、跨48小时等有Qt期望；算法策略差异单列，不按Swift旧结果反向定义Qt合同 |
| S3-5 | 限定端到端验收和规划文档 | 当前源码完整回归、官方时间对照、隔离GUI秒输入→保存→关闭→重开→Undo/Redo；全部未迁移消费者明确列出，按事先合同决定能否阶段关闭 |

保存服务、Registry、生命周期、WindowState 的所有权和修订语义继续作为回归约束。新时间值在同一 Session 文档和同一历史快照内；不引入第二个保存检查点、独立时间缓存或 Undo 栈。

本轮没有新建上述拟议源码/测试，没有运行这些建议中的验证。此前448通过只证明原矩阵，不是 S3新矩阵通过。

## 7. 负责人需决定的事项及停止条件

建议下一次授权明确以下三项，即可开始最小批次：

1. 接受 S3-0/1 先行、逐批审批，并确认完整消费者范围；推荐先基础时间合同，再单独授权直接编辑及必要消费适配。
2. 无效/异常时刻采用什么模型和文件政策。推荐兼容层保留官方可解释值及诊断，UI只提交明确合法输入；不将 null 默认为真实午夜。最终细则以最小Qt矩阵确定。
3. period_hours=0 和超周期值如何进入计算：保留原文件表示，与拒绝危险计算分离；不能修改 S1 已验证的显式零值保存，也不能对零周期执行取模。

当前没有需要为本次只读报告立即修改生产代码的阻塞。缺少完整 S3 原始合同是实施范围的阻塞；P1-A/B/C 为下一批需先复现并处理的高风险点。后续若发现必须重写纠错、绑定、Renderer 或保存生命周期，停止该批，提供最小证据与单独授权建议。

每批失败测试先留证据；不得弱化既有测试，不能以旧源码结果替代官方期望。出现秒值保存丢失、异常输入无诊断改写、历史破坏、有效配置/端点回归即停止签收。若根因越过批准边界，记录而不顺手扩展。

本轮到此前置审查完成。仅新增规划与清单，等待负责人下达 S3 实施批次授权。
