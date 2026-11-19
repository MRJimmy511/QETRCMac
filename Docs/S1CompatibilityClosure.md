# S1-COMPAT-CLOSURE：官方语义核查与最小修复

2026-10-19，Asia/Shanghai。主 HEAD 保持 `ffcd778c3018982f89c89d23c55043e8a57e8ba8`。

## 交付结论

**本轮确认的默认类型、页面继承及默认类型别名问题已实施最小修复，限定自动化/文件语义矩阵通过；S1 整体验收仍不建议直接签收。**

最终完整回归 **435 通过、0 失败、0 跳过**，比基线新增 9 项测试。两个既有 Qt 探针及新增配置语义探针均实际启用。另有 21 组类型/UI 组合、7 组页面、配置编辑/Undo 与真实保存服务落盘对照。59 份矩阵证据中包含 14 份真实保存服务输出的运行图字节副本，不把嵌套 JSON 比较当成 GUI 保存。

B2 在新临时应用中实际加载，显示 16 趟列车、20 站，公开列表层级存在“新车次”；标准行选择失败，**仍没有该车 Inspector 显示证据**。本轮没有成功完成修复后的配置 GUI 编辑/保存/重开，不能用自动化通过替代。因此不签收 S1，不提交、不推送，不进入 S3–S6。

## 基线与证据可信边界

- 官方冻结 qETRC `8c83b979046224fa6152b1c45b43c61c5fedaf16`，1.9.10 / R81；SARibbon v2.5.7。没有替换冻结源码、下载新依赖或重建 Qt GUI，也没有使用旧版 1.7.11。
- 既有 S1-GUI/01/02/03 的未提交成果完整保留，没有 reset、清理历史或覆盖真实用户文件。
- 原官方 GUI 可执行文件仍为 SHA-256 `a9a086b331f58a88e9da8b112075cc0de88a2a8ef1702cdce374996434b0a4ea`。本轮**没有新做官方 Qt GUI 操作链**。
- 新 `compat_semantics_probe.cpp` 链接未经修改的官方 `Config`、`TypeManager`。配置解析和类型表是这些官方函数的实际运行结果；Diagram/DiagramPage 的选择/继承入口及 Train 的画笔构造是按官方源码实现的窄输入适配，不是动态加载完整 Diagram/Train，更不是 Qt GUI 验收。
- 适配器边界依据 `diagram.cpp:1454–1466`、`diagrampage.cpp:61–75`、`traincollection.cpp:18–22`、`train.cpp:55–94`。结果中没有把其他字段“探针透传”误算作 Qt 全文档保存。
- 参考策略是官方**内建默认配置**及 `SystemJson.transparent_config=true`。Swift 不读取另一个 Qt 安装目录中的个人 config.json/system.json。本轮未解决跨安装个人偏好的同步。

## 确认缺陷与证据表

| 项目 | 官方行为与位置 | 修复前 Swift 行为 | 最小输入及保存风险 | 处理 |
| --- | --- | --- | --- | --- |
| 默认类型表缺失 | `diagram.cpp:1408` 初始化内建表；`typemanager.cpp:48–61` 缺规则时继承，失败回退；`:246` 内建类型和正则 | Domain 用列车序号调色板，本地解析为空；通勤宽度可能为 0/1 而非 1.5 | 根 config 缺失、type=通勤、UI 缺失/{}；默认显示语义不一致，不能因字段未丢失就判兼容 | Compatibility 解析内建有效表；Source 保留原字段缺省，不无条件写回 |
| 缺 type_regex 的局部覆盖 | TypeManager 先继承默认表再施加局部颜色/线型 | 只构造局部类型，丢失其余有效默认项 | 仅 `default_colors.通勤` 时应沿用通勤宽 1.5 | 对照后修复继承顺序 |
| 空表/透明类型回退 | `typemanager.cpp:196–242`，仅默认类型的表被拒绝；transparent_types 在全局开关启用时回退 | 空有效表或应用被 Qt 忽略的局部值 | 显式 type_regex=[] 或 transparent_types=true；若编辑后仍写进被忽略的配置，编辑会不生效 | 无编辑保持原字段；实际编辑被忽略表时才显式脱离回退并写出有效配置 |
| 未注册显式类型 vs 默认类型 | `typemanager.cpp:93–107` 的 findOrCreate 使用基础绿色宽 1；defaultType=其他_ 可另外配置 | 使用配置的 default 兜底所有未知类型 | 配置 default=#abcdef、宽1.2，列车 type=其他（无下划线）；Qt 应绿色宽1 | 为实际列车未注册类型解析基础画笔；保留其他_ 的配置默认笔 |
| 页面整体继承 | `diagrampage.cpp:61–75`：缺/空/透明页面继承运行图；非空部分配置不逐字段继承根 | 对所有页面独立使用硬编码回退；透明标记不生效 | 根 seconds_per_pix=62，页面缺 config/{} 时 Swift 为25；true+局部99时 Qt 为62 | 新窄页面兼容适配，区分整体继承与独立部分配置 |
| 无编辑保存与脱离继承 | `config.cpp:75–82/179–184` 的透明语义，配合 DiagramPage 回退 | 无条件写出计算默认值；例如继承页可能保存成不等价的显式25 | 页面缺配置而根为62，旧输出物化25，Qt 重开改变有效配置 | 捕获导入配置基线；无编辑精确保留 config 缺失/空/透明。继承页实际修改时才写出有效配置并明确 transparent_config=false |
| 默认类型编辑别名 | `typemanager.cpp:13–14/220–239/298–330`：default 键与其他_ 对象共享画笔 | 值模型中的两个键可编辑成不一致 | 编辑 default 后其他_ 内存画笔未更新，虽磁盘重开可能更新 | 现有 updateTypeStyle 同一事务内仅补两行别名赋值，Undo 共同恢复 |

首次新增 3 项复现测试失败，47 个断言差异，见 `before-targeted.log`。默认别名另有独立修改前失败记录 `alias-before.log`（1 项、3 个断言），不是事后只写通过测试。

## 第一阶段：默认类型矩阵

夹具 [s1-closure.json](../Tests/Fixtures/Compatibility/s1-closure.json)。7 种配置各与 UI 缺失、UI={}、UI.Color=#abcdef 交叉，共 **21 组**：

| 配置 | Qt 与修复后 Swift 的通勤有效画笔（无独立 UI） |
| --- | --- |
| 根 config 缺失 | #008000 / SolidLine / 1.5 |
| 根 config={} | #008000 / SolidLine / 1.5 |
| 有 config、缺 type_regex，仅覆盖通勤颜色 | #123456 / SolidLine / 1.5 |
| 明确规则、颜色、线型 | #654321 / DashLine(2) / 2.75 |
| 显式空 type_regex | 回退内建通勤 #008000 / 1 / 1.5 |
| 三个显式空类型配置成员 | 同上；磁盘空成员仍保留，不强行补全 |
| transparent_types=true 且局部有自定义值 | 全局内建开关下忽略局部，使用内建通勤 |

显式 UI 颜色在上述各组保持 #abcdef，缺宽继承有效类型宽，缺线型按 Qt 独立画笔默认为 SolidLine。无编辑及改车次后保存重开均比较官方结果；实际类型颜色编辑后再由 Qt 解读，撤销恢复原 config。全部内建类型画笔及 **35 条有序规则**另行逐项对照，并验证 unknown 类型与其他_ 不混淆。

不扩大声明：本矩阵未穷举任意正则冲突、非法 QColor/任意部分 UI 组合，也未读取 Qt 私人默认文件。有效规则/样式与“源文件字段存在性”分开保存，导出的有效内建表不等于源 JSON 被补写。

## 第二阶段：页面继承和保存

根配置为 seconds_per_pix=62、start_hour=3、text_color=#123456、margins.left=444：

| 页面输入 | Qt 与修复后 Swift 的有效 seconds_per_pix / start_hour / text_color |
| --- | --- |
| 缺 config | 62 / 3 / #123456 |
| config={} | 62 / 3 / #123456 |
| 仅 start_hour=7 | 25 / 7 / #0000ff（不是与根逐字段合并） |
| transparent_config=true，局部 seconds_per_pix=99 | 62 / 3 / #123456 |
| transparent_config=false，start_hour=7 | 25 / 7 / #0000ff |
| 透明标记缺失，seconds_per_pix=99 | 99 / 0 / #0000ff |
| 显式 start_hour=0、seconds_per_pix=0，含零边距/扩展 | 0 / 0 / #0000ff；零及扩展保留 |

- 每组核对无编辑保存时的 config 原始成员与缺失状态，再修改比例为17、保存、Swift/Qt 重开，核对其他有效值未变。
- 根 transparent_config=true/false 与透明页另行组合，验证根被忽略时回退官方内建25，或继承根62；配置编辑及 Undo 后的来源语义恢复。
- 透明页中原先被忽略的字体不能在脱离继承时意外变成生效字体。测试比较脱离前后的 Qt 有效字体串；继承根中不由 Swift 类型化处理的字体仍透传。没有新增字体模型或绘图改造。
- **实际保存服务证据**：7 种页面各完成未编辑落盘、Workspace 配置编辑、再保存、Data(contentsOf:) 重读、Swift 解码及 Qt 探针对照；保留 14 份 `.pyetgr` 输出，确认干净检查点与 Undo 历史仍有效。
- 另有 Qt 全局开关 false 的只读 B2 控制输出，但 B2 的 false 透明标记本身不能证明全部 true 组合等价；Swift 当前仅对齐官方内建全局开关，不宣称兼容任意外部用户设置。

## 修改文件和实现边界

| 文件 | 用途 |
| --- | --- |
| `Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift` | 内建有效类型、局部覆盖/回退、未知类型基础笔；源字段与有效值分离；仅实际编辑时脱离透明/无效表 |
| `Sources/QETRCMac/Compatibility/QETRCPageConfigCompatibility.swift`（新增） | 页面整体继承、缺省来源基线、稀疏写回和必要的编辑脱离继承 |
| `Sources/QETRCMac/Domain.swift` | 兼容解码/编码接线；DiagramPage 增加非序列化来源元数据；抽出原页面编码局部函数以捕获同一字段基线 |
| `Sources/QETRCMac/DiagramWorkspace.swift` | 仅在现有 updateTypeStyle 事务内同步 default/其他_，未改架构或新增事务系统 |
| `Tests/QETRCMacTests/S1ClosureTests.swift`（新增） | 9 项独立回归，含 Qt 动态对照、Undo 和真实文件保存 |
| `Tests/Fixtures/Compatibility/s1-closure.json`（新增） | 原始稀疏/透明/零值最小输入 |
| `Tests/QETRCMacTests/S1CompatibilityTests.swift` | 修正空有效表错误预期，保留并增加冲突优先级、显式空原值及内建有效值断言 |
| `Tests/QETRCMacTests/QETRCMacTests.swift` | 修正未注册类型错误预期，同时增加其他_ 配置默认笔断言；原保存断言保留 |
| `Tests/QtReference/compat_semantics_probe.cpp`、`build_compat_semantics.sh`（新增），`README.md` | 官方边界运行对照、隔离构建及真实覆盖范围说明 |
| 本报告与 `Docs/Evidence/S1CompatClosure/` | 原始失败、最终回归、输入输出、GUI、哈希及可恢复补丁 |

没有改 Renderer、时间、绑定、Registry、Session 或保存服务，没有第二份文档或 Undo 栈。页面来源元数据是导入时的字段/有效值基线，不是另一份可编辑页面；只在解码和编码中使用，不进入运行图 JSON。新建页面没有来源记录时保留原编码行为。

### 两项旧测试为何更新，而不是删除

`s1StandardEmptyConfigWinsOverConflictingLegacyFields` 以前断言有效规则/样式也为空；官方实际回退内建表。现在继续验证“旧别名不覆盖标准显式空配置”，并额外断言保存后仍是三个空成员。

`appliesQtTypeDefaultColorsAndLineStyles` 以前把未知类型“其他”当成“其他_”。现在分别检查未知基础笔和真正的配置默认笔；独立 Qt 动态测试提供运行依据。所有既有测试函数均保留，无跳过、无放宽容差。完整首轮失败 `full-attempt1.log` 原样保存，不将旧预期冲突掩盖成从未失败。

## Inspector 与真实 GUI 状态

使用当前兼容修复的独立临时 `/private/tmp/qetrc-s1closure.To4SVu/QETRCClosure.app`，bundle ID `org.qetrc.s1closure`，版本0.1.0/1。没有诊断业务注入或测试专用选择逻辑。进程 PID83414，NSWindow14293；可执行文件哈希见 `build-identities.sha256`。

- 系统正常打开 URL：`file:///Users/jim/QETRCMac/Docs/Evidence/S1GUI02/Files/B2.pyetgr`。历史 B2 SHA-256 仍为 `c88dc4c8f778ea9eb5709074b28b0c80a266377522c1be1dbf07d131b78417ec`。
- 首张截图仍是启动演示图，不计为打开成功。随后 [b2-ready-14293.png](Evidence/S1CompatClosure/b2-ready-14293.png) 确认真实“达成单线”、已打开B2、16车/20站及 Mac 改名 Inspector。
- `gui-ready-sidebar.log` 确认公开 AX 第23行有“新车次”。标准 `select` 返回 -1728；尝试正常 activate 后的只读动作查询又返回 -1719。activate 自身未获得完成回执，已中断该自动化命令，不能记录成成功激活。截图确认并未转到该车 Inspector，不推断通过。
- 本次生产构建没有注入 Session 日志，因此没有单独读取内部 Session.sourceURL；系统打开命令的真实 URL 与界面“已打开 B2.pyetgr”相互核对，但不冒称独立的 Session URL 断言。
- 本轮预检查返回 UI elements enabled=true，但不能据此推定所有窗口动作都获准/可靠；本轮没有再次记录 -25211，因此仅记**窗口引用/自动化阻塞，根因未定**。不把历史权限拒绝改写成本轮新错误，也不认定为应用漏显示成员。
- 停止后正常 Quit 请求返回 AppleEvent 超时 -1712。后续 `ps` 无该PID，针对该PID的 sample 也明确进程已不存在；未强制终止。保留超时与检查日志，不把超时命令写成成功回执。
- stderr 仍有既有 NSTableView 重入警告，未在本轮修复或宣称消除。
- GUI 二进制取自默认类型/页面修复后的构建；之后的两行默认类型别名事务补充只完成自动化验证。最终生产构建与该临时 GUI 二进制哈希分列，不宣称 GUI 覆盖了最后全部变更。

**未完成项：** 手动或可靠授权 GUI 选中“新车次”并显示 Inspector；最终构建的类型/页面配置实际编辑、保存、关闭及重开。没有让用户面对不明文件面板，也没有通过写模型状态制造结果。

## 回归、审计及可恢复状态

证据根目录：[S1CompatClosure](Evidence/S1CompatClosure/)。

| 记录 | 结果 |
| --- | --- |
| before-targeted.log | 3项失败、47个断言，生产修复前复现 |
| type-targeted.log / after-targeted.log | 类型2项通过 / 首批3项通过 |
| expanded-targeted.log | 当时6项定向通过 |
| full-attempt1.log | 432项运行，2个旧测试共4个断言失败；记录保留 |
| full-attempt2.log | 当时433项通过 |
| alias-before.log | 新别名测试修复前失败，3个断言 |
| final-full.log | 当时434项通过 |
| **final-disk-full.log** | **最终435通过、0失败、0跳过，进程退出0** |

最终命令设置 `QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.IBK3fA/qetrc_config_probe`、`QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe`、`QETRC_QT_SEMANTICS_PROBE=/private/tmp/qetrc-s1closure.To4SVu/compat_semantics_probe`，并沿用 S1-GUI-01 已验证的临时 Qt 平台插件路径。所有文件测试在独立临时目录执行；原始 B2 未保存、未修改。

- upstream **710/710** 一致。
- 旧保护清单78项：开始时78/78一致；结束时**72项未变、6项本轮授权变更**（3个现有生产文件、2个旧测试文件及探针README），无非授权差异。新增兼容文件不在旧清单，另由本轮输入清单固定。
- 历史 S1GUI02 六份运行图及 S1GUI03 证据清单均一致。历史临时应用未覆盖；生产 `.build` 文件因正常编译改变，记录新哈希，不冒称原构建哈希仍一致。
- 最终源/测试输入哈希为 `final-source-test-inputs.sha256`；审计过程遗漏README白名单的首次拒绝也保留，后按实际授权文件修正白名单，没有修改旧哈希基线。
- `git diff --check` 通过；`legacy-mac` 原有 `.DS_Store` 未动。`implementation.patch` 保留本轮已跟踪文件的可恢复差异，新文件仍在工作区，未提交、未推送。

## 签收建议与剩余风险

1. 可将本轮 **官方内建配置限定矩阵的自动化/文件语义修复**交付评审；不建议将 S1 整体标记完成。
2. B方向最后 Inspector 显示仍待实际 GUI 证据，不能用列表文本/探针补签。最终修复构建的配置 GUI 保存链也待验。
3. Qt 私人全局默认、全局透明开关非默认状态的全组合尚未对齐；文件保留与本次内建默认有效值对齐不等于不同安装偏好完全一致。
4. 字体实际渲染、侧栏绘制、布局和其他 S6 能力不在本轮。S1 有效配置修正不能被当成 S6 图形等价完成。
5. 任意非法/部分 UI 画笔、复杂重复正则类型属性等未穷举。当前没有用这些未测边界宣布全格式无损或整个软件无缺陷。
6. NSTableView 警告、间歇 AX 窗口引用和本次退出超时仍未归因，没有为追求签收扩展 UI/生命周期修复。
7. 新建页沿用原编码行为；复制/拆分页之后再编辑透明配置等旧业务组合未作专项验收，不能从直接导入页面矩阵推定全部旧命令都等价。

本轮到此停止。后续验收、风险接受或归档提交均等待负责人新授权。
