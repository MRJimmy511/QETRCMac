# S3 集成迁移最终验收报告

日期：2026-10-29。状态：**已完成本批授权范围的实施与限定验收，具备提交负责人签收的条件。**
本报告不代负责人正式签收，不启动 S4–S6，不提交或推送 Git。

## 1. 版本与交付身份

- 主项目 HEAD：`ffcd778c3018982f89c89d23c55043e8a57e8ba8`。
- 官方冻结基准：`CDK6182CHR/qETRC`，`8c83b979046224fa6152b1c45b43c61c5fedaf16`，1.9.10 / R81。
- 以现有未提交工作区为实现输入；HEAD 本身不包含全部 S1/S3 成果。
- 最终完整运行：[`2026-10-29-complete-final/result.json`](Evidence/S3Integration/2026-10-29-complete-final/result.json)。
- 最终核验：[`2026-10-29-final-audit/audit.json`](Evidence/S3Integration/2026-10-29-final-audit/audit.json)。
- 独立复核：[`S3IntegrationAstraReview.md`](S3IntegrationAstraReview.md)。

本轮恢复时确认：旧 489 项日志真实有效，但随后增加的 48 小时周期断言没有包含在该次
输入中；`13-qt-period-evidence-red` 已真实失败。其原因是探针只输出 TrainCollection，
遗漏完整文档 options，而非已经证实的 Swift 保存丢失周期。本轮将探针改为调用官方
完整 `Diagram.toJson()`，保留失败证据，重新构建并实跑对照，未修改官方实现来迎合结果。

## 2. 时间模型与政策

`TimetableStop.arrivalTime/departureTime` 各保存一份 `RecordedTrainTime`，其有效载荷是
`TrainTimeValue` 的整数秒。分钟与秒字段是兼容计算投影，没有第二份独立可变存储。
unknown 的旧分钟投影为 -1，不能作为午夜或直接业务时间使用。生产运算入口已使用
完整时刻/秒值并校验；旧 `shiftedMinute` 仅保留兼容测试入口，生产调用方已迁走。
展开坐标由 `ExpandedTimetableStop` 派生，不作为另一份文档状态。

| 输入/动作 | 本批实施规则 | 保存与计算边界 |
| --- | --- | --- |
| 合法正常 JSON 时间 | known，唯一整数秒；正常值允许规范 HMS | 不在读取时取模；超过 24 小时按声明周期判断 |
| 缺失、null、空字符串 | unknown，分别携带原字段形态 | 不写成午夜，不复制另一端时间；无关编辑后形态保留 |
| 不可解析文本、非字符串时刻 | invalid，保留原 JSON 值和诊断 | 不与 unknown 混同，不参与时差/停站计算；原始来源受保护 |
| 官方宽松解析成功的异常文本/进位 | known + 原文，例如 `08::30`、`08:00:xx`、`08:00:60` | `nonstandardTime` 诊断；无关编辑不洗掉原文；原始来源受保护 |
| 明确修改对应时间 | 完整合法草稿提交一次事务 | 实际时刻变化才替换该字段原文；Undo/Redo 恢复值及元数据 |
| 同值、半输入、非法输入、取消 | 不提交文档事务 | 不推进修订、不清 redo、不伪造保存成功 |
| 零/负/溢出或不可解释周期 | 保留原 JSON 值；精确整数解析，避免 Double 舍入 | 依赖周期的计算拒绝；不将业务周期改成 24 或 1 |
| 周期外记录时刻 | 保存声明值，不自动归一化 | 要求周期内有效值的业务运算拒绝，验证结果明确提示 |

JSON 原文保留指时间成员的缺失状态及 JSON 值/文本，不承诺空白、成员顺序或数字词法
逐字节相同。`defaultedTime` 为保持旧诊断接口而保留代码名，现不再实际回退为午夜。
旧测试 `s1ReportsExistingLossyImportFallbacksWithoutChangingTimeRules` 的 code/path 断言原样保留；
仅按负责人指令将非法时间的旧午夜预期改为 `.invalid`，并增加独立午夜对照。

CSV/TRC/TRF 的正常秒值和超 24 小时转换已接入同一解析基础。可识别时刻记录包含
不可解释时间时拒绝该次导入；CSV 用候选文档实现原子导入，TRF 多文件先全部读取再提交。
既有 headerless CSV 单列非记录行仍允许忽略，没有通过弱化原断言消除回归。
CSV/TRC 的未知/非法时刻有损导出明确拒绝；事件 CSV 传入真实周期并拒绝不可计算输入。
该安全策略与原 Qt 某些入口的跳行/null 转零有意不同，不能称为所有异常格式完全等价。
交换格式不承诺像 Qt JSON 元数据一样透传所有原始文本。

## 3. 实际修改与调用方范围

以下为相对集成起点的修改，不把早先 S1 未提交差异冒称本轮新增。

| 文件/模块 | 实施内容 |
| --- | --- |
| `Domain.swift` | 时刻表唯一秒存储接入，Qt JSON 编解码，周期精确读取及异常原值保留 |
| 新 `Domain/RecordedTrainTime.swift` | known/unknown/invalid、窄原文、Codable 不变量及快照携带 |
| 新 `Domain/TrainTimeCalculations.swift` | checked 周期、常数时间展开、独立派生坐标 |
| `Compatibility/QETRCTimeCompatibility.swift` | 新增严格 UI 完成值解析；原 S3-1 基础规则保留 |
| `Compatibility/ImportDiagnostic.swift`、新 `TimeExchangeValidation.swift` | 非标准时间/周期诊断，交换与事件导出安全验证 |
| `TrainOperations.swift` | 整值复制/平移/交换边界恢复、秒级停站，含未知记录的模糊清重拒绝 |
| `DiagramWorkspace.swift` | 草稿/时间修改事务、同值及拒绝保历史、复制/拆分/合并/追加站整值适配、导入导出接线 |
| `WorkspaceView.swift` | 局部时间草稿、完成后提交、旧记录身份校验、秒级统计展示；已知时刻不再误标未知 |
| `DiagramAnalysis.swift`、`TrainMetrics.swift` | 秒级事件/冲突/运行时间/速度，透传声明周期；显示分钟为派生值 |
| `RulerSynthesis.swift`、`GreedyPlanner.swift` | 运行秒单位及合法性适配；不可计算样本/缺失约束拒绝，未改策略 |
| `TimetableInterpolation.swift` | 机械秒单位迁移；保留旧几何/展开候选策略，在 Workspace 阻止非法候选提交 |
| `Exchange.swift`、`TRCExchange.swift`、`TRFExchange.swift` | 格式适配与原子/安全失败；必要导出 API 变为 throws |
| `DiagramCanvas.swift`、`DiagramComparison.swift` | 从唯一秒值无损投影；未知/非法时间不画作午夜，比较显示精确秒；未重构 Renderer |
| `Tests/QETRCMacTests/S3IntegrationTests.swift`、新状态夹具 | 新增 26 项回归，含参数矩阵；与旧测试共同实跑 |
| 原有四个测试文件 | 旧业务断言保留，增加必要 throws/try；S1 诊断测试仅授权预期修正 |
| `Tests/QtReference/` 工具 | 实际官方完整文档探针，正式六探针入口及新身份清单选项，不覆盖旧身份 |

`TrainTimeValue` 基础实现、Session、保存服务、Registry、窗口生命周期、WindowState 以及
绑定引擎没有借本轮重构。现有快照 Undo/Redo 和来源保护继续作为唯一机制。

## 4. Astra 问题逐项关闭

| 发现 | 结果与验证 |
| --- | --- |
| 分钟/秒双权威，非法原文写成午夜 | 单一秒值和分类接入；`00-red-model.log` 保留失败，状态夹具实跑保存与撤销 |
| 秒进位夹断、交换排除边界只恢复分钟 | 官方解析进位、整值连同元数据恢复；真实 Qt 单站四组合与不等长多站八组合 |
| 停站、事件、速度、标尺采样丢秒 | 全秒运算；20 秒运行时间/180 km/h、同一分钟内停站、48 小时事件 CSV 回归 |
| `addStop` 丢秒或从 unknown 生成正常时间 | 整秒追加；无法确定末站/周期时拒绝且不建历史 |
| 无操作/失败清 redo 或误标脏 | 时间编辑、全周期平移、营业站/纠错事务化；同值标尺/交换不提交，修订与 redo 回归 |
| 不可计算采样被当成无样本而生成 600 秒标尺 | 明确 throws/拒绝，正常无样本与计算失败分开 |
| unknown 被当成通过站而清营业标记 | 校验所依赖时刻和周期，拒绝后记录与历史不变 |
| 合并/清重丢异常字段 | 无法安全比较的交接记录拒绝合并/清重 |
| 大周期经 Double 改写原整数 | 精确整数读取及原值保留，包含 9007199254740993、溢出/null/非法周期测试 |
| 草稿跨列车复用 | 编辑器身份绑定列车/行/站名，提交校验原记录；完整 UI 多窗口压力场景仍未穷举 |
| 旧插值/纠错产生周期外值后整列不可计算 | 提交前拒绝候选；旧底层策略作为 S5 边界保留，旧 1450 分钟断言未改 |
| Qt 探针只输出集合却称完整 48 小时往返 | `Diagram.toJson()` + periodHours 重开断言，保留 `13-...-red`，新参考实际通过 |
| 正式入口统计 `run started`/单数 test 误判 | 修复统计口径，保持逐名/数量/退出码/零跳过严格要求；失败记录保留 |
| 已知时刻 UI 标签写“未知” | 一行状态标签修正，最终构建截图证实标签与值一致 |

独立审计未发现新的、已确认的生产数据丢失或历史破坏阻塞，建议按限定范围签收。

## 5. 最终自动化与参考环境

最终实际命令及环境完整保存于 `2026-10-29-complete-final/command.json`，不是仅引用历史结果。
本次从 UTC 06:17:21 至 06:17:32 执行（北京时间 14:17:21–14:17:32）。

- 491 项通过、0 失败、0 跳过，Swift 进程退出码 0。
- 原 S3-1 的 465 项测试逐名保留；本批新增 26 项，不以参数 case 数虚增总数。
- 当前源码与测试输入 116/116 匹配；运行前后清单逐字节一致。
- [`full.log`](Evidence/S3Integration/2026-10-29-complete-final/full.log) SHA-256：
  `dbaa56d582955d2cccfaa9bcbdb171dae2ae0f91a85e5f6bab4475c3dad3ab16`。
- [`source-test-inputs.sha256`](Evidence/S3Integration/2026-10-29-complete-final/source-test-inputs.sha256) SHA-256：
  `236b88d6037934988f3cf8eaae8afdc6ce9a8e91b3325fed4b0d3adbdffbbc7a`。

| Qt 探针 | 本次真实成功调用 |
| --- | ---: |
| Config/基础几何 | 7 |
| TypeManager | 38 |
| 配置语义 | 79 |
| 原始端点/股道分类 | 21 |
| TrainTime 基础 | 1（内部矩阵另列，不当作一次 GUI） |
| Train/TrainStation/完整文档时间业务 | 14 |
| 合计 | 160 |

每次调用都有 executable SHA、执行标记、退出码和原始 stdin/stdout/stderr，均重新核验。
本轮旧 `/private/tmp` 目录已失效；新身份在
[`2026-10-29-reference/probe-identities.json`](Evidence/S3Integration/2026-10-29-reference/probe-identities.json)，
原身份及历史运行记录没有被覆盖。

四个小探针从原冻结实现重建；另外两个通过隔离静态库直接编译官方 data/log 及必要 kernel
源码，链接官方 version.cpp，用官方模板生成 1.9.10 版本宏。初次 SDK27 链接缺少 AGL，
后采用仍安装的 macOS14 SDK。完整失败/成功日志在 `2026-10-29-before/`，没有删除代码或替换算法。
Qt 6.7.3 依赖来自本机 conda。只对临时复制的 `libqoffscreen.dylib` 清除 hidden 标志，
原插件未改、字节哈希相同；适配记录见 `plugin-adapter.json`。离屏探针不是 Qt GUI 验收。

`time-fields/` 额外保存最小状态夹具的输入、无编辑保存和编辑保存三份真实文件。
它验证 missing/null/empty/midnight/invalid、明确设置午夜、Undo 回保存检查点、Redo、
无关备注编辑及原始来源不可覆盖。该组属于实际文件/自动化证据，不冒称 GUI 覆盖。

## 6. 最终真实 GUI 链

使用独立最终构建：`/private/tmp/qetrc-s3-resume-gui.0hw2bt_o/QETRCS3Integration.app`。
可执行 SHA-256：`d3b4e3ddb25dacd61099d0caef63d841bdf2b5b49ab2adc6d3fb7876b07e824d`。
其 53 项 Swift 输入与最终生产源码匹配；二进制为本轮实际构建，不冒用旧应用。
测试进程 PID 14873；隔离文件与 build identity、原生打开事件、窗口身份共同确认。

原始 2 趟列车样例先在旧构建中真实修改到达 `08:00:10 → 08:00:50` 并保存，
最终构建从该保存结果的独立副本继续。全部旧失败日志保留。

| 最终构建动作 | 真实控件/磁盘结果 | 证据 |
| --- | --- | --- |
| 选择 S3-A，实际文本框完成输入 | 到达 08:00:50→51，出发 08:01:20→45 | `select-and-input-values.log`、`edit-arrival.log`、`edit-departure.log` |
| Command-S 保存 | 08:00:51 / 08:01:45；2 趟列车、另列时间及未声明端点保留 | `01-edited-save.*`、`01-edited.png` |
| Command-Z，再保存 | 出发恢复 08:01:20，到达保持 08:00:51 | `02-undo-save.*`、`02-undo.png` |
| Command-Shift-Z，再保存 | 恢复 08:00:51 / 08:01:45，文件哈希与 01 相同 | `03-redo-save.*`、`03-redo.png` |
| 正常 Command-W，再从磁盘 open | 原生日志确认关闭和重新加载；真实 AX 时间框读回 51/45，磁盘同值 | `reopened-controls.log`、`04-reopened.*`、`native-events.jsonl` |
| 正常应用退出 | 原生日志 will-terminate/window-closed，ps 确认 PID 不存在 | `process-after.log` |

上述文件位于 [`2026-10-29-GUI-final/`](Evidence/S3Integration/2026-10-29-GUI-final/)。
`01/03/04` 的文件 SHA-256 均为
`699f10d7a0293c9078abecef35883f552fbc91be6989e7a3fb0890bd53e0446d`；
Undo 文件为 `84d8b63a4ffcef3cbaadb23ae28efc5c18fdac64b7ef258b7836aa874cba156d`。
关闭授权时 generation=5，与加载、两次编辑、Undo、Redo 对应；重开后的退出快照 dirty=false。

操作方式如实披露：System Events 坐标点击和中文输入法曾失败；非法草稿保存后原时刻仍为 10 秒。
之后使用已获授权的原生鼠标事件，坐标来自实时 AX 行且核验窗口所有者；实际文本框采用公开
AXValue 和焦点离开触发原编辑器，再用正常快捷键保存/撤销/重做。没有调用应用模型或注入选中 ID。
**不声称中文输入法下逐字符键盘录入成功。**

`04-reopened.png` 只证明重开窗口身份，其可见区域没有时刻表；不称该截图显示两个秒值。
重开数值依据 `reopened-controls.log` 的真实 AX 文本框读回、磁盘快照及正常打开事件，
不是 JSON/探针替代 GUI。未知/非法原始字段的全套 GUI 场景没有执行，按文件测试覆盖单列。

## 7. 保护审计与未提交工作

- upstream 710/710，参考构建清单 718/718；无冻结源码改动。
- S2 生命周期/保存/Registry、绑定及 S3-1 基础等 25 个关键保护模块与集成起点一致。
- 集成起点的 3054 项归档成员逐一核验可恢复；历史文档/证据内容 2946 项匹配。
- `Docs/.DS_Store` 与旧快照不同；`Sources/.DS_Store`、`Tests/.DS_Store` 也有历史元数据漂移，
  不作恢复或清理，不据此声称所有历史文件逐字节未变。
- `legacy-mac` 原有未跟踪 `.DS_Store` 保留。未删除失败记录或用户文件。
- HEAD 未变，暂存区为空，`git diff --check` 通过；工作区仍含原 S1/S3 未提交成果，**不是干净工作区**。
- 旧 S1 的 94 项输入不是宣称全部字节不变：本批授权时间源码及必要测试已修改，
  对应旧清单、起点归档、最终差异均保存；未授权保护模块与历史证据另行核验。

## 8. 保留差异与后续依赖

1. **S5 算法**：跨周期插值/纠错若生成周期外记录，当前明确拒绝候选，功能受限；
   等值时刻补周期、插值几何、标尺采样策略、排图策略没有借单位迁移改写。
2. **区间交换端点**：原 Swift 操作重设端点、Qt 不重设的既有策略差异仍在。
   本批证明时间和站记录交换，不宣称该操作全部业务语义等价。
3. **S4 绑定**：不重新解决多线同名站、重复车次/径路身份；这类配对差异不由秒模型掩盖。
4. **S6 Renderer**：只做直接秒值读取与安全适配；标签、几何、命中、字体及全部绘图等价未验收。
5. **其他分钟模型**：天窗自身的分钟数据模型/格式未全面升级；本批只适配列车秒值与天窗比较单位。
6. Unicode 完整时间解析、所有异常交换格式原文、全部 GUI 输入法/多窗口草稿交错、
   所有系统版本/云盘/网络盘未穷举，不作全格式字节无损或产品无缺陷承诺。
7. 既有 NSTableView 重入警告在本轮日志再次出现，保留为后续调查项，未宣称消除。

本批没有未处理的、已确认的数据损坏或历史破坏阻塞。完成本报告后停止，
由负责人决定限定签收及后续阶段；不自动开展 S4–S6、提交或推送。
