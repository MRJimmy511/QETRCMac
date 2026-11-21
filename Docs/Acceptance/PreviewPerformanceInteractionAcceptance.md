# Preview 运行图性能、两轴交互与辅助表格优化验收记录

日期：2026-11-20。范围：负责人批准的 P0–P5 及新增 Shift+滚轮横移。状态：**已完成本批实现、最终635项回归及本报告追加记录中的真实GUI补验；密集场景仍有帧时间尾延迟，不宣称恒定高帧率。正式签收由负责人决定。** 最终状态见下方2026-11-21追加记录；候选10阶段记录按历史保留。

## 1. 基线、输入和保护

- 当前 HEAD：`ffcd778c3018982f89c89d23c55043e8a57e8ba8`，main。HEAD 不包含全部 S1–S6 及本批实现，工作区和既有暂存内容均保留。
- 官方：qETRC 1.9.10 / R81，`8c83b979046224fa6152b1c45b43c61c5fedaf16`。
- 本批证据根：`Local/PerformanceImplementation/20261119-172325/`，以下路径均相对此目录；原始性能基线：`Local/Performance/20261119-161942/`。
- 恢复材料：`inputs-before.json`、`recoverable-inputs.tar.gz`、`working.patch`、`staged.patch`、`workspace-materials-checkpoint-08.tar.gz`。历史证据未覆盖。
- 最终保护审计：`protection-audit-final10.json`。upstream 710/710；初始输入无丢失；原有测试未改；S1–S6 冻结恢复点未变；暂存二进制 patch 与开始时相同；`git diff --check` 退出0。
- 与本批开始快照相比，13个既有生产文件改变，新增8个生产文件及1个测试文件。Session、Registry、时间、绑定和算法实现未改变。Workspace 仅调整两处导出 renderer 的自适应布局输入。

## 2. 已实现结构

1. 每窗口不可变场景 memo：身份包括 Session、documentID、完整 revision、页面、列车集合、选择、两轴及折叠状态；仅保留一个修订的场景。滚动从原生 clip bounds 读取，不因滚动重新绑定、生成全部场景。
2. 运行线和标签预分组、站点坐标复用；视口候选筛选和保守空间索引。超大包围盒回退粗筛，不截断原始路径；保留虚线相位、绘制顺序、NoPen 和精确命中判断。
3. 文字缓存：字体等值键，NSCache 4096项/8MiB估计成本预算；不是精确驻留内存承诺。几何数组占用另行估算，不包括全部对象开销。
4. 原生 NSScrollView 与 NSView 共享绘制/命中坐标；锚点按时间和每条线路内部位置还原，多线路固定间隔独立处理。X/Y各0.1–8，整体0.25–4；极值有限、可逆。
5. 自适应侧表：实际表头/数字自然宽度+两侧至少6pt，等宽数字，不压缩数值字体；X/Y只影响中央几何，整体捏合同时缩放页面。窄视口横向滚动完整页面，用户主动折叠侧表；不自动隐藏业务数据。
6. 键盘草稿不修改文档；Enter调用既有事务，Esc、失焦及取消不提交。普通文本框继续处理自身方向键；没有全局键盘钩子。
7. 完整页与当前视图导出继续分离。完整页不应用窗口选择/筛选/临时轴比例，当前视图捕获窗口实际状态；都使用相同的自适应布局规则。

## 3. 修改文件

新增：

- `Rendering/DiagramLayoutMemo.swift`：场景身份、memo及空间索引。
- `Rendering/DiagramTextCache.swift`：有界字体/文字度量缓存。
- `Rendering/DiagramAuxiliaryColumns.swift`：侧表自然列宽。
- `Interaction/DiagramViewTransform.swift`、`DiagramGeometryAnchor.swift`：显示变换和几何锚点。
- `Interaction/DiagramScrollGesture.swift`、`DiagramViewportCommand.swift`：原生事件路由和显示命令。
- `Interaction/DiagramNativeViewport.swift`：原生视口、命中、预览与局部键盘焦点。
- `Tests/QETRCMacTests/PreviewPerformanceTests.swift`：19项回归。

既有生产文件：`Rendering/DiagramCanvas.swift`、`DiagramScene.swift`、`DiagramLabels.swift`、`DiagramCGPainter.swift`、`DiagramTypography.swift`、`DiagramDecorations.swift`、`DiagramPresentation.swift`、`DiagramPrinting.swift`、`DiagramPagination.swift`；`Application/WindowState.swift`、`DiagramWorkspace.swift`；`UI/WorkspaceView.swift`；`App/QETRCMacApp.swift`。

## 4. 候选10阶段完整回归与 Qt 对照

`full-final-10/result.json`、`full.log`：**631通过、0失败、0跳过、退出0**。原612项保留，新增19项。最终180项源码/测试输入前后和当前文件一致，原始日志哈希核对成功；本次恢复未改生产或测试，未无意义重跑。

九类探针实际执行304次：algorithm44、binding38、config7、endpoint21、scene62、semantics79、timeIntegration14、trainTime1、typeConfig38。scene为61次实际原生比较、1次参考安全拒绝，不能混算。二进制路径、SHA-256及逐次调用见正式结果及invocations目录，最终再次核对全部匹配。

测试包括：缓存身份、Undo后generation、NoPen命中、两轴/侧表、锚点、动量锁定、键盘事务及redo、失焦取消、返回原点不提交、稳定列车导航、视口显露、裁切边界和Shift双类滚轮。修复前失败与Astra复现日志全部保留。

## 5. 性能结果与测量边界

硬件：M1 Max（10 CPU/24 GPU）、64GB，macOS27.0.1，Xcode/Instruments27.2，LG5K60Hz、逻辑2560×1440。没有恒定温度/功率控制。全部Release，输入采用同一归档数据；四份合成输入JSON语义一致，另有五份真实文件。

下表是**离屏1200×800裁剪绘制函数**，不是屏幕FPS。原始基线采用同进程预解码/暖运行，最终采用逐例独立进程；绘制各3次取中位数。数据、裁剪尺寸一致，但进程/cache暖度与自适应侧表几何有差别，不能将比值作为严格受控的纯算法加速倍数。逐例完整命令、CPU user/system/wall、首次解码/布局、全部样本见 `PerCaseMetrics10/`；原匹配方法的中间比较见 `final-measurements.jsonl`。

| 输入 | 趟数 | 原绘制ms | 最终绘制ms | 最终命中ms | 进程峰值MiB | 全页PNG/PDF ms |
|---|---:|---:|---:|---:|---:|---:|
| synthetic-100.pyetgr | 100 | 29.3 | 5.94 | 0.169 | 78.0 | 83.7 / 13.4 |
| synthetic-1000.pyetgr | 1000 | 312.7 | 11.30 | 0.207 | 128.3 | 261.4 / 70.7 |
| synthetic-3000.pyetgr | 3000 | 1598.4 | 70.94 | 0.277 | 239.5 | 834.0 / 196.6 |
| synthetic-500.pyetgr | 500 | 139.8 | 10.53 | 0.270 | 100.9 | 168.4 / 38.0 |
| 京哈线京秦段列车运行图20260701.pyetgr | 211 | 621.7 | 6.91 | 2.453 | 122.3 | 140.7 / 29.4 |
| 京哈线沈哈段列车运行图20260701.pyetgr | 144 | 1044.8 | 12.35 | 3.965 | 170.0 | 315.5 / 31.9 |
| 京哈线秦沈段列车运行图20260701.pyetgr | 345 | 371.2 | 7.77 | 0.852 | 128.9 | 238.7 / 33.1 |
| 哈大高铁.pyetgr | 492 | 894.0 | 3.42 | 2.514 | 279.4 | 492.7 / 81.8 |
| 武九线列车运行图(2026一季度).pyetgr | 42 | 156.3 | 3.72 | 1.437 | 80.8 | 83.6 / 14.1 |

九例退出0、无场景诊断、场景构建计数均1。命中列为3次中位数，首次索引构建成本仍在原始数组内。峰值RSS是每例进程，不是全部cache内存，也不与原基线累计RSS直接比较。3000趟最终单次绘制仍可超一帧预算，没有60FPS承诺。

Instruments Time Profiler：原基线主要为绘制、全场景生成/坐标查询；优化阶段 `optimized-cpu-03.trace` 在同类3000趟工作负载下采样权重21719→3044ms。此为统计采样、包含重叠调用及导出，且是最终字体key/裁剪前的中间候选，不能冒充最终10 CPU负载结论。最终逐例CPU时间见各case `command.json`/time输出。未取得可靠的最终GPU利用率及SwiftUI全部重建计数。

真实滚动已通过AX滚动条位置证明发生位移。原、候选04、08的窗口均1120×772，但画布高度因工具栏变化为594.5/655/627，不能当成完全相同视口的FPS对照。Instruments原始surface记录包含系统及其他进程；旧汇总未严格过滤，已保留并由 `surface-metrics-attribution-correction.json` 替代。按narrative展开后仅取明确目标PID行：原基线19条median16.668/p95=p99 33.335ms；04为60条16.668/33.335/33.335ms；08为51条16.668/16.668/16.668ms。**这些是表面显示持续时间（含静态持有），不是CPU绘制时间或持续FPS；最终10的活跃输入屏幕帧p95/p99仍待验。**

30分钟压力：`soak-pool-complete-30min.jsonl`，1800.1秒、6961轮、232代，样本场景构建均1，原时刻恢复；后半RSS约228.6–234.8MiB，末值约235.5MiB。是离屏绘制/命中/历史负载，不是30分钟物理GUI操作。旧局部autoreleasepool测试增长和中断记录保留；修正临时测试循环的释放范围后稳定，不据此宣称所有GUI生命周期无泄漏。

## 6. 操作与快捷键

| 操作 | 行为/焦点边界 |
|---|---|
| 普通滚轮、双指上下/左右 | 原生纵/横滚动 |
| Shift+滚轮 | 横向滚动，保留方向和动量；不改变X/Y比例 |
| Command+滚轮 | 仅时间轴缩放 |
| Option+滚轮 | 仅车站轴缩放 |
| 触控板捏合 | 整体页面缩放；负责人已实际确认可用 |
| Cmd+Option+左右/上下 | 时间轴/车站轴缩放；仅画布焦点时启用 |
| Cmd +/-、Cmd0、Cmd9 | 整体放缩、恢复100%、适应窗口 |
| CmdShiftD | 聚焦运行图 |
| 画布左右 | 按稳定文档顺序选择列车 |
| 画布上下 | 选择到达/出发/通过点并显露所选位置 |
| Option左右 / ShiftOption左右 | 所选时刻±1秒 / ±10秒草稿 |
| Enter / Esc | 提交现有事务 / 取消草稿 |
| Tab | 从画布进入Inspector车次文本框 |
| CmdZ / CmdShiftZ / CmdS | 原有撤销 / 重做 / 保存 |
| CmdD、CmdOptionT | 原有复制 / 时刻调整面板 |

工具栏/窄窗比例popover提供精确X/Y/整体值、重置及主动折叠侧表。X/Y是窗口临时显示值，不写页面配置；整体缩放不改变列车时刻或里程。鼠标修饰键拖动继续S6语义；滚轮路由有阶段锁定，缩放动量不二次误缩放。

## 7. 候选10阶段真实 GUI 与导出验收矩阵（历史）

最终候选10：`/private/tmp/QETRCPreviewOptimizationCandidate10.app`，bundle `org.qetrc.preview.optimization10`，可执行SHA-256 `c273fe0ff7f8a38f34f7e194d51e38326d641f023cdd872e26440182283af499`；身份记录 `gui-candidate-10-identity.json`，生产输入对应完整回归10。应用身份仅改临时Info.plist并重签，未加测试业务逻辑。

| 项目 | 结果与证据 |
|---|---|
| 实际键盘选择P1/P2/P3、秒级草稿取消/提交 | 候选10通过；`GUIFinal10/keyboard.log`及7张对应截图 |
| Undo/Redo和正常保存 | 候选10通过：07:31:14→15→14→15，磁盘保存15，500趟保留 |
| 保存后正常关闭/重开 | 候选05已通过；最终10重复核验尚未完成，不借旧候选补算 |
| 精确X150%、Y/整体100%、重置 | 最终10真实GUI通过，`precise.log`、`precise-X150.png` |
| Shift横移 | 候选08真实注入事件通过X 0→0.070298→0，Y=0；`shift-after.log`；不是物理滚轮硬件测试 |
| 捏合 | 负责人手动确认可用；`OwnerTouchpadVerification.md`；不是Codex物理操作或帧率测试 |
| Inspector焦点/文本方向键 | 候选08真实通过；`focus.log`、`inspector-focus.png` |
| 窄窗比例popover及帮助文字 | 候选08截图通过；最终10精确输入另有宽1238×854画布截图 |
| 哈大真实数据GUI | 最终10加载492趟；`hada-capture.log`实际画布558×627（文件名wide不代表宽视口）。可见左侧数字完整；右侧客货对数未在此截图显示，仍待GUI核对 |
| 多窗口独立比例 | 已建立两窗口，A150%日志、B正常加载；尚缺完整B100%及交叉复核，不能判完整通过 |
| 五份真实全页PNG/向量PDF | 真实导出实现的独立程序已通过，`AdaptiveExports/results.json`及产物；侧表每边至少6pt、无压缩数值、revision/checkpoint不变。非原生SavePanel GUI验证 |
| PDF结构 | 五份实际页面尺寸对应场景，PDFKit文字非空；原始结构扫描0个Image XObject声明；见 `adaptive-pdf-structure-readonly.json`。不是位图嵌入PDF |
| 完整/当前视图原生PNG/PDF面板 | 最终10尚未完成；实际导出目录当前为空，不能从探针产物补算GUI保存成功 |
| 最终10屏幕活跃输入p95/p99及GPU | 待验，不能以离屏函数或旧候选替代 |

恢复时测试PID21364仍在，窗口为哈大高铁与成渝铁路。公开正常激活返回失败（exit3），已停止输入并请求负责人置前。只读AX窗口日志 `resume-windows-readonly.log` 保留；没有盲点、改权限或绕过系统限制。历史自动化脚本失焦、modifier污染和POSIX pause命名冲突的失败记录均保留，未当成应用通过证据。

## 8. 独立审查、剩余事项与停止边界

Astra逐轮审查已定位并验证修复：多线路锚点、原始标尺下限、拖回原点、导航顺序/显露、旧renderer与锚点异步时序等。最终只读审查未发现新的确定性源码阻塞，确认180输入、631结果、九例性能及精确比例。正式意见另见 `Reviews/PreviewPerformanceAstraReview.md`。

尚不能宣布本批全部验收门槛满足：需补最终候选原生导出、关闭重开、右侧数值GUI、多窗口交叉比例及受控活跃滚动/缩放帧时间；GPU指标和长时间真实GUI覆盖未取得。NSTableView既有警告未证明根因，未重构表格。实体触控板/鼠标差异、其他屏幕/DPR和系统版本不外推。

无需扩大S1–S6业务实现即可补证。所有修改、失败及中间候选保留，不提交、不推送、不启动其他阶段；最终签收由负责人决定。

## 本次恢复结束记录

正常公开退出接口返回成功，候选10已退出（退出日志落盘UTC 2026-11-20T13:17:27.451060+00:00）：`GUIFinal10/resume-normal-close.log`（ownedPID21364、terminated=true）。未强制终止，也未关闭dist中的用户应用。最新恢复层 `final10-input-checkpoint.tar.gz` 含192项输入，归档当时报告版本；后续收尾文字另有文件哈希清单。恢复说明 `RESTORE-FINAL10.md`。本轮未增加生产/测试修改、未重复完整测试、未提交/推送；仍保持上述GUI待验结论。

## 2026-11-21 最终追加记录

用户实际发现滚动残影后，暂停签收并确定性复现；候选11最初修复在GUI仍失败，最终用标准bounds通知覆盖原生滚动/尺寸变化，候选12宽窄视口实际复验通过。详见[滚动修复报告](PreviewScrollOverlayFix.md)。保留全部失败和无效测试夹具说明，不用中间633项结果替代最终结果。

最终候选13包含负责人确认的macOS菜单栏清理。最终完整回归**635通过、0失败、0跳过，九探针304次、180输入一致**，原612项未改；本批23项Preview测试。证据`ScrollOverlayBug20261121/full-final-13/`。

候选13已补齐原生完整页及当前视图PNG/PDF、A/B窗口独立比例和哈大左右表格GUI；候选10及13实际重开均核对P3保存值15秒。此前待验清单按这些新证据更新，不抹去历史失焦/误读字段/不合预期目标的记录。首次Documents保存经负责人确认是手动点击/回车，文件不删除不移动，后续四项导出均严格验证临时目录和实际返回URL。

最终真实滚动122项目标进程活跃surface记录p95约141.7/p99约187.5ms；此为surface hold，非CPU绘制时间或恒定FPS，且不能与旧视口/节奏做严格倍数比较。密集场景尾延迟仍需后续优化，GPU无可靠per-app利用率结论。缩放原始trace及后续补充指标见最终证据目录。五份真实离屏数据和30分钟压力结论仍保留其方法边界。

负责人最后明确授权本地提交及GitHub推送，覆盖本报告早期“不提交/不推送”的执行约束。既有独立上传副本`Local/GitHubUpload/20261119/repository`与主项目采用不同历史，复用已存在的私有远端，不强推、不重写历史；只同步经核验的项目文件，不上传Local或Data/Private。最终提交号和保护核验归档于本机发布记录。

最终补充：候选13实际两轴缩放40事件，目标可归属surface样本仅8项，样本p95/p99约158.3ms，不能外推为总体缩放流畅性或FPS。正常退出确认见最终`Candidate13/normal-close.log`。独立终审支持限定交付，明确保留性能尾延迟；未承诺全部性能目标达成。
