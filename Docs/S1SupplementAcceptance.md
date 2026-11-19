# S1 补充验收记录

日期：2026-10-15（Asia/Shanghai）。范围仅为类型配置和列车画笔兼容、测试及验收文档；不进入 S2。

## 1. 可恢复检查点

- 修复前：`561db28f0cb29167cbd7df75eb355a5f1ebe28c1`，提交说明 `checkpoint: S1 baseline before sparse-config acceptance`。
- 已初始化 Swift 项目本地 Git。`.gitignore` 排除 upstream、legacy-mac、构建产物、缓存及本机配置；没有配置远端，也没有推送。
- 本文与修复一起创建后续独立提交；其提交号由 `git log -1 --format='%h %s'` 查看，交付消息另行报告。
- 恢复时应先保护未提交工作，优先在另一目录检出检查点作对照；不使用破坏性 reset 覆盖工作区。

## 2. 复现及修复

修复前新测试记录 25 个失败断言：稀疏配置被补写、Qt 有效样式改变、异常成员静默回退、类型颜色编辑冻结列车画笔等。部分画笔补充测试另复现 3 个失败断言。

采取的最小改动：

1. Compatibility.Source 保存导入时字段存在信息、原始规则及解析样式快照；不序列化该元数据。
2. 无编辑保存保留三项类型配置的缺失、显式空值、显式零值。旧根别名仍规范化到 config。
3. 编辑颜色只写颜色变化；编辑线型/宽度才写对应二元组，不补写无关颜色。保留未编辑原始数组扩展元素。
4. 本地类型默认客货线宽用于解析显示，但不因此写入覆盖值。Qt 全局默认环境不进入 Swift 文件。
5. 未变更的继承画笔不固化为旧类型画笔；部分单车 UI 只写实际改变的分量。单车显式零宽与类型线宽零值分别保留各自含义。
6. 校验规则行、客货布尔成员、颜色成员类型、线型/宽度数值及默认线宽，异常时抛出带字段路径的错误，不静默补值。

原有 `skippedMalformedTrainDoesNotShiftTypeStyleResolution` 保留；其保存断言由解析值 1.2 改为保留源零宽标记 0，并新增重开后有效线宽仍为 1.2 的断言。依据 upstream `train.cpp` 中零宽采用类型宽度的规则，而不是删除失败用例。

## 3. 最终自动化结果

| 检查 | 结果 |
|---|---|
| 修复前完整基线 | 185 项通过 |
| 本轮 S1/稀疏配置定向测试 | 22 项通过，0 失败，约 0.674 秒 |
| 本轮完整 swift test，启用两个新编译 Qt 探针 | **197 项通过，0 失败，无跳过，约 0.664 秒** |
| upstream SHA-256 清单 | 710/710 一致 |
| 与 561db28 对照的 11 个重点保护文件 SHA-256 | 全部一致 |
| git diff --check | 通过 |

Swift Testing 的 197 为测试函数统计，参数化测试还包含多个输入，不另外累加成“197+”宣称更多测试。

覆盖：缺失 config/字段、显式空值、仅规则/颜色/线型、默认客货宽度、类型零宽与 NoPen、独立全局默认继承、透明配置无编辑往返、异常成员、无编辑/编辑后保存、撤销、部分单车画笔、单车显式修改及零宽标记。

Qt 对照：原始 config 直接输入 Swift，比较保存前后 Qt TypeManager 的实际解析样式；不再只依赖 Qt 已补全的输出。另验证改色后 Qt 线宽仍为 2.75。
空/透明配置触发的 Qt 默认回退提示及原 config 探针的 QFont 警告被保留，不作为 GUI 已通过或测试失败的替代判断。

复现命令（项目根目录）：

```sh
shasum -a 256 -c Docs/Baselines/upstream-s0.sha256
type_probe=$(zsh Tests/QtReference/build_type_config.sh)
config_probe=$(zsh Tests/QtReference/build.sh)
QETRC_QT_TYPE_CONFIG_PROBE="$type_probe" swift test --filter 'sparse|s1|skippedMalformedTrainDoesNotShiftTypeStyleResolution'
QETRC_QT_TYPE_CONFIG_PROBE="$type_probe" QETRC_QT_CONFIG_PROBE="$config_probe" swift test
```

## 4. 修改范围审计

相对检查点的生产源码修改仅有：

- `Compatibility/QETRCTypeConfigCompatibility.swift`：源字段快照、局部默认解析、差量写出及成员校验。
- `Domain.swift`：一项编解码元数据、适配器接入及 trainPayload 保留继承字段。不搬迁模型、不改时间函数。

其余为两份 Swift 测试、稀疏配置夹具、Qt 测试探针和文档。
以下文件逐项 SHA-256 与检查点相同：DiagramWorkspace、DiagramCanvas、DiagramExport、TrainRailwayBinding、TrainOperations、TimetableInterpolation、DiagramAnalysis、WorkspaceView、DocumentHistory、QETRCMacApp、Package.swift。
没有新增 DocumentSession，没有拆 Workspace，没有修改时间、绑定或 Renderer，也没有扩展 UI。

## 5. 实际 GUI 验收记录

此前暂停时只完成临时应用启动和控件树读取。用户随后明确重新授权 GUI 操作，获命令审核批准后，通过 macOS System Events 实际操作临时应用。A 在此前续验中完成；本轮只执行 B、核查 C，未重复 A。没有绕过权限或安全审核。

使用副本操作，不覆盖用户真实运行图或测试夹具原件。记录应用构建提交、Qt 版本、操作人、日期、截图及输入/输出副本。

### A. macOS 客货 Picker 和保存

状态：**此前实际 GUI 验收已通过，本轮沿用结果**。G1 分别选择货运、自动、客运，保存、关闭重开后选项一致，JSON passenger 为 0、1、2；H1/G2 不变。临时证据为 `A-0-freight.pyetgr`、`A-1-auto.pyetgr`、`A-2-passenger.pyetgr`，位于下述验收目录。

1. 将 `Tests/Fixtures/Compatibility/qt-type-config.pyetgr` 复制到独立验收目录，用本提交构建的应用打开。
2. 选 G1：应显示“自动（按列车类型）”。依次选择货运、自动、客运，每次另存不同副本并重开。
3. 检查对应列车 JSON passenger 分别为 0、1、2；重开后选项一致。H1/G2 未编辑值不变。
4. 记录所有选项实际可操作，不以枚举单元测试替代此项。

### B. 类型样式与部分画笔

状态：**下列限定样例的 macOS GUI 操作、保存、重开检查通过**。实际输入、输出及读数见 B 执行记录；不据此宣称整张运行图或全部 Qt 全局配置兼容。

1. 从稀疏配置集合取 color-only 项的 config，构造副本：根包含该 config、`line: {"name":"验收","stations":[]}`、`trains: [{"checi":["G1","",""],"type":"客运测试","passenger":1,"UI":{},"timetable":[]}]`。
2. 无编辑另存，确认 config 仍无 line_styles；默认客车宽度仍为 2.75。
3. 在现有类型配置界面只修改颜色，保存重开：颜色生效、line_styles 仍缺失、列车 UI 仍为空。
4. 单独制作 UI 为 `{"Color":"#fedcba"}` 的副本，改变类型线宽：保存后 UI 不出现冻结的 LineWidth，重开有效宽度取新类型宽度。
5. 再以 `{"Color":"#fedcba","LineWidth":0,"LineStyle":0}` 验证显式零值保留；类型宽度改变后零宽仍采用类型宽度，NoPen 不被转成实线。
6. 单独修改列车宽度为 5，确认保存的单车覆盖值确实为 5，未被误当继承值丢弃。

### C. 实际 Qt 应用往返

状态：**待验，环境阻塞**。未执行实际 Qt 应用打开、另存或 Swift 重开 Qt GUI 输出。

1. 在与参考基线尽可能对应的 Qt 应用中打开 A/B 的输出副本，检查类型颜色、线型、线宽和客货值。
2. 对依赖全局默认的文件记录 Qt 的全局类型配置，保持输入/输出比较时环境相同。
3. Qt 再另存，回到 macOS 应用打开；记录关键属性及非目标字段差异。
4. 真实有站点/时刻表样例须另做视觉检查；当前最小夹具不能证明整张运行图一致。

### 本轮环境、操作方式及证据位置

- 日期：2026-10-15，Asia/Shanghai；最后一张验证截图时间 14:29:52。
- 执行者：Codex；获授权后实际操作原生窗口、菜单、Picker、Stepper 和 NSColorPanel；通过辅助功能读取控件数值，并读取落盘 JSON 复核。截图仅截取指定临时进程窗口，均已打开检查。
- 受测 Swift 提交：`babd67dd44c5cf306fc505d56c5611cea4eb1d0a`；应用版本 0.1.0（build 1），macOS 27.0.1（26A434）。本轮没有修改或重新构建业务源码。
- 应用：`/private/tmp/qetrc-s1-gui-current.YfwaSd/qETRC S1 Current.app`，bundle ID `org.qetrc.s1current`，独立可执行文件名 `QETRCS1Current`。仅临时副本的打包元数据和可执行文件名被调整，以避免同名应用定位混淆。
- 受测可执行文件 SHA-256：`a84cb0dfcae83d583f9892b669f029f7e00875677727dfd1264d6552473e0710`。
- 以下文件名均相对于 `/private/tmp/qetrc-s1-gui-current.YfwaSd/`。夹具、脚本、输出和截图仅保留在临时目录，**未纳入 Git，可能被系统清理**；本提交保存验收记录及证据哈希。
- 通过 `open -a` 明确指定上述应用打开临时文件；保存使用其“文件 → 保存”，重开前点击测试文档关闭按钮。没有覆盖真实运行图或仓库夹具原件。

### B 执行记录：预期与实际结果

| 项目 | 输入及实际操作 | 预期结果 | 实际结果与输出 | 结论 |
|---|---|---|---|---|
| B1 稀疏配置无编辑保存 | `B-color-input.pyetgr`：仅规则、类型颜色及默认客车宽度 2.75；通过 GUI 保存为测试副本，再关闭重开 | 不新增 line_styles，UI 仍为空，类型采用默认宽度 | `B-color-noedit-verified.pyetgr` 已实际重新编码落盘（3655 字节）；config、UI 与输入相等；重开颜色 #123456、实线、AX 线宽 2.75 | 通过 |
| B2 只修改类型颜色 | `B-color.pyetgr` 类型规则 → 客运测试颜色池 → 原生 RGB 滑块 → 十六进制 2468AC；保存、关闭重开 | 只新增颜色变化，不固化继承宽度或单车 UI | `B-color-edited.pyetgr`：颜色 #2468AC，无 line_styles，UI 为 {}；重开颜色 RGB=(36,104,172)/255，线宽仍 2.75 | 通过 |
| B3 修改类型线型、线宽 | 在 B2 上通过 Picker 选点划线，类型线宽 Stepper 从 2.75 加到 3.0；保存、关闭重开 | 对应线型和宽度落盘且重开一致，单车继续继承 | `B-style-edited.pyetgr`：line_styles[客运测试]=[4,3]，颜色仍 #2468AC，UI 为 {}；重开类型控件为点划线、3.0 | 通过 |
| B4 部分列车画笔 | `B-inherit-input.pyetgr`：类型 [2,2.5]；G1 UI={}，G2 仅 Color=#fedcba，G3 为 Color、LineWidth=0、LineStyle=0；GUI 将类型宽度加到 3.0，保存重开 | G2 缺失宽度继续继承，G3 显式零宽继续继承；不绘制标记保留 | `B-inherit-edited.pyetgr`：类型 [2,3]，三车 UI 分别原样保留；重开 G2 宽度 3.0，G3 宽度 3.0/不绘制，颜色仍 #fedcba。G2 的部分 UI 线型显示实线，未将缺失 LineStyle 固化写回 | 通过（Swift GUI；完整 Qt Train 对照仍待 C） |
| B5 单车显式覆盖 | 在 B4 重开的 G2 运行线宽 Stepper 从 3.0 加到 5.0；保存、关闭重开 | 用户明确设置的单车宽度不会被当作继承丢弃 | `B-single-width5.pyetgr`：G2 UI={Color:#fedcba,LineWidth:5}，未补写 LineStyle；重开宽度 5.0 | 通过 |
| B6 类型与单车显式零值 | `B-zero-input.pyetgr`：类型 [0,0]、default_keche_width=0；单车 UI 的 LineWidth/LineStyle 均为 0；先无编辑保存重开，再 GUI 将类型宽度加到 0.25，保存重开 | 无编辑保留所有零值；改类型宽度后仅目标类型宽度改变，单车零值继续表示继承/不绘制 | `B-zero-noedit.pyetgr` 的 config、UI 与输入相等；重开类型控件为不绘制/0；`B-zero-edited.pyetgr` 类型 [0,0.25]，默认宽度仍 0，单车零值未变；重开类型、单车 AX 宽度均为 0.25，线型不绘制 | 通过 |
| B7 类型字段全部缺失 | `B-missing-input.pyetgr` 的 config 仅 extension_config；GUI 保存、关闭重开 | 不因界面读取默认值而新增三项类型配置 | `B-missing.pyetgr` 已重新编码落盘（3379 字节）；config、UI 与输入相等，扩展字段保留；重开成功 | 通过（缺失字段保留；Qt 全局默认屏幕表现仍待验） |

B1–B7 的落盘目标字段分别用 `jq -e`/`jq -s -e` 复核，全部断言为 true；这属于 GUI 保存结果核对，不增加或替代原有 Swift 单元测试数量。本轮无业务代码改动，未重复完整 swift test；197 项通过为上一批次基线。

执行中有自动化定位重试：关闭 Sheet 后立即点击保存曾未写出目标文件，等待界面稳定并确认目标主窗口后重新保存，最终以 JSON 和关闭重开结果验收；单车步进控件名称随数值变化，旧脚本仅加到 3.5 后失去引用，改用稳定父控件定位继续到 5.0。首次按进程名称截屏未匹配窗口，改为已核实 PID 后成功。上述均为验收脚本/时序问题，没有修改应用代码，也未将失败的尝试记为通过。

显示精度限制：原有文字只保留一位小数，2.75 显示为 2.8、0.25 显示为 0.2；AX 控件数值与 JSON 保留 2.75/0.25。没有将文字舍入误判为数据丢失。

### C 环境核查及非 GUI 补充检查

- 在 `/Applications`、项目的 upstream/legacy-mac/dist/.build 和系统索引中未找到可执行的完整 Qt qETRC 应用；dist 应用是 Swift 版本，不能作为 Qt 参考应用。
- 本地 Qt 为 6.7.3；参考源码声明 qETRC 1.9.10。在 `/private/tmp/qetrc-s1-qt-gui-build.Ew5YrM` 尝试 CMake 配置，设置 `FETCHCONTENT_FULLY_DISCONNECTED=ON` 并关闭自动安装，只写临时构建目录。
- 配置实际失败于 upstream/CMakeLists.txt:107：缺少 `SARibbonBarConfig.cmake`/`saribbonbar-config.cmake`。未下载、安装依赖或改动 upstream/legacy-mac；没有形成可运行 Qt GUI。
- 因此 C1 实际 Qt 打开 Swift 输出、C2 实际 Qt 属性检查、C3 Qt GUI 另存后 Swift 重开及 C4 有站点运行图视觉对照均为**待验**。此环境构建失败不列为已证实的应用业务失败。
- 单独运行现有 `/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe`，输入本轮 GUI 保存文件。其实际解析结果如下，**仅为 Qt TypeManager 探针证据，不属于 Qt GUI 验收，不加载完整 Train/Diagram**：

| 文件 | Qt 解析的客运测试 [颜色,线型,线宽,客运标志] |
|---|---|
| B-color-input / B-color-noedit-verified | [#123456,1,2.75,true] |
| B-color-edited | [#2468ac,1,2.75,true] |
| B-style-edited | [#2468ac,4,3,true] |
| B-inherit-input → B-inherit-edited | [#123456,2,2.5,true] → [#123456,2,3,true] |
| B-zero-input / B-zero-noedit | [#123456,0,0,true] |
| B-zero-edited | [#123456,0,0.25,true] |

上述类型字段与 Swift 重开读数一致；Qt 未执行完整单车画笔解析，不能据此完成 B4/B6 的跨端最终确认。

### 截图证据

截图仅包含临时测试应用，时间为 2026-10-15 Asia/Shanghai。均已实际查看；最小夹具无车站、无时刻表，截图不能证明运行线绘制效果。

| 文件 | 时间 | 可见内容 |
|---|---|---|
| B-inherit-zero.png | 14:26:19 | G3 继承线宽 3.0、线型不绘制 |
| B-sparse-default.png | 14:28:49 | 稀疏配置重开后类型规则、原始颜色及实线；精确宽度由 AX 读取 |
| B-single-width5.png | 14:28:49 | G2 保存重开后单车宽度 5.0 |
| B-zero-reopened.png | 14:28:50 | 单车零宽继承类型 0.25 后的控件，文字显示 0.2、不绘制 |
| B-type-style-reopened.png | 14:29:52 | 已保存 B-style-edited 重开，类型颜色和点划线，检查器宽度 3.0 |

### 关键证据 SHA-256

所有路径相对于上述临时验收目录。

```text
fb6e5379dd102bebbb747d0058d4c8d133a72ad9b0678f68bbf3346fd07922bd  B-color-input.pyetgr
cea7cda93de4dfa19162012f0dbcb2ba984da211ed77cb0ce64947a9f7a34591  B-color-noedit-verified.pyetgr
0ef4d258578442e752da13d93c36ab9ec83ed76608995284ffcf720f142526ca  B-color-edited.pyetgr
aeaa33b8f274563f58fa2217b012d2072af5e08bac31afa4bf3ab6f20eeab002  B-style-edited.pyetgr
5365ba10201aad340ed2b36b89208d64c46c06269360ed130ec33c0779642a44  B-inherit-input.pyetgr
204d8f5f556ffb01d660c03912cc9674da0321bb663b18a9138197953d14ae99  B-inherit-edited.pyetgr
0ca38d63d508b845836497e8f9ed4c190876b4d841beaf07fcd12737378fc780  B-single-width5.pyetgr
66ad6f487955c49c8342f849f582efef119ec8e7f28117f3c0ef7bc146b42d18  B-zero-input.pyetgr
08d778a17987d6e31fd1aa0731d2893b09aa64448f0c528aa86499ff5bb3d00a  B-zero-noedit.pyetgr
4d24c049d32603f7a3816d7581614bc05d6d60c410490c6cb4e499f35371a2f4  B-zero-edited.pyetgr
4bc642cc075689d6fb2f572f2726aaa3b13be7b0854d682be5b7ca6787c0bf6a  B-missing-input.pyetgr
5478e16f805091caa072f68bcc49ee4b30fcea2434b8b386ef7163d135d03bcc  B-missing.pyetgr
fdbe009ed32529e71bb613c2f0c5f45ee3512653462e770d424a57b9ec21144a  B-inherit-zero.png
e857d6799a9e1fa56ab74a688c009c1eb6357790ff747744e4ecf60ffedf8c8c  B-sparse-default.png
9f90adb0049ec6c94eaaa2c670e0f2ba071258de51e5334317e9115228c6e990  B-single-width5.png
d8b40458e6e9379d1a25458424f34296a5a0c3b41e8c9ca1bd7ae31aeccb0c84  B-zero-reopened.png
668f89ee1a054283ddc5b1d8d24ecc6fa02f733810a169c09afbf22daff33b98  B-type-style-reopened.png
```

早期 `B-color-noedit.pyetgr` 只是未确认落盘的尝试，不作为验收证据；最终使用 `B-color-noedit-verified.pyetgr`。其他早期脚本中间输出也以表中明确列出的最终文件为准。

### 本轮范围与 Git 审计

开始时工作区干净，HEAD 为 babd67d。本轮业务源码、Tests、Package.swift、Packaging 与 babd67d 的 Git 差异为空；upstream 710 项 SHA-256 于 14:29:46 复核全部一致，legacy-mac 工作区也无未提交修改。未开展 S2。

本轮仅将此验收文档纳入独立本地提交，提交号由交付报告及 Git 历史记录；不推送远端。临时脚本/文件不进入仓库。

## 6. 遗留风险与最终结论

- 自动化仅证明上述配置范围。Qt 探针未动态加载完整 Train/Diagram；单车部分画笔由 Swift 往返与 Qt 源码规则支撑，仍需实际 Qt GUI 验收。
- Swift 不读取用户 Qt 全局配置，透明类型或外部继承的屏幕表现不保证与 Qt 相同；已验证无编辑保存不会冻结它们。
- QColor 的完整颜色语法、自定义虚线、所有异常成员及所有未来扩展字段不在全面支持范围。新增严格校验会拒绝此前被默认化的部分畸形输入，拒绝时不写文件。
- 未修复历史时间回退、记录跳过、诊断 UI 丢弃等其他问题；不以本批次声明全文件无损。
- 原始 upstream 的远端 commit 来源仍未确认；本地内容基线固定且未变化。
- 本轮限定 macOS 样例未确认新的业务功能失败；实际 Qt GUI 环境配置失败、自动化脚本定位重试已分别记录，不冒充业务通过或业务失败。
- **结论：A 沿用此前实际通过结果；B1–B7 的 macOS GUI 保存重开通过；C 实际 Qt GUI 往返仍待验。S1 整体保持条件通过，尚不满足完整最终验收标准。** 阻塞项为完整 Qt 应用及依赖、真实 Qt 文件往返、相同全局配置下的表现确认，以及有站点/时刻表运行图视觉对照。
- 本轮交付验收报告后立即停止。后续修复、设计或下一阶段工作均等待用户新指令。
