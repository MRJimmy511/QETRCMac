# S3 集成迁移实施记录

最终结果见 `S3IntegrationAcceptance.md`，独立审计见 `S3IntegrationAstraReview.md`。
本记录保留批次起点与政策，不替代负责人签收。

本批依据负责人扩大 S3 授权执行；不进入 S4–S6，不提交或推送。
冻结 Qt：8c83b979046224fa6152b1c45b43c61c5fedaf16，1.9.10 / R81。

## 工作区保护

开始时 HEAD 为 ffcd778c3018982f89c89d23c55043e8a57e8ba8，暂存区为空，
存在七个历史跟踪文件修改及 S1/S3-1 未跟踪成果，均保留。
`Evidence/S3Integration/00-before/` 保存开始时状态、差异、文件清单及恢复用归档。
S3-1 的 465 项证据仍在 S3OneSupplement/09-full-complete-inputs，不能表述为本批通过。

## D2–D4 实施决策

- D2：时刻唯一有效值为 TrainTimeValue；异常原始 JSON 字段随站记录携带，
  区分缺失/null/字符串/其他 JSON 值，不参与计算。对应时间实际编辑才使原文失效。
  无关编辑、复制、区间交换和 Undo/Redo 保留对应原文。正常值可规范 HMS；
  不因读取而取模；超周期时刻保留但不能用于要求周期内有效值的计算。
- D3 推荐安全默认：异常交换输入整批拒绝，不部分更新会话；无法表示未知时间的
  导出拒绝。这是有意不同于官方部分入口跳行/空时刻转零的安全政策，不能称为完全等价。
- D4：局部完整草稿，严格 ASCII HH:mm[:ss]，分钟/秒 0...59；有效周期内完成值
  一次事务提交。非法、取消、半输入、同值不改变文档或 redo。
- period_hours <= 0 或溢出：保留文件原值，依赖周期运算拒绝，不能替换为 24 或 1。

## 已发现的历史测试合同冲突

S1CompatibilityTests.s1ReportsExistingLossyImportFallbacksWithoutChangingTimeRules
明确断言非法时间回退为 0，与 S3 的 unknown 不等于午夜冲突。
最初提出改为 unknown 的建议没有执行。负责人随后明确批准纠正旧预期，但要求非法与
unknown 分开：现保留该测试及全部诊断 code/path 断言，只将旧午夜断言改为
`.invalid` 与不可用于计算的 clock。缺失/null/空串对应 `.unknown`，真实午夜对应
`.known` 且秒值为零；新增独立夹具验证保存、检查点及 Undo/Redo。

## 调用方与范围

1. Domain / QETRCTimeCompatibility：单一秒值、Qt JSON 和原字段保留。
2. Exchange / TRCExchange / TRFExchange：格式边界校验，保持正常格式规则。
3. Workspace / 时间编辑 UI：草稿、事务、复制/拆分/交换整值操作。
4. TrainOperations / Analysis / Metrics：停站、时差、速度、事件的秒精度。
5. Interpolation / RulerSynthesis / GreedyPlanner：只迁移单位与直接参数，
   不宣称修复插值几何、排图策略等 S5 差异。
6. Canvas / 比较展示：只适配读取和无损投影，不改 S6 绘图架构。

Astra 预审特别要求防止未知通过旧整数分钟投影重新变为午夜。
所有未迁移消费方、S5 隔离和实际验收结果已在最终报告明确列出。
