# S0/S1 最小兼容夹具

`qt-type-config.pyetgr` 为依据 Docs/CompatibilityBaseline.md 锁定源码构造的最小文件，包含：

- config 中三项类型配置、显式线宽/颜色、顺序正则。
- 0/1/2 客货原始值。
- 未知 root/config 扩展字段，用于检测非目标内容丢失。

不包含真实线路与时刻表，因此不证明运行图、时间或绑定兼容。
测试通过源文件相对路径加载，缺失时必须失败，不能直接 return。
新增 Qt 类型探针实际调用未修改的 upstream TypeManager；测试应验证 Swift 输出被 Qt 读取并再输出后的类型配置。
未设置探针时差分测试明确标为 skipped；发布验证必须设置探针并确认执行。

## 稀疏配置补充

`qt-sparse-type-configs.json` 是测试用例集合（不是可直接打开的运行图），包含字段缺失、显式空值、仅规则、仅颜色、仅线型、显式零值、全局继承及透明类型配置。
`S1SparseCompatibilityTests` 将每项 config 包入最小运行图，直接送入 Swift，不先经 Qt 写出补全。
Qt 探针比较保存前后的实际 `resolved_styles`，并独立提供全局默认配置。
另有代码构造的异常成员、类型编辑、单车画笔覆盖、显式零宽和撤销用例。
人工打开步骤及验证边界见 `Docs/S1SupplementAcceptance.md`。
