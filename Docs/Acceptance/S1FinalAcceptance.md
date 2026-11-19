# S1 最终签收审计

日期：2026-10-19（Asia/Shanghai）。状态：**未签收，S1 暂不关闭**。

## 一、最终判定与范围

已有自动化、Qt 参考环境、双向 GUI、配置修复、Inspector 及 PageMissing 验收结果可追溯，全部历史成果得到保留。但本轮确认 **S1-CLOSE-001：缺失 sfz/zdz 被静默推断并持久化，改变 Qt 的始发/终到业务判定**。

这是业务语义变化，不只是字段顺序、空值补全或显示区别；不能为了关闭阶段降为普通限制。故本轮不满足“没有未处置关键业务语义变化”的签收条件，不关闭 S1、不启动 S3。没有修改生产源码、测试或历史报告，没有提交、推送、reset 或 clean。

本审计限于冻结官方版本及已建立的 S1 文件兼容矩阵，重点完成端点和已有序列化差分核查；不扩展为任意格式、全部业务算法、全系统 GUI 或产品发布验收。既有通过项不因这个新确认的覆盖缺口被抹去。

## 二、不可变基准与当前身份

| 项目 | 本轮核对结果 |
| --- | --- |
| 官方主要基准 | CDK6182CHR/qETRC `8c83b979046224fa6152b1c45b43c61c5fedaf16`，1.9.10 / R81 |
| SARibbon gitlink | `23695715cc5db7310fffb2902ac896d87c8ba5fe`，官方 v2.5.7 |
| 主项目 HEAD | `ffcd778c3018982f89c89d23c55043e8a57e8ba8`，与预期一致 |
| upstream 原件 | S0 清单 710/710 SHA-256 一致 |
| 官方隔离 checkout | HEAD 与冻结提交一致；同 710 项内容逐一核对仍全部一致；未重新查询或升级远端 HEAD |
| 暂存区 | 空，initial-index.patch 为 0 字节 |
| 工作区 | 7 个已跟踪文件保留既有修改，另有既有未跟踪兼容文件、测试和证据；不是干净工作区，也不能只用 HEAD 代表实际实现 |
| 439 项回归输入 | `S1InspectorLayout/final-source-test-inputs.sha256` 中 92 项均匹配当前工作区 |
| 输入清单自身 SHA-256 | `4ddba00cce8ebc446ac56b6ac42771de6e1801f6463c9b2a477f3088955bca57` |
| 原始完整回归日志 SHA-256 | `bf4ca92424187688c3b32d7cdf0d409bc09f167dfc09472a3ea26d013ae1e0a1` |
| 最新 GUI 构建 | QETRCInspectorS1.app，org.qetrc.s1inspector，0.1.0/1，arm64；可执行文件 SHA-256 `16b53b30e4c2b701bc915fe4b68f89d56b49fa4e29026d245d4370643bf69a08` |

该构建包含此前 S1 类型/页面兼容修复、default/其他_ 事务内同步，以及最新 Inspector 布局和删除确认。源码/测试输入、构建身份与上一轮证据相符。本轮未运行旧版 qETRC 1.7.11，也没有重构或重新构建 Qt GUI。

本轮审计证据目录：[`Evidence/S1FinalAudit/`](Evidence/S1FinalAudit/)。`initial-worktree.patch`、`initial-status.log` 和完整未跟踪清单保留开始时状态；结束时再次核对生产/测试及 Git 差异不变。

## 三、已有验收项目与证据索引

下列“通过”均指对应历史限定范围。本轮重新核验日志、文件和 hash，**没有重跑这些 GUI 或完整 Swift 回归**。

| 项目 | 核对结论及范围 | 证据 |
| --- | --- | --- |
| 最终自动化 | 439 通过、0 失败、0 跳过；日志与当前输入匹配。通过数不能证明矩阵外缺失端点语义正确 | `Evidence/S1InspectorLayout/tests-full-final.log`、`final-source-test-inputs.sha256` |
| 两个既有 Qt 探针及配置语义探针 | 原完整测试命令设置三项 probe 环境，相关真实测试执行通过；不是仅设置变量，也不是 GUI | `Evidence/S1InspectorLayout/Commands.md`、`qt-probe-identities.sha256`、完整日志；`s1ActualQtTypeManagerRoundTrip`、稀疏/配置矩阵等实际通过记录 |
| 官方 Qt GUI 参考环境 | 官方冻结源码与锁定依赖，实际打开、编辑、保存、关闭重开通过；临时 Cocoa 插件适配已披露 | [S1GUI01ReferenceEnvironment.md](S1GUI01ReferenceEnvironment.md) 及其构建/GUI 原始证据 |
| 默认、局部类型和默认画笔 | 内建默认、缺省/显式配置、默认画笔及别名同步，已有自动化和最终 GUI 范围通过 | [S1CompatibilityClosure.md](S1CompatibilityClosure.md)、`Evidence/S1FinalGUI/`、[S1InspectorLayoutAcceptance.md](S1InspectorLayoutAcceptance.md) |
| default / 其他_ 同步 | 事务修复在最终输入中；两别名 GUI 显示、修改、Undo/Redo、保存与正常退出后重开已有证据 | `S1FinalGUI/serial-undo-values.log`、`serial-redo-values.log`、`type-reopen-alias-values.log`、`TypeMissing-GUISaved.pyetgr` |
| 页面配置 | 缺失、空、部分、透明页面的限定继承/保存矩阵及 GUI 通过；不是所有旧业务组合穷举 | `Evidence/S1CompatClosure/`、`Evidence/S1FinalGUI/` 四组输入输出及截图 |
| Inspector 九项操作 | 300/260 点分组纵排可辨认；删除独立确认，取消、目标删除、Undo/Redo 真实 GUI 及 4 项新测试通过 | [S1InspectorLayoutAcceptance.md](S1InspectorLayoutAcceptance.md)、其 `delete-comparison.json` 及截图 |
| 新 PageMissing 数量/页面复测 | Input/NoEdit/Edited 均 2 趟，62→63 保存重开正确，页面编辑前后 trains 完整相同；**不等于 Input→NoEdit 全语义一致** | `S1InspectorLayout/Files/PageMissing-*.pyetgr`、`page-comparison.json`、重开截图；端点差异见本报告 |
| B2 Inspector | 真实鼠标选择“新车次”，实际 Inspector 新车次/其他_/空上下行/0 站，B2 hash 不变；旧待验项已在后续补齐 | [S1B2InspectorAcceptance.md](S1B2InspectorAcceptance.md)、`inspector-confirmed-14893.png`、`field-comparison.json` |
| 历史双向链 | A 的两端编辑与 Qt 重开完成；B 文件链、重开及后补 Inspector 证据完整。早期诊断构建身份及每阶段真实文件保留，不冒称全部操作用同一个最终二进制重做 | [S1GUI02Acceptance.md](S1GUI02Acceptance.md)、六份阶段文件、原生日志及后补 B2 报告 |

### 历史清单保全

本轮实际复核旧 evidence 清单：S1GUI 72/72、S1GUI01 93/93、S1GUI03 33/33、S1CompatClosure 113/113、InspectorLayout 170/170、B2InspectorFinal 51/51 一致。

S1GUI02 是 118 项一致 + 原验收报告一项已授权追加：原清单 hash `da7e9e54…` 与 S1GUI03 保存的 `S1GUI02Acceptance-before.md` 完全相同，现报告保留原字节前缀并增加 1034 字节。该差异是已记录的历史追加，不是丢失证据；原清单未改写。详见 `summary.json` 和 `history-S1GUI02.log`。

历史零列车文件、早期无效点击/权限/焦点错误及截图均保留。本轮不再把可能受人工误删干扰的 2→0 直接认定为保存缺陷；新确认的端点问题使用全新隔离复测 Input→NoEdit 文件及确定的源码规则，不依赖那个旧失败文件。

## 四、阻塞项 S1-CLOSE-001：缺失端点语义改变

**等级：P1 / 阶段签收阻塞。范围：导入列车 sfz/zdz 缺失且时刻表非空。**

### 1. 官方行为

- `upstream/src/data/train/train.cpp:61–62`：通过 `QJsonValue::toString()` 读取 sfz/zdz；缺失时是空字符串，再转为 StationName；没有采用时刻表首末站。
- `traincollection.cpp:18–37`、`diagram.cpp:1454–1508`：正常读入并绑定，没有“读取时自动重设始发终到”的步骤；这些字段不是单纯界面摘要。
- `train.cpp:112–113`：Qt 正常序列化写回已有的 starting/terminal；缺失读成空后正常保存会写空，不会自动推断。
- `train.h:380–385` 用 StationName::generalEqual 判断始发/终到；`:489–494` 的 hasStartingTime/hasTerminalTime 同样依赖它。

### 2. Swift 当前行为和真实保存结果

- `Sources/QETRCMac/Domain.swift:442–443`：缺 sfz 时回退 stops.first.station，缺 zdz 时回退 stops.last.station。
- `Domain.swift:820`：无条件把这两个有效值写回 sfz/zdz，没有保留“原来未声明端点”的输出含义。
- 已有真实 GUI 无编辑保存的 PageMissing-NoEdit 文件确实包含了推断端点，原 Input 文件没有这两个字段。不是本轮脚本伪造 Swift 输出。

| 阶段 | 8801 sfz/zdz | 时刻表首末站 | Qt 官方站名判定 |
| --- | --- | --- | --- |
| PageMissing-Input | 两字段缺失 → 空 / 空 | 遂宁 / 遂宁西 | 始发 false、终到 false |
| PageMissing-NoEdit | 遂宁 / 遂宁西 | 未变化 | 始发 true、终到 true |

输入 SHA-256 `1cc4ae420eb23860376aaba5556028d4a12da4169c944d352244450d32252000`；无编辑保存结果 SHA-256 `1e4b39955c9e93cc8f0f30c41ec107b5824e9c305045f3342d918acb6969117c`。B2 中已有终到与当前时刻表末站不同的合法列车，也证明“时刻表端点”不能普遍等同“实际始发终到”。

### 3. 最小核对及业务影响

在不改生产实现的前提下，仅新增审计探针，执行真实 Qt JSON 缺省转换与**未经修改的官方 StationName 实现**，读取上述原文件。结果见 `endpoint-result-authorized.json`，false/false→true/true。

该探针不是完整 Train/Diagram 实例，不是 Qt GUI，也没有重跑完整业务计算；它核对的是 Train 代码直接调用的同一个站名谓词。完整数据流和消费者由官方源码核查：

- hasStartingTime/hasTerminalTime 表示是否掌握该列车的实际始发/终到时刻，结果改变。
- `trackdiagramdata.cpp:96–123` 依赖这个判定决定始发/终到事件分类。
- `ruler.cpp:167–172` 将始发/终到判定作为起停附加时分处理条件之一。没有声称本复现文件的全部标尺数值都已变化；当前文件有停站，其他条件也可能使某个数值保持相同。

因此，这不是仅靠 JSON 字符串差异或列车数量得出的结论，而是**“未声明/未知”被保存成“明确的业务端点”**。没有发现本例列车、站点或时刻被删除，也不是 JSON 损坏；但输出文件单独已不能可靠区分“原本未知、由 Swift 推断”与“用户明确声明首末站”，重新交给 Qt 会改变该业务判定。原文件或外部备份仍可恢复，不能夸大为任何情况下都不可恢复。

这属于 S1 解码/保存语义，不能转交 S6 通过改绘图掩盖，也不能因 439 项已通过而降级为普通风险。

### 4. 为什么此前测试未阻止

`Tests/QETRCMacTests/S1GUICompatibilityTests.swift:32–34` 对 sfz/zdz 的保存比较仅在输入字段本来存在时执行。它证明显式已有值保留，却没有验证缺失端点必须保持 Qt 空值语义。原 PageMissing 审计比较页面编辑前后完整 trains，起点是已经归一化的 NoEdit；所以它正确通过，但不能证明最初读取无变化。

本轮未删除、弱化或修改这些测试。439 项仍是有效的通过记录，新发现的是矩阵覆盖缺口，而不是伪造一次 Swift 测试失败。

### 5. 最小必要处理建议（未实施）

1. 独立授权一个窄 S1 修复批次，仅针对**导入**端点缺失的 Qt 空值语义，不能擅自从时刻表声明业务端点；保留显式空值及显式非空端点。
2. 新建列车/用户明确“按时刻表重设始发终到”的业务操作可以保留其现有意图，不因修导入而重写算法或全模型。
3. 先增加缺双字段、单字段、显式空字段、显式非首末端点的回归，覆盖无编辑保存和无关配置编辑后保存、Qt 端点判定不改变。
4. 通过定向及完整回归后，仅补核这个缺口；不要求重复已有充分证据的全部 GUI。

本轮没有实施上述修复或新建 Swift 回归测试。未经另行授权不继续。

## 五、其余已有序列化差分的最终分类

以下逐项针对 `S1InspectorLayout/page-comparison.json` 的**实际 Input→NoEdit 差分**，不扩展到未观察的任意输入。完整机器可读分类见 `summary.json`，该差分中的条目均已归类，不存在把未知项默认判通过的做法。

| 字段/变化 | 官方依据及判定 |
| --- | --- |
| 根 markdown、页面 note 缺失→空字符串 | Qt diagram.cpp:1473、diagrampage.cpp:63–64 用 toString 缺省空；保存写空。语义等价的官方默认补全 |
| circuits、filters、lines、paths 缺失→空数组 | Qt 对缺失调用 toArray 得空集合；TrainCollection、Diagram、PathCollection 按空集合加载。当前文件没有成员被丢弃，非业务变更；不把 Qt 有时省略 lines 与写 [] 的字节差异算失败 |
| 空 tracks 数组被省略 | railstation.cpp:73 起用 toArray，缺失与 [] 都为空轨道集合；当前空数组省略等价。非空 tracks 不在此“等价”判断之内 |
| tag_manager 缺失→tags=[] | Qt TrainTagManager::fromJson 无 tags 时为空，toJson 输出 tags 数组；当前无标签定义，等价默认补全 |
| 单车 tags 缺失→[] | Qt 无 tags 不添加标签，toJson 写空数组；当前等价 |
| shown、autoItem 缺失→true | Train::fromJson 明确 toBool(true)，toJson 写值；当前等价官方默认补全 |
| 空时刻表列车的 sfz/zdz 缺失→空字符串 | 与 Qt 空值语义相同，可正常补全；不能把所有端点字段补全一概判错误 |
| 非空时刻表列车的 sfz/zdz 缺失→首末站 | **S1-CLOSE-001 阻塞，不是格式归一化** |
| options 从 config 派生并显式写出 | 当前输入无 options、config 也未给业务 options 两字段；官方 DiagramOptions 默认 max_passed_stations=3、period_hours=24，Swift 本例同为 3/24。镜像的 seconds_per_pix、start_hour、end_hour、text_color 并非 Qt DiagramOptions 读取字段，本例未改变有效业务 options；归为当前输入等价，不宣称空 options/自定义值所有组合都验证过 |
| qetrc_version 缺失→SwiftUI | 生产者/默认版本表示不同，不冒称官方 1.9.10 输出；官方 Diagram 读该值作版本信息，Qt 自己保存写官方版本。已披露的元数据表示差异，本例没有据此证实业务成员错误，不把它冒充字节相等 |

已有 A/B 文件中的颜色大小写、business=false/空 track/空停站 note 等差异，原 Qt 对应读取缺省及省略写出已在历史报告记录；本轮未发现新阻塞证据。页面配置继承不能据本表一概算作无损，但此前专门的类型/页面修复和矩阵证据有效，未重新否定它们。

## 六、剩余限制与不作出的承诺

由于存在上述阻塞，本轮**没有代负责人接受任何新的关键业务语义风险**。以下继续作为已披露限制保留，并非将 S1-CLOSE-001 降级后接受：

- 官方内建默认和已列明文件矩阵不等于任意安装目录 config.json、私人类型规则/偏好全部等价。
- 尚未穷举所有畸形/部分画笔、复杂重复正则、未知扩展或新建/复制/拆分页后再编辑透明配置的组合。
- 字体回退、完整绘图布局及 S3–S6 时间/绑定/算法/Renderer 的全功能等价不在 S1 当前承诺内，不能借此免除真正的格式语义缺陷。
- 既有 NSTableView 重入警告、部分辅助功能点击不生效及有限系统/显示环境覆盖仍保留。后续 B2 成功没有证明这些根因消除。
- S2 已限定验收及此前接受的外部文件协调/跨进程竞争等边界不因本轮重开或消除；本轮不改其保存安全语义。
- 不承诺全格式逐字节无损、全部 Windows 功能对齐、所有环境稳定或产品发布“无 bug”。

## 七、保全、审计及阶段关闭条件

- 本轮只新增本文和 `Docs/Evidence/S1FinalAudit/`，包含审计脚本、最小探针源码/日志、旧证据校验结果和源码摘录，不包含探针可执行文件、应用或构建缓存。
- upstream 原件 710/710；旧保护 78 项中仍是 71 未变、7 项此前授权变化，无本轮新增生产差异。最终源/测试输入全部匹配。
- 旧证据清单已全部验证，唯一旧报告追加有原字节备份和精确解释；未改旧 hash、未覆盖失败记录或阶段文件。
- 起止 Git 已跟踪差异相同，暂存区仍空；原未跟踪成果保留。legacy-mac 原 `.DS_Store` 未动。`git diff --check` 通过。
- 未重新运行完整 Swift 测试/GUI；本轮唯一新增运行结果是上述只读窄端点核对。首次沙箱 Qt NEON 检测未启动成功，之后正常授权运行成功；没有放宽检查或伪造首轮通过，详见 `Commands.md`。
- 没有提交或推送；没有启动或遗留新的测试 GUI。

**关闭条件：先在单独授权范围解决 S1-CLOSE-001，并用确定性回归和最小对照证明缺失端点不再被无意声明；之后更新签收结论。** 若通过，再由负责人正式关闭 S1。S3 始终需要独立明确授权，本轮到此停止。

## 八、S1-CLOSE-001 修复补充（2026-10-20）

**最新状态：具备最终签收条件，等待负责人确认。尚未由负责人签收，不关闭 S1。**

以上 2026-10-19 的阻塞审计作为历史原文完整保留，当时结论没有被改写。负责人随后独立授权最小修复，本节记录其后续证据；完整报告见 [S1Close001Fix.md](S1Close001Fix.md)，证据见 [S1Close001](Evidence/S1Close001/)。

1. `Domain.swift` 导入缺失 sfz/zdz 现在保留 Qt 空值语义，保存可写空字符串但不再声明时刻表首末站。显式空值和非空值保留。
2. 同一缺陷的直接行编辑路径也受保护：停站备注/时间编辑不再无条件重设端点；真正已声明且与首/末行原站名一致的端点仍可随该站名修改同步。新建、复制、显式重设、拆分等原有意图不重写。
3. 先新增回归，修复前 9 项失败、100 个断言；修复后同一组通过。本轮实际完整回归 **448 通过、0 失败、0 跳过**，原 439 项的测试文件和函数均保留、未修改或弱化。
4. 本轮不是沿用旧窄谓词结果：新 harness 复用冻结官方业务对象，实际加载完整 Diagram/Train，并计算 hasStartingTime/hasTerminalTime 和逐站 TrackDiagramData 事件。七类输入的原始、无编辑保存及无关备注编辑保存结果一致。缺两端时，修复前错误的始发/终到分类恢复为通过；行备注/秒值编辑仍未知端点，正常停车不被误判始发。
5. 上述数据实现对照不是 Qt GUI。本轮没有重跑已有充分证据的完整 GUI，也没有把旧独立 GUI 二进制冒充包含新端点修复的构建。当前代码的实际保存服务落盘、官方加载和业务事件比较已覆盖该缺陷。
6. 本轮只改两个生产文件，另新增一个测试文件、一个夹具和授权文档/证据；没有修改时间、绑定、Renderer、Registry、Session 或保存生命周期。upstream 710/710、保护文件审计通过，历史失败和阶段文件保留。

最终 94 项源/测试输入清单 hash `d9b257373a4187e94b96667a3226eec913076d2d8ec7812d6c21463ac44a10c8`，448 项日志 hash `12d086851e8dcf594d863e9ac42e6ee28be895298ab6a861174cdcd578505192`。旧报告中的 439 项记录仍是有效历史记录，不冒充本轮执行。

S1-CLOSE-001 在该限定矩阵内已有修复和回归证据，无新关键语义阻塞；第六节其余已披露限制继续保留，仍不承诺全格式、全算法、全部环境或发布级无缺陷。其他明确业务命令的原有端点规则没有借本轮全面重定义。

**待负责人最后确认签收。** 本轮未提交、未推送，不自动关闭 S1、不启动 S3；下一步阶段或任何提交均需单独授权。
