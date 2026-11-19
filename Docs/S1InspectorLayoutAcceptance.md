# S1 Inspector 按钮整改与 PageMissing 隔离复测

日期：2026-10-19（Asia/Shanghai）。主项目 HEAD：`ffcd778c3018982f89c89d23c55043e8a57e8ba8`。

## 结论

本轮 Inspector 界面整改、删除确认及原有 Undo/Redo 的限定测试通过；整改通过后才执行的全新 PageMissing 副本复测通过。未提交、未推送，不签收 S1 整体，不进入 S3–S6。

最终完整回归 **439 通过、0 失败、0 跳过**（原 435 项全部保留，新增 4 项）。两个原有 Qt 探针和配置语义探针实际启用。本轮没有重新开展 Qt GUI 双向往返，也不将探针结果冒充 Qt GUI。

本轮只修改一个生产文件 `Sources/QETRCMac/WorkspaceView.swift`；此前全部 S1 兼容修复、测试、夹具、原始失败文件及 GUI 证据均保留。

## 修改及职责边界

| 文件 | 本轮用途 |
| --- | --- |
| `Sources/QETRCMac/WorkspaceView.swift` | 把一排按钮拆成原有 Form 内可滚动的分组纵排；增加完整文字、辅助功能标签、禁用原因；新增删除确认与目标/修订核验 |
| `Tests/QETRCMacTests/InspectorDeletionTests.swift` | 4 项取消、确认和 Undo/Redo、选择变化、过期修订/无选择回归 |
| `Docs/Evidence/S1InspectorLayout/` | 独立应用身份、源码前后差异、测试日志、真实 GUI 截图、独立阶段文件、比较脚本和哈希审计 |
| 本文 | 本轮限定验收结论、历史失败处理及未覆盖范围 |

没有改动 Workspace、Session、保存服务、事务或 Renderer 的生产实现，没有修改业务算法、时间、绑定、上游及 legacy-mac。没有禁用 Inspector、撤销或绘图。

### 操作逻辑逐项核对

| 操作 | 保留的实际调用/入口与条件 |
| --- | --- |
| 删除列车 | 确认后才调用原 `removeSelectedTrain()`；会删除目标列车及其时刻表，沿用原历史 |
| 复制运行线 | 原 `duplicateSelectedTrain()`，会创建列车副本 |
| 拆分车次 | 原 `splitSelectedTrain(after:)` 菜单；不足 3 个经停站仍禁用 |
| 合并后续车次 | 原 `mergeSelectedTrain(with:)` 菜单，排除自身；不足 2 趟仍禁用 |
| 时刻平移 | 原 -5、+5、+30 分钟调用和区间调整 Sheet，未改变时间计算 |
| 区间换线 | 原 `isIntervalExchangePresented` Sheet；不足 2 趟仍禁用 |
| 时刻插值 | 原当前线路/全局插值菜单，不改算法 |
| 清理连续重复站 | 原 `removeDuplicateStopsFromSelectedTrain()`，会改动时刻表，未放宽调用条件 |
| 贪心排图 | 原按标尺调用；当前线路无标尺仍禁用，并显示原因 |

有标尺时原有“按标尺生成”条件菜单仍保留。本轮测试线路没有标尺，不声称实测了它的业务执行。

`InspectorDeletionRequest` 只保存列车 ID/显示名称、Session registryID、documentID 和完整 revision，是 UI 确认凭据，不保存第二份文档或历史。取消仅清理待确认状态；确认前核对身份、修订和当前选择，变化则不调用删除。原 `removeSelectedTrain()` 的实现完全不变。没有给另外八个操作增加新的事务或改写命令。

## 构建身份

使用独立目录 `/private/tmp/qetrc-inspector-s1.lMMjKr/`，从当前工作区执行 `swift build --scratch-path …/build -c debug`，不是旧二进制改名冒充新版本。

- 最终测试应用：`QETRCInspectorS1.app`，bundle `org.qetrc.s1inspector`，版本 `0.1.0 / 1`，临时 ad-hoc 签名。
- 最终可执行文件 SHA-256：`16b53b30e4c2b701bc915fe4b68f89d56b49fa4e29026d245d4370643bf69a08`。
- 签名前构建输出 SHA-256：`62810cd96b3be8db5191f3f06f0c939100dc45b6d2621deb319e348899976144`。
- `final-source-test-inputs.sha256` 对最终全部 Sources/Tests 记录输入；完成 GUI 后再次校验通过。包括此前 `updateTypeStyle` 的 default/其他_ 同步修复，没有回退旧兼容改动。
- macOS `27.0.1 / 26A434`，Apple Swift `6.4`，arm64。只验当前显示环境，不声称遍历全部系统版本、字体大小和显示比例。

`build.log` 是首次重排构建；`build-final.log` 是补齐危险操作样式和辅助功能标签后的最终构建，正式删除和 PageMissing 验收使用后者。两套 hash/signing 记录都保留，没有覆盖旧构建日志。

## 真实 GUI 矩阵

所有操作仅针对临时应用及 `/private/tmp/qetrc-inspector-s1.lMMjKr/files/` 两个副本。窗口标题相同来自输入运行图名称，测试文档通过真实系统打开 URL、文件名状态及独立磁盘副本区分，不以标题推断文件身份。不使用模型注入或测试专用业务分支。

| 项目 | 实际结果 | 核心证据（相对 `Docs/Evidence/S1InspectorLayout/`） |
| --- | --- | --- |
| 整改前布局 | 旧隔离测试程序只选中列车、截图、正常退出；九项文字严重挤压，未编辑数据 | `before-layout-14749.png`、`before-*.log`、旧源码副本 |
| 正常 Inspector 300 点 | 九项分组纵排，名称可辨认，无按钮重叠，滚动可达危险操作区 | `final-normal-14770.png`、`final-normal-controls.log` |
| 窄 Inspector 260 点 | 通过公开 AX 分隔条设置到 260 点，并读取真实容器尺寸；九项名称可见，无横向溢出 | `final-narrow-14770.png`、`narrow-width.log`、`final-narrow-controls.log` |
| 禁用状态 | 两站时拆分禁用；无标尺时贪心禁用；删除后只有一趟时合并/换线均禁用，原因显示 | `final-danger-properties.log`、`single-train-disabled.log` |
| 删除提示 | 独立“危险操作”区和垃圾桶图标；确认框明确写出“8801”及其时刻表，提供取消与红色删除按钮 | `delete-confirmation-14770.png`、`delete-cancel-sheet.log` |
| 删除取消 | 通过原生 Escape 触发 cancel-role 操作，正常保存后仍为原两趟 | `delete-cancel-result.log`、`Files/Delete-Cancel.pyetgr` |
| 确认删除 | 真实点击核对过的右侧删除确认按钮，只移除 8801；FINAL-OTHER 完整保留 | `delete-confirm-result.log`、`Files/Delete-Confirmed.pyetgr` |
| Undo/Redo | Command-Z 恢复两趟；Command-Shift-Z 回到只剩另一趟；再次 Undo 恢复两趟；每阶段真实保存 | `Files/Delete-{Undo,Redo,Restored}.pyetgr`、对应键盘操作日志 |
| 完整数据比较 | Undo/最终恢复的完整 JSON 等于取消后的完整 JSON；Redo 等于确认删除后的完整 JSON | `delete-comparison.json`，5 项检查全 true |

此系统的部分 SwiftUI 按钮 AX `name` 为 missing，不能用名字猜索引。删除入口通过唯一危险操作组、帮助说明及截图共同定位；确认按钮的 AX description、位置和截图相互核对。取消使用原生 Escape。没有把 AX 缺失属性伪装成完整 VoiceOver 验收；完整读屏覆盖仍未进行。

测试先新增并观察到缺少确认类型的编译失败，再实现并运行 4 项定向测试（全部通过）。首次沙箱命令因 Swift 缓存权限未能启动，不是业务失败；后续通过正常授权运行。全部原始日志保留。

## PageMissing 全新副本复测

界面及删除历史验收通过、UI 副本恢复并关闭后，才进入此流程。输入是历史只读 `Docs/Evidence/S1FinalGUI/Files/PageMissing-Before.pyetgr` 的字节一致新副本，绝不复用历史 Edited 零列车文件或删除测试文件。

| 阶段 | 列车 | 页面 config | SHA-256 |
| --- | --- | --- | --- |
| 全新 Input | 2 | 缺失；有效比例继承根级 62 | `1cc4ae420eb23860376aaba5556028d4a12da4169c944d352244450d32252000` |
| 无编辑保存并关闭重开 | 2 | 仍缺失；GUI 仍显示 62 | `1e4b39955c9e93cc8f0f30c41ec107b5824e9c305045f3342d918acb6969117c` |
| 页面比例编辑、保存并关闭重开 | 2 | 显式配置，比例 63，transparent_config=false | `3df2ea9521be44333e8c1153adeb2ed77952ec60195a6a70a50784a536e05f25` |

完整阶段文件见 `Files/PageMissing-{Input,NoEdit,Edited}.pyetgr`；磁盘 inode/时间及实际临时路径见 `page-*-disk.json`。页面 GUI 的实际步进器仅从 62 增加到 63，未触碰列车操作区。无编辑和编辑后的两次真实重开都在列车列表显示 8801、FINAL-OTHER，页面编辑器显示相应比例，见 `page-*-reopen-sidebar.log`、`page-*-reopen-values.log` 及截图。

`page-comparison.json` 13 项检查全部通过：根 config 不变；列车数量、顺序、名称保留；页面比例编辑前后**完整 trains 数据一致**，除 pages 外的全部根数据一致。编辑配置脱离继承时按既有兼容实现生成有效配置；没有为了本轮补写默认值或改配置代码。

输入到首次保存并非逐字节相等：包括既有空 note/数组/元数据归一化、options 镜像、缺失 sfz/zdz 推断等，完整差异已记录，不能以“列车数量一致”冒充所有字段严格等价。这些不是本轮界面修改引入的生产变化，本轮没有另行修复或签收这些广义语义边界。另三组页面测试和全部历史证据保留，未无故重跑。

### 历史零列车事件

历史 `S1FinalGUI/Files/PageMissing-Edited.pyetgr` 的 0 趟结果及原始审计失败、截图和日志**全部保留**。项目负责人随后说明曾把难辨认的按钮误点为删除。因此该旧流程存在已知人工干扰可能，不能把 2→0 直接归因为保存算法缺陷，也不能倒改原始失败日志为通过。

本轮新增“新副本未复现减少，完整列车数据在页面编辑前后保持一致”的正向证据。未声称恢复了历史每次点击事件、证明全部旧失败均由误触造成，或修复了已经确定的保存丢列车缺陷。真正实施的修复是本轮布局与删除确认。

## 回归、审计及收尾

- `tests-targeted.log`：4 项定向通过。
- `tests-full-final.log`：439 项通过、0 失败、0 跳过；两个既有探针环境变量及配置语义探针均设置，相关测试实际通过。探针精确路径/命令见 `Commands.md`。
- upstream 原始 710 项 SHA-256 全部一致：`upstream-final.log`。
- 78 项旧保护清单：71 未变，7 项授权差异（此前 6 项 + 本轮 WorkspaceView）；无未授权差异：`protected-final.json`。相对于前次 435 项最终输入清单的 92 项文件，只有 WorkspaceView 变化；新测试另列。
- 时间、绑定、Renderer、Session、保存/Registry/生命周期生产实现未改动。legacy-mac 原 `.DS_Store` 保留。
- `git diff --check` 通过；不含应用二进制或构建缓存。临时应用仅留在 private/tmp，不提交、不推送。
- 收尾出现前台激活失败、Sheet 阻止关闭、一次 -128 退出取消、随后 Sheet 索引无效；原日志均保留。先只读核对实际层级，再正常关闭及退出重试成功，没有直接 close/kill 或绕过保护。`processes-final-authorized.log` 确认本轮及旧两个参考测试 bundle 进程数均为 0。首次只读 Swift 进程查询被沙箱缓存限制的日志另保留，不能据其宣称进程已退出。

## 尚未完成的事项

1. S1 整体仍未签收；历史 B2 “新车次” Inspector 独立复核仍待验，本轮未重做，其 hash 未变。
2. 不扩大此前 S1 字段归一化、默认值边界的结论；详见已有兼容报告及本轮完整差异。
3. 既有 NSTableView 重入警告仍出现并留存，不声称消除；本轮未出现已确认的新崩溃。
4. 仅当前 macOS/显示环境及两种 Inspector 宽度经过真实 GUI；未覆盖全部系统、显示缩放、VoiceOver 或全部业务工具执行组合。
5. 本轮未新增 Qt GUI 往返；已有官方 Qt 1.9.10 的历史 GUI 证据与本轮实际启用的探针分别保留，不相互替代。

本轮至此停止，后续 S1 签收、剩余 GUI 或其他开发等待新授权。
