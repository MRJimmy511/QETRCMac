# qETRC Mac

原生 macOS 版本的 SwiftUI 重构工程。它不是 Qt 窗口的包装层：运行图工作台、列车导航、检查器、macOS 菜单和可扩展的领域模型均由 SwiftUI 实现。

## 当前可用

- 现代三栏工作台，支持深色模式、多窗口和原生菜单/快捷键。
- 兼容 qETRC/pyETRC JSON：多线路、多运行图页面、列车、标尺、天窗、交路与径路；保存会保留尚未暴露在原生 UI 中的字段。
- 运行图网格、缩放、画布点选、列车/时刻表/线路/标尺/天窗编辑，以及页面管理。
- CSV 批量导入导出、运行图 PNG/PDF 导出、数据诊断、追踪间隔与天窗冲突分析。
- 标尺自动生成时刻表与贪心排图（自动避开当前冲突）。
- 领域层与 UI 分离，为后续精简版复用核心模型、交换格式及算法。

## 运行

```sh
swift run QETRCMac
```

需要 macOS 14 及 Xcode/Swift 6。使用 `swift test` 运行兼容、算法、CSV 和真实旧版 `.pyetgr` 文件的回归测试；使用 `swift build -c release` 生成 release 可执行文件。执行 `./Scripts/package-app.sh` 会生成可双击启动的 `dist/qETRC.app`。
