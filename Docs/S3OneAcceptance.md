# S3-1 基础秒级时间值实施记录

日期：2026-10-20（Asia/Shanghai）。阶段结果：**S3-1 限定范围自动化验收通过**。本记录只覆盖独立时间值、窄解析适配与官方基础语义对照；既有时刻表仍使用原分钟/秒双字段，迁移属于待授权的 S3-2。

## 基线与保护

- Git HEAD 始终为 `ffcd778c3018982f89c89d23c55043e8a57e8ba8`；暂存区为空。原有7个 tracked 修改和所有 S1 未跟踪成果均保留；没有提交、推送、reset、clean，也没有修改 upstream 或 legacy-mac。
- 冻结官方 Git checkout `/private/tmp/qetrc-s1gui01.ueDrSq/official` 本轮核实为 `8c83b979046224fa6152b1c45b43c61c5fedaf16`，qETRC 1.9.10 / R81。
- `Docs/Baselines/upstream-s0.sha256` 710/710，`Docs/Evidence/S1Close001/final-source-test-inputs.sha256` 94/94 匹配；历史448项日志 SHA-256 仍为 `12d086851e8dcf594d863e9ac42e6ee28be895298ab6a861174cdcd578505192`。
- 旧78项保护清单：71项原样一致，7项为先前已授权的 S1 修改，文件名单及状态未增变。全部 S1 evidence 清单本轮复核，唯 S1GUI02 原清单的报告追加仍为历史已记录的 118/119，原版报告备份保留。legacy-mac 的 `?? .DS_Store` 原样保留。
- `git diff --check` 通过。新文件均为独立路径；没有改变任何既有生产或测试文件。先前 S3-0 报告、S1 通过/失败日志和输入输出文件均保留。

## 文件与不变量

| 新文件 | 用途 |
| --- | --- |
| `Sources/QETRCMac/Domain/TrainTime.swift` | 独立 `TrainTimeValue`，未知与真实零秒分离；唯一私有整数秒权威值；`TrainTimeDuration` 和 `ExpandedTrainTime` 分开表达间隔与展开坐标；检查周期与溢出 |
| `Sources/QETRCMac/Compatibility/QETRCTimeCompatibility.swift` | 冻结官方 ASCII 子集解析及 HMS 格式；把未解析与溢出区分为 `.null`/`.invalid`；本批次不接入文件解码器 |
| `Tests/QETRCMacTests/TrainTimeValueTests.swift` | 9项专用测试，包括14个实际官方探针输入，以及参数化秒进位/异常矩阵 |
| `Tests/QtReference/train_time_probe.cpp`、`build_train_time.sh` | 在独立 `/private/tmp` 构建窄探针，直接链接冻结 `traintime.cpp` 与 `utilfunc.cpp`，实际调用 signed、forward、strict、wrapped、unrefined、parse/format/validity |
| 本文 | 本轮实现、验收及遗留边界 |

`TrainTimeValue` 是纯值 `struct`，内部秒值私有，构造与 Codable 解码只接受 `0...Int32.max`；`.unknown` 没有数值，不能与0混淆。运算结果用Int64容纳，溢出/零或负周期/未知输入返回明确失败 `nil`，不会制造合法时刻。周期内平移与不归一化平移分开；后者返回 `ExpandedTrainTime`，负结果不会变成记录时刻。`forwardDifferenceOnce` 精确补一次周期，另有要求两个值都在周期内的 `forwardWithinPeriod`。全部类型未接入Session、Domain.swift、Workspace或保存服务。

## 复现、对照与测试结果

先新增测试，首次正常获批运行时编译失败，原因是 `TrainTimeValue` 尚不存在，符合预期的红灯。Qt 探针初次在受限沙盒中查询Qt前缀时报告 NEON CPU 检测错误；经正常审批在完整本机环境编译成功，未改冻结官方源码。后续定向测试一次失败源于**测试期望笔误**：25:00:00→00:00:10补24小时得到-3590秒，误写为-3600；按公式和实际探针改正。没有修改官方基准或降低测试断言。

最终定向运行：`QETRC_QT_TRAIN_TIME_PROBE=/private/tmp/qetrc-train-time.lCYG4t/qetrc_train_time_probe swift test --filter s3`，**9/9通过**。探针测试以环境变量显式启用；环境缺失时按既有Qt探针惯例明确跳过，不冒称执行。

最终完整运行设置五个探针：原有 config、type、compat semantics、endpoint，以及新 `QETRC_QT_TRAIN_TIME_PROBE`；端点证据写在新的 `/private/tmp/qetrc-s3-1.wooUem/endpoints-release`，未覆盖历史证据。Qt 插件路径使用 S1 已记录的临时副本。`swift test` 实际退出0，**457项通过、0失败**；相比既有448项新增9项。完整输出无跳过报告，全部必需探针环境均设置，新增探针测试在运行输出中明确通过。此前一次全量456项通过发生在新增Codable测试之前，不作为最终验收数字。

直接官方Qt对照的14组输入覆盖空值/午夜、秒和分进位、25小时在24/48小时周期的有效性、47:59:50跨48小时、23:59:50跨24小时、同值多周期、负向平移、非归一化平移、宽松ASCII解析、第三冒号及周期外值的负向一次补周期。探针真正调用冻结版 `TrainTime` 与 `qeutil::secsToStrict`，不是用Swift复制公式充当Qt。探针可执行文件 SHA-256：`dc0ba316a8ddf900efe7e8758c0c326f8445c459438653387b39487e1ed79669`。

为避免测试通过但模型仍可绕过校验，后来将枚举case改为私有存储，并增加Codable对`-2`及超出Int32的拒绝测试。最终全量在该改动及探针启用条件调整后重新执行，因而对应当前最终源码/测试输入。

有一次最终完整测试命令在执行前被自动审批因额度上限拒绝。该次没有测试结果；提示的可重试时间过后，以同一审批路径实际完成最终457项回归，没有绕过审批。相关拒绝不记为代码或测试失败。

## 尚未覆盖与下一批依赖

- 新类型尚未进入 `TimetableStop`、Qt JSON/CSV/TRC/TRF、时间编辑器或业务计算。旧分钟/秒字段、区间交换秒值边界、停站/统计及插值 P1 风险仍在；本批次不宣称它们已修复。
- ASCII 适配不承诺Unicode数字与Qt完全相同；超大数字在Swift显式失败，官方C++溢出没有定义可复刻的结果。`period_hours=0`在Swift基础运算中拒绝，不执行官方未定义的取模零路径。
- 未知时刻与异常字段的原文保留、文件级诊断、导入/导出安全策略及UI草稿提交属于S3-2或后续明确授权；S3-0合同 D2–D4 尚待负责人决策。
- 新增基础类型本身不会改变现有用户文档或现有保存/撤销行为；整应用的秒级正确性还需逐入口迁移与真实文件、GUI回归。

本轮到此停止。S3-1材料保留在工作区，等待负责人及Astra独立审查；不启动S3-2，不提交、不推送。
