# S1-GUI-03：B 末端复核与兼容差异分类

2026-10-19，Asia/Shanghai。HEAD `ffcd778c3018982f89c89d23c55043e8a57e8ba8`。

## 结论

**B 最后一项 Inspector 显示仍待验；不宣告双向 GUI 全部通过，不提出无条件签收，不提交。**

本轮确实用正常系统打开事件重新打开历史 B2，实际截图显示目标运行图、16 趟列车、20 站以及 Mac 改名结果；公开辅助功能层级也读到了第 23 行“新车次”。但选择操作未成功，最后收到系统辅助访问拒绝 `-25211`，没有获得新车次的 Inspector 截图。这是本轮自动化/权限阻塞，不是已经证实的应用不显示列车缺陷，也不能算 Inspector 验收通过。

默认类型样式存在 **S1 解码/默认语义层差异**，不能全部转交 S6。现有 B0→B1 的实际文件没有把这些临时颜色写为列车覆盖值，未在这些文件上确认关键格式损坏或配置数据丢失。页面已知差异部分可解释，继承边界仍有待验项；本轮没有修改生产源码或继续扩大验证。

## 基线和保护

- 正式参考：官方 `8c83b979046224fa6152b1c45b43c61c5fedaf16`，Qt qETRC 1.9.10 / R81，SARibbon 官方锁定 v2.5.7 `23695715cc5db7310fffb2902ac896d87c8ba5fe`。没有使用旧版 1.7.11。
- 原 S1-GUI、01、02 测试、失败记录和文件全部保留。02 报告补充前副本为 [S1GUI02Acceptance-before.md](Evidence/S1GUI03/S1GUI02Acceptance-before.md)。
- 未重新构建 Qt、SwiftUI，没有新增 Swift 测试，没有编辑/保存 B2，没有向模型直接注入选择。
- 复用 `/private/tmp/qetrc-s1gui02.fHQTmG/QETRCS1GUI02.app`，bundle ID `org.qetrc.s1gui02`，版本 0.1.0/1。实际可执行文件 SHA-256 `c4335499edb66119a576aa0d3dd2535b94d7db1c87f01b73e276877c211849c7`，复核与历史记录一致。
- 这是 S1-GUI-02 已披露的 E6 **只读诊断构建**，差异仍见其 `swift-diagnostic-delta.patch`；不是正式发布构建，没有增加本轮测试专用逻辑。

## B2 实际操作、身份与结果

时间约 17:26–17:33 CST；证据目录 [S1GUI03](Evidence/S1GUI03/)。

1. 核对历史六份阶段文件的 SHA-256 均一致。B2 实际 URL：`file:///Users/jim/QETRCMac/Docs/Evidence/S1GUI02/Files/B2.pyetgr`，SHA-256 `c88dc4c8f778ea9eb5709074b28b0c80a266377522c1be1dbf07d131b78417ec`。
2. 用 `open -a` 将该路径交给原临时 SwiftUI app，启用既有只读 trace。实际 PID 71331，NSWindow 14119，真实文档标题“达成单线”。启动早期无窗口/默认图阶段不算目标已加载。
3. 实际截图 [open-state-14119.png](Evidence/S1GUI03/open-state-14119.png) 显示“已打开 B2.pyetgr”、16/16 列车、20 站、Inspector 中 `MAC-B-S1GUI02 / 8801 / 空`，不是默认成渝演示图。
4. `mac-trace.jsonl` 的成功来源变更/预约释放事件记录 windowID `6D72B659-0B35-4E72-9C68-2BDAC75D0160`，Session registryID `180CEE68-A746-4782-A631-6BFE60E10F06`，documentID `67E0AA83-C6DB-4384-827C-88EA613D9085`，来源为上述 B2。generation=1，currentStateID=savedStateID=`D5910BCD-B41A-4BB5-AAB7-01D9F4669B00`，dirty=false，最终无打开预约残留。
5. 先检查窗口和控件层级，不再使用不可靠的中文键入搜索。按名称查询曾返回 0 窗口；按 PID 查询成功返回 1 个“达成单线”窗口。`sidebar-full-hierarchy.log` 实际包含 `static text 新车次 ... row 23`，另有后续交路行，总计 26 行；不能把最后一行假定为新车次。
6. 尝试标准 AX 列表 `select row 23`。调用发生窗口引用失效，未得到成功选择回执。最终 `all-qetrc-ax-processes.log` 明确记录 `osascript 不允许辅助访问 (-25211)`。中间有一次只读枚举脚本因 index 访问进入自身 try 分支而返回空结果，保留 `sidebar-row-values.log`，不计为应用空列表证据。
7. **没有成功显示新车次 Inspector。** B2 磁盘新成员是 `checi=[新车次,"",""]`、passenger=1、type=`其他_`、UI={}、空时刻表；见 `file-inspection.json`。这与 AX 中存在该行相互支持，但不替代要求的 Inspector GUI 验收。
8. 停止辅助功能操作，不换其他方式绕过权限。使用正常应用 Quit Apple Event 结束测试程序，`normal-quit.log` 退出码 0；后续经授权 `ps -p 71331` 无匹配进程（空 `final-process-check.log`，命令退出 1 表示 PID 已不存在）。本轮未启动 Qt，没有关闭其他应用。

| 项目 | 实际结果 | 状态 |
| --- | --- | --- |
| B2 历史文件哈希、实际来源及已加载目标 | 文件、Session 和真实截图相符 | 通过 |
| B2 重开后数量及 Mac 端改名显示 | 16 车、20 站，MAC-B-S1GUI02 | 通过 |
| Qt 新增“新车次”列车列表存在 | 公开 AX 层级第 23 行有该文本 | 通过此只读层级检查 |
| 实际选择并显示该车 Inspector | 未成功；系统辅助访问拒绝 | 待验，不能补算通过 |
| B 方向完整 GUI 闭环 | 最后一项未完成 | 待验 |

## S1GUI02-VISUAL-001：缺少根 config 的默认类型样式

最小既有复现输入是 B0：根 `config` 缺失，第一列车 type=通勤、UI={}。B0/B1/B2 的只读字段摘录及哈希见 `file-inspection.json`。

官方代码链：

- `upstream/src/data/diagram/diagram.cpp:1408`：无安装目录 config.json 时 `initDefaultTypes()`；有全局配置则读取它。此处仅对本次参考环境行为作结论，不假定所有 Qt 用户设置相同。
- `upstream/src/data/train/traincollection.cpp:21`：将根 config.toObject() 交给 TypeManager。
- `upstream/src/data/train/typemanager.cpp:48`：缺 type_regex 时先继承默认管理器；`:246` 初始化默认类型，通勤由客车默认画笔生成，绿色 #008000、宽 1.5；快速为红色、宽 1.5。

Swift 代码链：

- `Sources/QETRCMac/Domain.swift:404`、`:443`：UI 缺颜色时初始采用按列车顺序的调色板。
- `Compatibility/QETRCTypeConfigCompatibility.swift:89`：仅解析本地字段，不加载 Qt 外部全局默认配置。缺配置且无规则时得到空 styles。
- `Domain.swift:530–548`：找不到类别或 default 样式则不覆盖初始调色板结果。

**分类：已确认读取后的有效默认样式不等价，涉及 S1 兼容默认语义，不能归咎纯 Renderer 或仅标作 S6。** 依据是官方代码、B 初次实际截图和 Qt 补全配置后 Swift 的真实显示变化，不是本轮修改代码得出的结果。

**保存风险分开判断：** B0→B1 原 14 车的 UI 均仍为 {}，根 config 仍缺失；未把临时调色板写回成显式覆盖。Qt B2 保存补全自己的默认 TypeManager 字段，之后 Swift 界面使用绿色/红色。有实际文件证明这些具体字段未丢失，但不等于所有类型编辑、全局默认继承及业务查询都已等价。后续若修复，需独立授权 S1 默认值解析复现测试，保持“字段缺失”与“有效默认值”分离，再验证无编辑及编辑保存；不得为修显示无条件补写默认配置。

S6 应验证**解析后的有效画笔**在绘制、Inspector 和导出中一致使用；S6 不能代替 S1 默认语义确认。

## 页面配置：逐类判定与未确定项

原始差分仍保留在 [B-page-config-diff.json](Evidence/S1GUI02/B-page-config-diff.json)。本轮未重写原始文件，也未把所有字段新增当成数据丢失。

### B0→B1 新增 22 项

下面各项与冻结 Qt `data/diagram/config.h` 的声明默认值相同，颜色按 RGB 值而非字母大小写比较；这是**这些具体文件及声明默认值对照**，不是全部页面继承的动态证明。

| 字段 | 新值 |
| --- | --- |
| margins.count_label_width | 60 |
| background_color | #FFFFFF |
| base_link_height / step_link_height | 5 / 5 |
| minutes_per_vertical_bold / minutes_per_vertical_second | 60 / 30 |
| show_link_line | 2 |
| floating_link_line / show_non_local_link_lines | true / true |
| dash_as_second_level_vline / inverse_color | false / false |
| hide_end_label_link / hide_end_label_non_terminal / hide_end_label_terminal | false / false / false |
| hide_start_label_non_starting / hide_start_label_starting | false / false |
| link_line_color / link_line_label_type / max_link_line_duration | 0 / 0 / 0 |
| second_round_option / train_label_color / train_name_mark_style | 0 / 0 / 0 |

Swift 在 `Domain.swift:451–499` 解析对应默认值，`:668–713` 将有效页面属性写回已有 payload。**这些 B 文件新增值没有已确认的业务配置值丢失**；“缺失字段被物化”是否在更广的继承环境中改变含义仍须单独验证，不因此宣布页面编码完全兼容。

### B1→B2 七项差异

| 字段 | 官方 Qt 行为/来源 | 本轮分类 |
| --- | --- | --- |
| background_color | #FFFFFF→#ffffff，RGB 相同 | 表示归一化，非颜色数据丢失 |
| max_passed_stations | 从页面 config 清理；官方 config.h:138 说明已于 2025-03-05 移入 DiagramOptions | 旧字段清理。B0/B1 页面旧值均为 3，B1/B2 options 活动值均为 3；不是 Swift 本轮新写入旧页面字段 |
| hide_non_first_side_header | 缺失→true，config.h:177；config.cpp:165/239 读写 | 官方默认物化；Swift 原 payload 保留显式成员，实际绘图是否执行该开关仍需 S6 专项验证 |
| rail_font / train_font / time_font | 缺失→本机 .AppleSystemUIFont 13 / 13 / 26；config.cpp:90–105、toJson 字体序列化 | 实际 Qt 平台字体补全，未证实文件中已有字体被 Swift 丢弃。跨平台字体回退、字号及 Swift 渲染执行情况属于 S6 待验，不能仅据保存字符串判断等价 |
| transparent_config | 缺失→false；config.h:84、config.cpp:78/181 | 这份 B 的 false 是默认物化；true 的继承语义不能据此推定通过 |

### 仍未知，不能强制归类为 S6

Qt `diagrampage.cpp:61–75` 在空页面配置/解析失败时继承运行图配置；`config.cpp:75–82` 还结合全局 transparent_config 控制继承。Swift `Domain.swift:451` 对页面字段使用本地硬编码回退，编码又写出有效属性。源码显示潜在 **S1 页面继承解析/保存边界风险**，但本次非空 B 页面不能证明该场景的首次差异或实际损失；没有新真实 Qt 稀疏/透明页面往返证据。

因此不将其标成已修复或已证明仅为绘图差异。后续需另行授权：带非默认根配置的空页面、transparent_config=true 及全局开关组合，分别比较两端 GUI 有效配置和无编辑保存输出。若届时确认配置语义被改写，应先处理 S1 兼容缺陷，不能等到 S6 用绘图补偿。当前只保留风险，不新增生产实现。

## 回归、审计与停止

- 本轮源码/测试未变；已有 426 通过、0 失败、0 跳过的完整记录 `S1GUI02/final-full.log` 继续有效，没有重跑全量测试。TypeManager 探针相关受环境控制测试和几何探针已有执行证据沿用上轮，不冒充本轮 GUI 成功。
- 最终核验：upstream 710/710、既有保护文件 78/78、此前新增测试及夹具清单 10/10、历史六份 GUI 阶段文件 6/6、Swift 构建身份 3/3 一致。B2 原字节未变。
- S1GUI02 原证据清单在补充报告前 119/119 一致；本轮仅授权追加原验收报告，旧内容完整保留副本。追加后原清单该报告一项按设计变化，其余 118 项另行验证；没有改写旧证据冒充原始记录。
- `git diff --check` 及本轮新文档空白检查通过；主项目没有已跟踪源码差异。legacy-mac 原有未跟踪 .DS_Store 未动。
- 新文件仅为本文、S1GUI02 追加记录及 S1GUI03 证据/只读审计脚本；不包含临时应用/构建缓存/真实用户文件。

本轮结束。**未自动签收 S1，未提交、未推送，未进入 S3–S6。** 后续需要负责人决定权限恢复后的单项 GUI 复核，以及默认类型语义和页面继承风险的独立验证安排。
