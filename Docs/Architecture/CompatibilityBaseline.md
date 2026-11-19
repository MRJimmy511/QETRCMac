# S0/S1 兼容参考基线

## 身份与可复现边界

- 建立日期：2026-10-14；项目目录 `/Users/jim/QETRCMac`。
- 原项目来源：https://github.com/CDK6182CHR/qETRC 。本批次不拉取或替换 upstream。
- S0 建立时项目根目录及 upstream 均无 `.git`，不能证明 upstream 对应某个远端 commit/tag。2026-10-15 已为 Swift 项目建立本地 Git，修复前检查点为 `561db28f0cb29167cbd7df75eb355a5f1ebe28c1`；upstream 保持原样且排除在根仓库之外。
- 本批次唯一参考是 **本地 upstream 内容快照 S0**：`Baselines/upstream-s0.sha256` 固定全部 710 个文件。
- 清单自身 SHA-256：`9bb7b513110984a31e3986afaf2620342857748f85748fcc9a02ae0a09303b6e`。
- 源码声明版本：`qETRC_version.cmake` 为 1.9.10；`src/mainwindow/version.cpp` 为 RELEASE_CODE 81、DATE 20260905。声明值不是远端来源证明。
- 修改前 Swift/测试/脚本基线：`Baselines/swift-before-s0.sha256`，29 个文件；清单 SHA-256 为 `d650f490ce514af501168666e92441f771b1d9d2e3b830b7ab7383df3ab08ec0`。
- 哈希清单用于检测漂移，不是可恢复源码备份，也不代替版本控制。后续确定远端 commit 后应另建基线，不能静默改写本清单。

从项目根目录验证参考源码：

```sh
shasum -a 256 -c Docs/Baselines/upstream-s0.sha256
```

## 修改前测试基线

- 2026-10-14 22:38（Asia/Shanghai）执行 `swift test`。
- 编译成功；Swift Testing **176 tests passed**，0 failures（测试约 0.463 秒）。
- Swift 6.4，arm64，当前 Xcode-beta 工具链；Package 最低 macOS 14。
- Qt 开发库 6.7.3；沙盒内 Qt CPU 检测报 NEON 错误，批准后在沙盒外查询成功。
- 本次修改前运行未设置 `QETRC_QT_CONFIG_PROBE`，不属于即时 Qt 差分测试。
- 未进行 Windows GUI、macOS GUI、打印或性能验收。

## 本批次合同

1. Qt 类型配置来自根对象的 `config`：`type_regex`、`default_colors`、`line_styles`。
2. 标准位置优先；缺失时按字段回退到旧 Swift 根节点，返回诊断。标准空数组/空对象不是缺失。
3. 标准位置与根节点冲突时返回诊断。保存写标准位置，移除这三个已识别旧别名，保留其他根/config字段。
4. 已存在但容器类型错误的配置拒绝加载，避免回退后覆盖原始值。本批次不实现全部配置成员的严格语义校验。
5. TrainPassenger：0=货运，1=自动（按列车类型），2=客运。保留整数存储作为现有调用的兼容边界，未知整数不强制改为已知值。
6. ImportDiagnostic 是编解码 API 能力，本批次不扩展诊断界面，不宣称用户已在 GUI 看见所有警告。`decodeWithDiagnostics` 返回文档和诊断；现有 `decode` 保留兼容签名，只返回文档。
7. 除配置回退/冲突外，报告既有跳过车次、跳过无站名记录和无法解析时间的回退；不改变时间解析或绑定规则。不宣称这些历史有损行为已经修复。

源码依据：`traincollection.cpp` 调用 `readForDiagram(root.config)`；`diagram.cpp` 将 TypeManager 输出合并到 config；`typemanager.cpp` 处理上述三个字段；`trainpassenger.h` 定义枚举。

## 夹具和对照范围

见 `Tests/Fixtures/Compatibility/README.md`。夹具为依据固定源码构造的最小输入，不冒称来自 Windows GUI 导出。

新增 Qt 探针仅覆盖 TypeManager 的加载/保存和客货枚举，不替代完整 Diagram 加载、绑定、排图及 Windows GUI 验收。原 config/time 探针保留不变。

## 批次结果

2026-10-14 批次完成记录：

| 步骤 | 实际结果 |
|---|---|
| 修改前完整基线 | 176 项通过 |
| S0 文档/夹具建立后原有兼容测试 | 2 项通过 |
| 配置层级修复及相关回归 | 9 项通过 |
| 新类型探针＋S1 初始回归 | 6 项通过，含即时 Qt 往返 |
| 枚举/诊断/原过滤器行为定向回归 | 11 项通过，含即时 Qt 往返 |
| 最终完整测试（22:47:33，启用两个 Qt 探针） | **185 项通过，0 失败，测试约 0.861 秒** |
| upstream 全量哈希复核 | 710/710 一致，清单本身哈希未变 |
| 未设置类型探针的防误报检查 | 对照项明确显示 skipped，不能计为已执行的跨端验收 |

新增 9 项测试；原 176 项保留，仅修正三项旧测试中的输出层级断言及一处模拟外部颜色编辑路径。旧根节点输入继续保留作兼容回归。
第一次定向编译发现新增测试 raw string 定界符错误，修复后重跑通过。最终原 config 探针出现 `QFont::setPointSize` 警告，不影响测试通过；未将它改成新功能工作。

### 修改文件清单

原有文件，仅以下 4 个发生变化：

- `Sources/QETRCMac/Domain.swift`：接入窄配置适配器、诊断 API、枚举只读适配。
- `Sources/QETRCMac/WorkspaceView.swift`：只替换现有列车属性 Picker 的默认值及选项文案。
- `Tests/QETRCMacTests/QETRCMacTests.swift`：修正误用根节点的输出断言。
- `Tests/QtReference/README.md`：新增探针运行方法和验证边界。

新增文件：

- `Docs/CompatibilityBaseline.md`
- `Docs/Baselines/upstream-s0.sha256`
- `Docs/Baselines/swift-before-s0.sha256`
- `Sources/QETRCMac/Compatibility/ImportDiagnostic.swift`
- `Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift`
- `Sources/QETRCMac/Domain/TrainPassenger.swift`
- `Tests/Fixtures/Compatibility/README.md`
- `Tests/Fixtures/Compatibility/qt-type-config.pyetgr`
- `Tests/QETRCMacTests/S1CompatibilityTests.swift`
- `Tests/QtReference/type_config_probe.cpp`
- `Tests/QtReference/build_type_config.sh`

Workspace、Renderer、绑定、时间操作、分析算法、Package.swift、原探针源码均通过修改前哈希核对，无变更。

### 未解决风险与下一步

- 本地参考已按内容固定，但远端 commit/tag 来源尚未确认；不能称 Windows 发布版已经全面验收。
- 类型探针在 macOS Qt 6.7.3 上运行，仅验证 TypeManager 的配置及原枚举常量；列车其他字段为透传，不是 Qt Train 完整反序列化验证。
- 未进行 macOS/Windows GUI 操作验收；Picker 已编译并对共享枚举文案和数值做测试，但不冒称点击验证通过。
- Train.passenger 保留 Int 存储和只读 passengerMode，避免牵动 Renderer 等本批次禁改模块；过滤器的历史 Qt 行为未改变。
- 未知整数客货值保留；既有非整数/畸形字段处理、全部默认样式和 transparent_types 语义不在本批次完整验证范围。
- 诊断 API 会报告部分历史有损回退；现有 document-only API 会丢弃警告，本批次未增加 UI。时间回退和记录跳过行为仍存在，不代表数据安全问题已全部修复。
- 容器类型错误现在拒绝读取；更细的成员校验及全字段无损往返尚未完成。
- 保留旧根节点输入，但保存会将三项已识别别名规范化到 config；冲突时标准 config 为权威。
- 下一步先完成实际两端 GUI 样例验收、确认远端版本来源，再经用户批准进入 S2 文档安全与事务。不得自动扩展到 S3/S4。

## 2026-10-15 S1 补充验收

详见 [S1SupplementAcceptance.md](S1SupplementAcceptance.md)。以上 185 项是第一批次历史结果；补充批次最终为 **197 项通过、0 失败，两个即时 Qt 探针启用且无跳过**。

补充修复保留类型配置字段存在性及原始快照，避免将计算得到的样式默认值无条件写回；同时保留列车部分 UI 画笔的缺失字段和显式零宽继承标记。增加成员校验、独立全局默认配置对照和原始稀疏输入往返测试。

自动化门槛已通过，macOS Picker/保存流程及实际 Qt GUI 往返仍待人工验收。未执行 S2；不将测试通过等同于 S1 全部验收通过。
