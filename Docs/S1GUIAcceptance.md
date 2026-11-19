# S1-GUI 双向文件兼容验收

## 结论

**未通过／受阻，未提交。** 日期 2026-10-19；Git 基线 ffcd778。

已完成可执行的字段与语义自动化对照，以及真实旧 Qt GUI 的启动、打开和查看；没有完成 Qt→Mac→Qt 或 Mac→Qt→Mac 的实际 GUI 编辑—保存—重开链路。不得用以下 426 项测试、探针或截图替代这两条验收门槛。

本轮没有修改既有生产源码；没有进入 S3–S6，没有推送。按照授权，未通过阶段的证据是否提交等待负责人另行决定。

## 基线及原版可执行性

- HEAD ffcd778；开始时主仓库干净。legacy-mac 原有未跟踪 .DS_Store 保持原状。
- 原 S2-E6 报告记录 424 项通过。本轮最终完整测试 426 项通过、0 失败、0 跳过，包括原全部测试；新增 2 个参数化测试，共 17 个案例执行。
- upstream 当前版本 1.9.10。发现下载目录中真实 Qt macOS app 1.7.11 / R64 20250222，实际启动成功，但不是该源码基线的可追溯构建。
- 发现 win64/qETRC.exe；VMware 查询为 0 个运行中 VM，限定目录检查未找到准备好的 Windows qETRC 运行环境。本轮没有安装或启动 Windows 系统。
- SwiftUI 已有 Debug 可执行文件可用，但本轮未执行 SwiftUI GUI 往返，不能援引旧阶段 GUI 报告替代。

### 限定构建准备与准确阻塞

构建根目录 `/private/tmp/qetrc-s1gui.CRNlYw`。Qt/工具链和依赖日志保留于 [证据目录](Evidence/S1GUI/)。没有修改 upstream 原件，完整源码复制到临时 reference-source 后构建；没有把临时应用、依赖源码或构建缓存纳入交付。

1. 现有 CMake 初次配置无法找到 SARibbonBarConfig.cmake（upstream-configure.log）。
2. 依照 upstream/doc/build.md，获取官方 SARibbon v2.0.3（commit 577bb64d367392eb0b5f8daa6a99ae99e36aab58；该 tag 的 CMake 自报 2.0.0）及 ADS v5.1.1（commit 023ce95934fecfd4cf5c672c9c404fabe0f54923）。仅安装至临时 deps。
3. SARibbon 默认 SDK 构建在链接时缺 AGL；初次 BUILD_EXAMPLES 选项无效的警告和后续安装失败都保留。换用已有 MacOSX14.0.sdk、正确 SARIBBON_BUILD_EXAMPLES=OFF、SARIBBON_USE_FRAMELESS_LIB=OFF 后依赖构建安装成功。
4. qETRC 要求 SARibbonBar::SARibbonBar，而该包导出未命名空间目标。仅增加临时 CMake alias adapter（SARibbonBarConfig-build-only.cmake），不修改应用源码；此前配置失败及随后的失败构建日志也完整保留。
5. adapter 后 CMake 配置成功，真正编译在 ribbonconfigdialog.cpp:42–47 因 SARibbonTheme 未声明而停止（reference-build-adapter.log）。因此没有当前基线 GUI 程序。

主要参数为 `CMAKE_PREFIX_PATH=<临时deps>;/Users/jim/miniconda3`、`FETCHCONTENT_SOURCE_DIR_ADS=<临时ADS>`、`FETCHCONTENT_FULLY_DISCONNECTED=ON`、`AUTO_INSTALL_SARibbon=OFF`、`AUTO_INSTALL_QWK=OFF`、`CMAKE_OSX_SYSROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX14.0.sdk`、`CMAKE_CXX_FLAGS=-include arm_acle.h`。未 patch Qt 业务源码、未用简化 GUI 替代，也未继续无限尝试依赖版本。

后续需要准备与 1.9.10 API 匹配、可追溯且可运行的真实 GUI，或由负责人确认旧版作为额外参考；同时需要可靠执行原生编辑和保存的 GUI 操作路径。旧版“能运行”不等于本轮已经完成其编辑保存验收。

## 三层验收矩阵

| 数据或链路 | 字段 / Swift 自动化 | Qt 核心探针对照 | 本轮实际 GUI |
| --- | --- | --- | --- |
| 空图、单车、多车、多线路 | 通过本轮夹具所覆盖成员 | 有 config 的合成样例类型样式通过 | 待验 |
| 中文、特殊站名、重复车名 | 编解码计数、顺序、原始字段通过 | 类型样式通过，不验证绑定和身份语义 | 待验 |
| 跨午夜、秒值、25/26 时原始表示 | 输入输出时刻字段保持，重开稳定 | 既有时间/配置探针随全回归执行 | 待验；不代表分钟算法已完成 S3 等价 |
| passenger、车次三元组、始发终到、时刻、股道、停站备注 | 本轮逐项对照通过 | TypeManager 仅类型/枚举，不是完整 Train/Diagram | 旧版 G8601 表格实际可查看；未编辑保存 |
| 运行图/线路名称、备注、车站成员、顺序 | 本轮输入输出字段对照通过 | 不由类型探针证明完整图模型 | 旧版打开临时 A 成功；其余待验 |
| 稀疏 config、显式零值、未知 root/config/line/station/train/UI 成员 | 本轮及既有 S1 回归通过 | 有 config 的 8 个案例样式前后等价 | 待验 |
| 字体配置、颜色、线型、线宽及部分画笔 | 配置/画笔字段保留和既有回归通过 | 类型画笔解析范围通过；不证明字体视觉一致 | 待验 |
| upstream/sample.pyetgr（原 V1.3.7、14 车/20 站） | 原件精确复制；列车/车站等本轮投影通过 | 原件无 config，现有类型探针不支持；未人为补全后冒称原件通过 | 待验 |
| Qt→Mac→Qt、Mac→Qt→Mac | 自动化编解码不是 GUI 链路 | 探针不代替完整图加载或 GUI | **两方向均未完成** |

原样例 SHA-256：c11ecf2c110e5ca8d9207b47937504d69b6be97786b8547c300d5a30bc91ca33。合成夹具位于 Tests/Fixtures/Compatibility/S1GUI/；实际 Swift 输出及 Qt 类型探针输入/输出结果位于 Evidence/S1GUI/Codec/。证据含输入/输出摘要，JSON 成员顺序不参与语义判定。

### 差分规则与未确认差异

- Qt TrainStation::fromJson 默认 business=false、toJson 省略 false；测试按该实际源码规则比较，保留首轮严格字段差分失败日志，不把这种省略算作业务丢失。
- RailStation::fromJson 对缺失 tracks 使用空数组；原样例的 tracks=[] 被 Swift 省略，按空股道列表语义比较。此为有记录的字段表示差异，不宣称逐字节保存相同。
- Swift 保存可能补充空 rulers、forbid 等默认成员；测试要求原有业务成员保留，不把新增成员顺序/默认项等同于数据损失。新增默认项的完整 Qt GUI 表现仍待验。
- 首批合成夹具误用了 name/mile/level，纠正为实际 Qt zhanming/licheng/dengji；属于本轮测试准备错误，原始失败日志保留，未修改生产代码。
- 现有 TypeManager 探针无 config 返回 4，是明确的探针输入边界，不是 Qt 原版拒绝合法缺省文件。最终 8 个探针案例不包含原始无 config 样例；Swift 案例仍覆盖全部 9 个。
- Qt Diagram::toJson 和 Train::toJson 构造已知成员，不能从探针对未处理 root 的透传推断完整 Qt GUI 会保留未知扩展。未知字段经真实 Qt 保存是否丢失尚未完成取证，不能认定全部通过。
- S3 时间计算、S4 绑定/上下行、多线路径、S5 算法和 S6 绘图未在本轮证明等价；重复名称只检查数据仍存在，不重新定义身份。

没有确认新的产品数据损失缺陷；这不等于不存在缺陷。真实 GUI 保存后的字段差分尚缺，无法作完整无损结论。没有为追求通过修改算法、格式或生产代码。

## GUI 证据

见 [实际操作记录](Evidence/S1GUI/GUIRecord.md)、qt1711-open.png、qt-launch.log、GUIFiles/ 和 qt1711-generated-system.json。

仅旧 Qt 1.7.11 的真实启动、About、原生打开、查看列车时刻得到执行；编辑器操作和快捷键尝试未形成可靠业务修改/保存证据，测试 A 的最终 SHA 与原始 E6 文件一致。未把尝试计为成功。两个方向所需的每次保存输出、关闭重开和继续编辑、颜色/字体 GUI 结果均待验。

## 回归与审计

- 定向：2 个参数化测试通过（Swift 9 案例、Qt TypeManager 8 案例），见 targeted.log。
- 完整：**426 通过，0 失败，0 跳过**，见 full.log；原 424 项全部保留且没有修改。
- 两探针实际路径：`/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe`、`/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe`；通过环境 QETRC_QT_CONFIG_PROBE / QETRC_QT_TYPE_CONFIG_PROBE 启用。日志包含实际 SystemJson 输出和原 Qt 对照测试成功记录；不是 disabled 测试。
- upstream-s0：710/710；本轮冻结既有文件：78/78；E6 保护清单：75/75，均 SHA-256 一致，对应 *audit.log。
- 所有既有生产文件（含 Renderer、绑定、时间、Workspace、Session、保存及退出机制）未修改。git diff --check 通过；原 legacy-mac .DS_Store 保留。
- 本轮新增内容仅兼容测试、9 个夹具、报告、日志/截图/JSON 证据及局部 .gitignore。不包含临时 app、构建缓存、依赖源码或真实用户文件。

## 停止与后续门槛

S1-GUI 不签收、不提交；S2 原有限定验收结论不受此改变。本轮在完成可执行自动化和构建/GUI 证据归档后停止。

继续前需负责人确认可运行的参考 Qt 版本/依赖环境，并在真实 Qt 和 Mac 两端完成两个方向的业务编辑、独立保存、重开及字段语义对照；遇到真实格式损失只记录最小复现和分类，另行授权修复。不自动进入 S3–S6。
