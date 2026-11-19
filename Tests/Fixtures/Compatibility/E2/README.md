# E2 导入安全夹具

- `diagnostics.json`：7 个实际运行图 JSON（无诊断、未知客货整数、旧层级、冲突层级、跳过列车、跳过停站、默认时间），附预期诊断与策略。
- `invalid-structures.json`：37 个实际运行图 JSON，每项包含 `name`、`document`、预期拒绝的 `path`。覆盖有限结构预检的错误容器、元素类型、必要记录字段和会被静默跳过的天窗时间。
- `valid-defaults.json`：3 个合法缺省/空容器/嵌套默认值正例，防止把缺省、零值和未知扩展误认为结构错误。

测试将 document 序列化到 UUID 临时目录后经实际 DocumentLoadService/Workspace.open 加载，而不是仅测试内存字典。未知未来诊断另由测试显式构造，以确认保守策略；现有解码器不会凭空生成未知代码。

完整证据、测试边界和跨 Session 限制见 `Docs/E2Acceptance.md`。这些夹具不是完整 Qt 格式规范，不能据此断言所有潜在损失已排除。
