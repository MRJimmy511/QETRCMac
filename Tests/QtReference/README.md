# qETRC 原版对照探针

`config_probe.cpp` 编译并调用 `upstream/src/data/diagram/config.cpp` 与
`upstream/src/data/common/traintime.cpp` 中未经修改的尺寸和时刻函数。
它只覆盖页面边距、横向宽度、时刻格式、秒级时间差及时刻平移，不代表全部 Qt 功能已对齐。

需要 macOS、C++20 编译器及可由 `qmake6` 查询的 Qt 6 Core/Gui 开发库：

```sh
probe=$(zsh Tests/QtReference/build.sh)
QETRC_QT_CONFIG_PROBE="$probe" swift test --filter matchesOriginalQtConfigGeometryFixtures
```

不设置 `QETRC_QT_CONFIG_PROBE` 时，Swift 测试仍会校验此前从 Qt 探针记录的基线值；
设置后会在测试运行时执行 Qt 探针并比较双方输出。

## S0/S1 类型配置往返探针

`type_config_probe.cpp` 调用未经修改的 upstream `TypeManager`，按
`TrainCollection::fromJson` 的入口读取根对象 `config`，再调用 Qt 的 `toJson`。
同时读取原 `trainpassenger.h` 的枚举值。它不是完整 Diagram/Train 加载器：
除 config 外的根字段由探针透传，不能据此声称列车、绑定或 Windows GUI 已验收。

```sh
shasum -a 256 -c Docs/Baselines/upstream-s0.sha256
type_probe=$(zsh Tests/QtReference/build_type_config.sh)
QETRC_QT_TYPE_CONFIG_PROBE="$type_probe" swift test --filter s1
```

完整回归可同时启用两个探针：

```sh
config_probe=$(zsh Tests/QtReference/build.sh)
QETRC_QT_CONFIG_PROBE="$config_probe" QETRC_QT_TYPE_CONFIG_PROBE="$type_probe" swift test
```

类型探针未配置时 `s1ActualQtTypeManagerRoundTrip` 明确显示 skipped，不等于对照通过。
发布验收必须启用该探针。脚本在独立 `/private/tmp/qetrc-type-reference.*` 目录构建；
原 Qt SystemJson 会在该目录读写 `system.json`，不会使用用户应用的配置目录。
编译所需 Qt Core/Gui/Widgets 为当前本机 6.7.3；CPU 检测在受限沙盒失败时，需获准后在沙盒外运行。

## S1 稀疏配置验收

类型探针现在以独立的 Qt 默认管理器初始化，而不是用待测文档初始化默认管理器。
可选第一个命令行参数为全局默认 config 的 JSON 字符串；未指定则使用 Qt 内建默认配置。
输出新增 `resolved_styles`，每个类型为 `[颜色, 线型, 线宽, 客货布尔值]`。

```sh
type_probe=$(zsh Tests/QtReference/build_type_config.sh)
QETRC_QT_TYPE_CONFIG_PROBE="$type_probe" swift test --filter 'sparse|s1|skippedMalformedTrainDoesNotShiftTypeStyleResolution'
```

这验证原始稀疏 config 经 Swift 保存后，Qt TypeManager 的实际解析样式不变；类型颜色编辑只改变目标值，不冻结继承线宽。
列车部分 UI 画笔目前由 Swift 保存/重开测试和 Qt Train 源码规则支撑，仍不是完整 Qt Train 加载器的动态差分测试。实际 Qt GUI 验收保持待验。

## S1-COMPAT-CLOSURE 有效配置边界探针

`compat_semantics_probe.cpp` 链接未修改的官方 `Config`、`TypeManager`。
适配器只复现 Diagram/DiagramPage 的配置回退和 Train 的画笔构造入口，
**不加载完整 Diagram/Train，也不是原版 GUI 验收**。它使用 QGuiApplication，
需可用且已授权的 Qt 平台插件；SystemJson 读写仅位于独立探针临时目录。
默认全局透明配置开关为官方内建 true，参数 `false` 可作非默认设置对照。
Swift 当前不读取 Qt 安装目录的个人 config.json/system.json。

```sh
semantics_probe=$(QETRC_QT_PREFIX=/Users/jim/miniconda3 zsh Tests/QtReference/build_compat_semantics.sh)
# 按当前环境设置 QT_PLUGIN_PATH / QT_QPA_PLATFORM_PLUGIN_PATH；不得绕过系统权限。
QETRC_QT_SEMANTICS_PROBE="$semantics_probe" swift test --filter closure
```

完整回归时仍须同时启用原有 `QETRC_QT_CONFIG_PROBE` 和
`QETRC_QT_TYPE_CONFIG_PROBE`。新增矩阵覆盖内建默认、局部覆盖、透明/空表回退、
页面缺省/空/部分/透明/显式零值、无编辑保存、实际配置编辑及撤销。
执行命令、失败与最终记录见 `Docs/Evidence/S1CompatClosure/`。
